extends "res://tests/unit/gut_case.gd"

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const FieldAction = preload("res://game/field/runtime/field_action/field_action.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")

class StorySlot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}


func _field(event_id: int, map_id: int, tile: Vector2i, cursor: int = 0) -> FieldRuntime:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var store := StorySlot.new()
	store.progress = Story.initial_progress(0, 2)
	Story.place_hero(store.progress, map_id, tile)
	store.progress.eventId = event_id
	store.progress.cursor = cursor
	store.progress.monsters = [{"species": 49, "level": 10,
		"nativeArguments": [49, 10, 0, -1, 0], "nickname": 0, "experience": 0,
		"hp": 100, "sp": 100}]
	store.progress.partyOrder = [0]
	var scene: PackedScene = load("res://game/field/runtime/field_runtime/field_runtime.tscn")
	var field: FieldRuntime = scene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(store, 0, resources, AssetCatalog))
	return field


func test_coast_hostages_keep_original_pose_after_repeated_interactions() -> void:
	for event_id: int in [23, 27]:
		await _coast_hostages_after_event(event_id)


func _coast_hostages_after_event(event_id: int) -> void:
	var field := _field(event_id, 19, Vector2i(27, 15), 1)
	var deadline := Time.get_ticks_msec() + 30000
	for _frame in range(2400):
		if Time.get_ticks_msec() >= deadline:
			break
		if int(field.story.progress.eventId) == event_id + 1 and field.story._pending.is_empty():
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		await get_tree().process_frame
	assert_eq(int(field.story.progress.eventId), event_id + 1, "须先完整播放真实海岸剧情")
	if int(field.story.progress.eventId) != event_id + 1:
		return
	for actor_id: int in [16, 17]:
		await _interact_with_coast_hostage(field, actor_id)
	field.queue_free()
	await get_tree().process_frame


func _interact_with_coast_hostage(field: FieldRuntime, actor_id: int) -> void:
	var npc := field.story._actor(actor_id)
	assert_false(npc.is_empty(), "原版剧情必须实际创建人质")
	if npc.is_empty():
		return
	assert_eq(int(npc.action), 104, "原版事件把两名人质设为倒地动作4")
	var pose := npc.duplicate(true)
	var packed := (int(npc.x) - 1) * 100 + int(npc.y)
	assert_true(field.story._instructions._op_place_actor([0, packed, 0, 0, 0]))
	field.story._actor(0).lastDirection = FieldAction.Facing.RIGHT
	field.story._actor(0).direction = FieldAction.Facing.DOWN | FieldAction.Facing.RIGHT
	assert_true(field._drain_effects())
	for _frame in range(3):
		field.advance(get_physics_process_delta_time())
		await get_tree().physics_frame
	for _interaction in range(3):
		assert_true(field.interact_npc(), "人质%d第%d次交互" % [actor_id, _interaction + 1])
		assert_true(field.dialogue.is_empty(), "两名人质原版没有普通对白，不应编造对话或报缺资源")
		field.advance(get_process_delta_time())
		await get_tree().process_frame
	var body: Dictionary = field._actors._actors[actor_id].body
	assert_eq([npc.action, npc.direction, npc.get("animationEndMode")],
		[pose.action, pose.direction, pose.get("animationEndMode")],
		"反复交互后保留原版倒地动作、朝向及结束规则")
	assert_eq([body.action, field._actors._actors[actor_id].group.visible], [4, true],
		"Godot实际呈现仍为倒地动作，而非只有剧情状态保留")


func test_rescue_entry() -> void:
	var field := _field(1, 42, Vector2i(3, 18))
	var reia_start := -1.0
	var reia_previous := -1.0
	var reia_moved := false
	var reia_backstep := 0.0
	var clown_frames: Array[int] = []
	var reia_before_reposition := Vector2.ZERO
	var reia_after_reposition := Vector2.ZERO
	for _frame in range(1600):
		var cursor := int(field.story.progress.cursor)
		if cursor == 22:
			var reia: Dictionary = field.story._actor(2)
			var x := float(reia.x)
			if reia_start < 0.0:
				reia_start = x
			if reia_previous >= 0.0:
				reia_backstep = maxf(reia_backstep, x - reia_previous)
			reia_previous = x
			reia_moved = reia_moved or (x > 8.0 and x < 12.0)
		if cursor == 27:
			var reia: Dictionary = field.story._actor(2)
			reia_before_reposition = Vector2(reia.x, reia.y)
		if cursor == 35:
			var reia: Dictionary = field.story._actor(2)
			reia_after_reposition = Vector2(reia.x, reia.y)
			var body: Dictionary = field._actors._actors.get(6, {}).get("body", {})
			var frame := int(body.get("frame", -1))
			if int(body.get("action", -1)) == 14 and not clown_frames.has(frame):
				clown_frames.append(frame)
		if cursor >= 43:
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		await get_tree().process_frame
	assert_gte(int(field.story.progress.cursor), 43)
	assert_almost_eq(reia_start, 12.0, 0.01)
	assert_true(reia_moved, "雷亚走向剧情目标时应经过中间位置")
	assert_lte(reia_backstep, 0.01, "移动途中不能向起点闪回")
	assert_eq(reia_before_reposition, Vector2(8, 12))
	assert_eq(reia_after_reposition, Vector2(12, 12), "原事件明确重新摆位")
	var ordered_frames := clown_frames.duplicate()
	ordered_frames.sort()
	assert_eq(clown_frames, ordered_frames, "小丑的出场帧应按顺序推进")
	assert_eq(clown_frames.size(), 4, "小丑的出场过程不能缺帧")
	assert_true(clown_frames.has(0) and clown_frames.has(3), "小丑的四帧出场动作应从头播到尾")


func test_rescue_setup_stays_covered_until_scene_reveal() -> void:
	var field := _field(1, 42, Vector2i(3, 18))
	var peak_alphas: Array[float] = []
	var setup: Array[Dictionary] = []
	field._story_performance_host.screen_covered.connect(func(_id: int, _color: int) -> void:
		peak_alphas.append(field._fade.color.a))
	field._story_performance_host.segment_finished.connect(func(_id: int) -> void:
		if int(field.story.progress.cursor) == 8:
			setup.append({"alpha": field._fade.color.a, "actor": field.story._actor(2).duplicate()}))
	for _frame in range(300):
		field.advance(get_process_delta_time())
		await get_tree().process_frame
		if int(field.story.progress.cursor) >= 9:
			break
	assert_eq(peak_alphas, [1.0, 1.0], "淡黑及保持片段的通知都必须发生在画面完全遮盖时")
	assert_eq(setup.size(), 1)
	assert_eq(setup[0].alpha, 1.0, "演员摆好后开始揭幕，不能中途闪现透明帧")
	assert_eq(Vector2(setup[0].actor.x, setup[0].actor.y), Vector2(12, 12))
	assert_almost_eq(field._fade.color.a, 0.0, 0.001, "揭幕后画面正常显示")


func test_opening_path() -> void:
	var field := _field(2, 0, Vector2i(1, 10), 173)
	var started := false
	var moved := false
	var backstep := 0.0
	var previous_x := 1.0
	for _frame in range(1200):
		var cursor := int(field.story.progress.cursor)
		if cursor == 192:
			started = true
			var hero: Dictionary = field.story._actor(0)
			var x := float(hero.x)
			backstep = maxf(backstep, previous_x - x)
			previous_x = x
			moved = moved or (x > 1.0 and x < 8.0)
		if cursor >= 193:
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		await get_tree().process_frame
	var hero: Dictionary = field.story._actor(0)
	assert_true(started and moved, "森林剧情移动必须经过起点与终点之间")
	assert_lte(backstep, 0.01, "森林剧情移动不能闪回")
	assert_gte(int(field.story.progress.cursor), 193, "森林剧情必须继续到下一段对白")
	assert_almost_eq(float(hero.x), 8.0, 0.01, "主角应走到原事件指定的位置")
	assert_almost_eq(float(hero.y), 10.0, 0.01)
	assert_eq(int(field.dialogue.get("group", -1)), 38, "走位后应显示原事件对白")


func test_party_leaves_for_rein() -> void:
	var field := _field(6, 4, Vector2i(12, 4), 103)
	assert_true(field.story._instructions._op_place_actor([3, 1504, 0, 0, 0]))
	assert_true(field.story._instructions._op_place_actor([8, 1305, 0, 0, 0]))
	assert_true(field._drain_effects())
	var bella_x := 15.0
	var companion_y := 5.0
	var companion_x := 13.0
	var bella_intermediate := false
	var companion_up_intermediate := false
	var companion_left_intermediate := false
	for _frame in range(1200):
		var cursor := int(field.story.progress.cursor)
		var bella: Dictionary = field.story._actor(3)
		var companion: Dictionary = field.story._actor(8)
		if cursor >= 109 and not bella.is_empty():
			var x := float(bella.x)
			bella_intermediate = bella_intermediate or (x > 13.0 and x < 15.0)
			bella_x = minf(bella_x, x)
		if cursor >= 113 and not companion.is_empty():
			var x := float(companion.x)
			var y := float(companion.y)
			companion_up_intermediate = companion_up_intermediate or (y > 4.0 and y < 5.0)
			companion_left_intermediate = companion_left_intermediate or (x > 12.0 and x < 13.0)
			companion_y = minf(companion_y, y)
			companion_x = minf(companion_x, x)
		if cursor >= 119:
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		await get_tree().process_frame
	assert_lt(bella_x, 14.5, "贝拉应向左离开，而不是被地形阻挡")
	assert_lt(companion_y, 4.5, "团员应先向上移动")
	assert_lt(companion_x, 12.5, "团员应随后向左移动")
	assert_true(bella_intermediate and companion_up_intermediate and companion_left_intermediate,
		"所有离场移动都应经过中间位置")
	assert_gte(int(field.story.progress.cursor), 119, "同行离场后剧情应继续")


func test_rein_approach_encounter() -> void:
	var field := _field(7, 5, Vector2i(9, 24))
	var guard_x := 18.0
	var bella_y := 25.0
	var guard_previous := 18.0
	var guard_backstep := 0.0
	var guard_intermediate := false
	var bella_intermediate := false
	for _frame in range(1600):
		var cursor := int(field.story.progress.cursor)
		var guard: Dictionary = field.story._actor(13)
		var bella: Dictionary = field.story._actor(3)
		if cursor >= 12 and not guard.is_empty():
			var x := float(guard.x)
			guard_backstep = maxf(guard_backstep, x - guard_previous)
			guard_previous = x
			guard_intermediate = guard_intermediate or (x > 12.0 and x < 18.0)
			guard_x = minf(guard_x, x)
		if cursor >= 18 and not bella.is_empty():
			var y := float(bella.y)
			bella_intermediate = bella_intermediate or (y > 24.0 and y < 25.0)
			bella_y = minf(bella_y, y)
		if cursor >= 28:
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		await get_tree().process_frame
	assert_almost_eq(guard_x, 12.0, 0.01, "前来拦路的团员应走到原事件指定的位置")
	assert_almost_eq(bella_y, 24.0, 0.01, "贝拉应向上走到原事件指定的位置")
	assert_true(guard_intermediate and bella_intermediate, "两名演员应连续经过中间位置")
	assert_lte(guard_backstep, 0.01, "团员不能在前进途中闪回")
	assert_gte(int(field.story.progress.cursor), 28, "遭遇剧情应继续")


func test_rein_approach_after_battle() -> void:
	var field := _field(8, 5, Vector2i(10, 26), 1)
	var guard_y := 26.0
	var bella_y := 24.0
	for _frame in range(1200):
		var cursor := int(field.story.progress.cursor)
		var guard: Dictionary = field.story._actor(13)
		var bella: Dictionary = field.story._actor(3)
		if cursor >= 17 and not guard.is_empty():
			guard_y = maxf(guard_y, float(guard.y))
		if cursor >= 24 and not bella.is_empty():
			bella_y = maxf(bella_y, float(bella.y))
		if cursor >= 29:
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		await get_tree().process_frame
	assert_gt(guard_y, 27.0, "战后团员应向下离开")
	assert_almost_eq(bella_y, 25.0, 0.01, "贝拉应向下走到原事件指定的位置")
	assert_gte(int(field.story.progress.cursor), 29, "战后剧情应继续")


func test_rein_city_bella_walks_south() -> void:
	var field := _field(9, 6, Vector2i(16, 2))
	var first_y := -1.0
	var last_y := -1.0
	var backstep := 0.0
	var moved := false
	for _frame in range(2400):
		var cursor := int(field.story.progress.cursor)
		var bella: Dictionary = field.story._actor(3)
		if cursor >= 48 and not bella.is_empty():
			var y := float(bella.y)
			if first_y < 0.0:
				first_y = y
			if last_y >= 0.0:
				backstep = maxf(backstep, last_y - y)
			last_y = y
			moved = moved or (y > 6.0 and y < 32.0)
			if cursor >= 49 and field.story._motions.is_empty():
				break
		if not field.dialogue.is_empty() and cursor != 49:
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		await get_tree().process_frame
	assert_true(moved, "贝拉必须沿道路实际向下移动")
	assert_almost_eq(first_y, 6.0, 0.1)
	assert_lte(backstep, 0.01, "向下移动时不能向上闪回")
	assert_almost_eq(last_y, 32.0, 0.01, "贝拉应到达原事件终点")
	assert_eq(int(field.dialogue.get("group", -1)), 14, "移动期间剧情应继续到下一段对白")
