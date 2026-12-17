extends "res://tests/unit/gut_case.gd"

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")

class Slot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}


func _open_npc_path(terrain: Dictionary) -> Array[Vector2i]:
	for y in range(1, int(terrain.height_tiles) - 1):
		var row: Array = terrain.cell_flags[y]
		for x in range(1, int(terrain.width_tiles) - 5):
			if row.slice(x, x + 5).all(func(flag: int) -> bool: return (flag & 7) == 0):
				return [Vector2i(x, y), Vector2i(x + 4, y)]
	return []


func test_npc_scripted_movement_does_not_block_player_input() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var store := Slot.new()
	store.progress = Story.initial_progress(0, 2)
	Story.place_hero(store.progress, 32, Vector2i(27, 11))
	store.progress.eventId = 47
	for _index in range(3):
		store.progress.monsters.append({"species": 49, "level": 80,
			"nativeArguments": [49, 80, 0, -1, 0], "nickname": 0, "experience": 0})
	store.progress.partyOrder = [0, 1, 2]
	var field = FieldScene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(store, 0, resources, AssetCatalog))
	var path := _open_npc_path(resources.load_map(32).terrain)
	assert_eq(path.size(), 2, "测试地图须有可通行的 NPC 行走路径")
	if path.size() != 2:
		return
	field.story._instructions._op_place_actor([21, path[0].x * 100 + path[0].y, 0, 0, 0])
	field.story._instructions._op_move_actor([21, path[1].x * 100 + path[1].y, 0, 0, 0])
	assert_true(field._drain_effects())
	var before := float(field.story._actor(0).x)
	var event := InputEventKey.new()
	event.physical_keycode = KEY_RIGHT
	event.pressed = true
	assert_true(field.handle_key(event))
	for _frame in range(60):
		field.advance(get_process_delta_time())
		await get_tree().process_frame
		if float(field.story._actor(0).x) > before:
			break
	assert_gt(float(field.story._actor(0).x), before, "NPC 行走不应挡住主角移动")
	assert_false(field._motions.is_empty(), "NPC 移动应继续，而不是为了输入被取消")


func test_story_battle_return() -> void:
	Engine.time_scale = 1.0
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var store := Slot.new()
	store.progress = Story.initial_progress(0, 2)
	Story.place_hero(store.progress, 5, Vector2i(9, 24))
	store.progress.eventId = 7
	store.progress.monsters = []
	for _index in range(3):
		store.progress.monsters.append({"species": 49, "level": 80,
			"nativeArguments": [49, 80, 0, -1, 0], "nickname": 0, "experience": 0})
	store.progress.partyOrder = [0, 1, 2]
	var field = FieldScene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(store, 0, resources, AssetCatalog))
	var deadline := Time.get_ticks_msec() + 75000
	var reached_battle := false
	var won := false
	var moved := false
	var removed := false
	var waiting: bool = false
	var samples: Array = []
	var returned := false
	for _frame in range(12000):
		if Time.get_ticks_msec() >= deadline:
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		if field.battle_view != null:
			reached_battle = true
			var view = field.battle_view
			if not view.auto_mode and view.phase in ["command", "target"]:
				view.press("Book")
			if view.battle.result == "won":
				won = true
			if view.phase == "result":
				view.press("Enter")
		if field.story.progress.eventId == 8 and int(field.story.progress.cursor) == 17:
			returned = field.battle_view == null and field.story._pending.get("kind") != "battle"
			var member: Dictionary = field.story._actor(13)
			if not member.is_empty():
				waiting = waiting or (field.story._pending.get("kind") == "timeline" and \
					int(field.story._pending.get("opcode", -1)) == Story.Op.WAIT)
				samples.append([float(member.x), float(member.y)])
				moved = moved or float(member.y) > 26.0
		if moved and field.story.progress.eventId == 8 and field.story._actor(13).is_empty():
			removed = true
			break
		await get_tree().process_frame
	assert_true(reached_battle, "事件7须实际进入战斗")
	assert_true(won, "须通过真实战斗获胜")
	assert_true(returned, "战斗视图和剧情战斗等待必须在事件8走位前结束")
	assert_true(moved, "事件8演员13须实际走位")
	assert_true(waiting, "演员移动期间须按剧情等待完成后继续")
	assert_true(removed, "事件8演员13须在原版指令处移除")
	assert_true(not samples.is_empty(), "事件8等待期间至少观测到一次演员移动")
	assert_true(field.story.trace.has("evt8#18:%d" % Story.Op.REMOVE_ACTOR),
		"须执行剧情中的移除指令，而不是提前销毁演员")


func test_anna_clown_victory_returns_to_story() -> void:
	var members: Array[Dictionary] = []
	for species: int in [110, 15, 106]:
		members.append({"species": species, "level": 99,
			"nativeArguments": [species, 99, 1, 57, 0], "brainCurrent": 16,
			"passiveSlots": [[142, 6], [45, 6], [130, 6], [0, 0], [0, 0], [0, 0]],
			"nickname": 0, "experience": 0})
	await _anna_clown_return(members, "won")


func test_anna_clown_defeat_returns_to_story() -> void:
	var members: Array[Dictionary] = []
	for _index in range(3):
		members.append({"species": 49, "level": 1,
			"nativeArguments": [49, 1, 0, -1, 0], "nickname": 0, "experience": 0})
	await _anna_clown_return(members, "lost")


func _anna_clown_return(members: Array[Dictionary], expected_result: String) -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var store := Slot.new()
	store.progress = Story.initial_progress(0, 2)
	Story.place_hero(store.progress, 26, Vector2i(19, 32))
	store.progress.eventId = 32
	# 原版开战前的黑幕检查点；记录 84 开战，85 回满，事件 33 以战斗返回触发器 8 继续。
	store.progress.cursor = 83
	store.progress.monsters = members
	store.progress.partyOrder = [0, 1, 2]
	var field = FieldScene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(store, 0, resources, AssetCatalog))
	var deadline := Time.get_ticks_msec() + 120000
	var entered := false
	var completed_results: Array[String] = []
	var resumed := false
	var finished := false
	var final_dialogue := false
	for _frame in range(12000):
		if Time.get_ticks_msec() >= deadline:
			break
		if int(field.story.progress.eventId) == 33 and int(field.dialogue.get("group", -1)) == 33:
			final_dialogue = true
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		if field.battle_view != null:
			var view = field.battle_view
			if not entered:
				entered = true
				# 败北可在同一次推进中提交并移除战斗视图，下一帧不一定还能读到结果。
				view.completed.connect(func(outcome: Dictionary) -> void:
					completed_results.append(outcome.result))
			if not view.auto_mode and view.phase in ["command", "target"]:
				view.press("Book")
			if view.phase in ["result", "defeat"]:
				view.press("Enter")
		if int(field.story.progress.eventId) == 33 and int(field.dialogue.get("group", -1)) == 0:
			resumed = field.battle_view == null and field.story._pending.get("kind") == "dialogue"
		if int(field.story.progress.eventId) == 34:
			finished = int(field.story.progress.quest) == 20
			break
		await get_tree().process_frame
	assert_true(entered, "须实际进入营救安娜的小丑战斗")
	assert_eq(completed_results, [expected_result], "真实战斗须且仅须提交一次预期终局")
	assert_true(resumed, "退出战斗后须到达原版后续对白")
	assert_true(finished and final_dialogue, "完整播放战后剧情并推进任务，不能停在黑幕或中途对白")
	if not finished:
		return
	var anna: Dictionary = field.story._actor(10)
	var bella: Dictionary = field.story._actor(3)
	assert_eq([field.story.progress.mapId, anna.x, anna.y, bella.action], [128, 6, 4, 104],
		"原事件结尾回到病房，安娜在床边，贝拉保持躺卧动作")


func test_anna_first_appearance_after_battles() -> void:
	Engine.time_scale = 1.0
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var store := Slot.new()
	store.progress = Story.initial_progress(0, 2)
	Story.place_hero(store.progress, 26, Vector2i(19, 32))
	store.progress.eventId = 30
	for _index in range(3):
		store.progress.monsters.append({"species": 49, "level": 80,
			"nativeArguments": [49, 80, 0, -1, 0], "nickname": 0, "experience": 0})
	store.progress.partyOrder = [0, 1, 2]
	var field = FieldScene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(store, 0, resources, AssetCatalog))
	var deadline := Time.get_ticks_msec() + 50000
	var before_placement := false
	var before_camera_reaches_anna := false
	var entered_view := false
	var reached_dialogue := false
	var view: Dictionary = {}
	var actor: Dictionary = {}
	var enemy_positions := {}
	var enemy_moved := {18: false, 19: false}
	for _frame in range(12000):
		if Time.get_ticks_msec() >= deadline:
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		for enemy_id in [18, 19]:
			var enemy: Dictionary = field.story._actor(enemy_id)
			if enemy.is_empty():
				continue
			var pos := Vector2(float(enemy.x), float(enemy.y))
			if enemy_positions.has(enemy_id) and pos.distance_to(enemy_positions[enemy_id]) > 0.01:
				enemy_moved[enemy_id] = true
			enemy_positions[enemy_id] = pos
		if field.battle_view != null:
			var battle = field.battle_view
			if not battle.auto_mode and battle.phase in ["command", "target"]:
				battle.press("Book")
			if battle.phase == "result":
				battle.press("Enter")
		if field.story.progress.eventId == 32:
			actor = field.story._actor(10)
			view = field._actors._actors.get(10, {})
			if int(field.story.progress.cursor) < 6 and actor.is_empty() and view.is_empty():
				before_placement = true
			if not actor.is_empty() and not view.is_empty():
				var pos: Vector2 = field._world_viewport.canvas_transform.origin + field._point(actor)
				var bounds: Rect2 = view.body.get("bounds", Rect2())
				var in_view := Rect2(Vector2.ZERO, Vector2(400, 240)).intersects(
					Rect2(pos + bounds.position, bounds.size))
				before_camera_reaches_anna = before_camera_reaches_anna or \
					(int(field.dialogue.get("group", -1)) == 0 and not in_view)
				entered_view = entered_view or in_view
			if int(field.dialogue.get("group", -1)) == 1:
				reached_dialogue = true
				break
		await get_tree().process_frame
	assert_true(before_placement, "安娜在事件放置指令之前不应存在")
	assert_true(before_camera_reaches_anna, "首次对白前安娜应位于镜头之外")
	assert_true(entered_view, "镜头随主角行走时应看到安娜")
	assert_true(reached_dialogue, "事件32应到达发现安娜的对白")
	assert_true(enemy_moved[18], "第一名敌人应实际移动")
	assert_true(enemy_moved[19], "第二名敌人应实际移动")
	if not reached_dialogue or actor.is_empty() or view.is_empty() or view.body.is_empty():
		return
	assert_eq([actor.x, actor.y], [22, 7])
	assert_eq(view.body.path, "npc/n_f_10")
	assert_almost_eq(float(field.story._actor(0).y), 7.0, 0.001,
		"原事件等待75帧后主角应走到安娜附近")
	var screen_pos: Vector2 = field._world_viewport.canvas_transform.origin + field._point(actor)
	assert_true(Rect2(Vector2.ZERO, Vector2(400, 240)).has_point(screen_pos),
		"发现安娜的对白打开时，安娜应在镜头内")
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var with_anna := get_viewport().get_texture().get_image()
	view.group.visible = false
	await RenderingServer.frame_post_draw
	var without_anna := get_viewport().get_texture().get_image()
	view.group.visible = true
	var changed_pixels := 0
	for y in range(maxi(0, int(screen_pos.y) - 32), mini(240, int(screen_pos.y) + 10)):
		for x in range(maxi(0, int(screen_pos.x) - 20), mini(400, int(screen_pos.x) + 20)):
			if with_anna.get_pixel(x, y) != without_anna.get_pixel(x, y):
				changed_pixels += 1
	assert_gt(changed_pixels, 0, "安娜不仅有绘制节点，还应产生实际屏幕像素")
	var escape_deadline := Time.get_ticks_msec() + 25000
	var enemy_removed := false
	for _frame in range(6000):
		if Time.get_ticks_msec() >= escape_deadline:
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(get_process_delta_time())
		if field.story._actor(19).is_empty():
			enemy_removed = true
			break
		await get_tree().process_frame
	assert_true(enemy_removed, "救出安娜后敌人应正常退场")
