extends "res://tests/unit/gut_case.gd"

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const FieldAction = preload("res://game/field/runtime/field_action/field_action.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")

enum StairInput { STICK, DPAD, KEYBOARD, TOUCH }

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


func test_real_stair_entry_uses_shared_detour() -> void:
	var previous_fps: int = Engine.max_fps
	Engine.max_fps = 60
	for input_source: int in StairInput.values():
		await _walk_real_stair(Vector2i(4, 24), Vector2(0.6, -0.9), input_source)
		await _walk_real_stair(Vector2i(2, 24), Vector2(-0.6, -0.9), input_source)
	Engine.max_fps = previous_fps


func _walk_real_stair(tile: Vector2i, stick: Vector2, input_source: int) -> void:
	var field: FieldRuntime = _field(1, 42, tile)
	var actor: FieldActor = field._actors._actors[0]["group"]
	assert_eq(int(field.story.progress.cursor), 0)
	await get_tree().physics_frame
	_press_stair_input(field, stick, input_source)
	var used_detour: bool = false
	for frame: int in range(180):
		field.advance(get_physics_process_delta_time())
		await get_tree().physics_frame
		used_detour = used_detour or actor._manual_detouring
		if int(field.story.progress.cursor) > 0:
			break
	assert_true(used_detour, "实际台阶侧墙应触发公共绕障，无需合成墙体")
	assert_gt(int(field.story.progress.cursor), 0, "真实地图通行后进入未改动的原剧情")
	assert_eq(int(field.story.progress.mapId), 42)
	assert_almost_eq(actor.position.x, (3.0 + 0.5) * FieldRuntime.TILE, 0.5,
		"各设备应从同一条实际台阶窄通道进入")
	print("REAL_STAIR input=%s start=%s final=%s cursor=%d" % [
		StairInput.keys()[input_source], tile, actor.position, int(field.story.progress.cursor)])
	field.queue_free()
	await get_tree().process_frame


func _press_stair_input(field: FieldRuntime, stick: Vector2, input_source: int) -> void:
	match input_source:
		StairInput.STICK:
			for axis: int in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
				var event: InputEventJoypadMotion = InputEventJoypadMotion.new()
				event.axis = axis
				event.axis_value = stick.x
				if axis == JOY_AXIS_LEFT_Y:
					event.axis_value = stick.y
				assert_true(field.handle_stick(event))
		StairInput.DPAD:
			var event: InputEventJoypadButton = InputEventJoypadButton.new()
			event.button_index = JOY_BUTTON_DPAD_UP
			event.pressed = true
			assert_true(field.handle_key(event))
		StairInput.KEYBOARD:
			var event: InputEventKey = InputEventKey.new()
			event.physical_keycode = KEY_UP
			event.pressed = true
			assert_true(field.handle_key(event))
		StairInput.TOUCH:
			field._touch_view.key_pressed.emit(TouchCode.Pad.UP)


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


func test_rescue_camera_follows_real_first_walk() -> void:
	var field: FieldRuntime = _field(1, 42, Vector2i(3, 17), 9)
	var start: Vector2 = Vector2.ZERO
	var moved: bool = false
	for _frame: int in range(60):
		field.advance(1.0 / 60.0)
		if field._story_camera.enabled:
			if start == Vector2.ZERO:
				start = field._camera.center
			elif field._camera.center.distance_to(start) > 0.1:
				moved = true
				break
		await get_tree().process_frame
	assert_eq(field._story_camera_mode, Story.CameraMode.PAN_FAST,
		"真实营救移动记录启用连续跟随")
	assert_true(moved, "真实移动片段中 Godot 镜头位置随角色推进")


func test_real_story_pan_waits_for_arrival_before_next_record() -> void:
	var field: FieldRuntime = _field(88, 95, Vector2i(15, 26), 6)
	var saw_wait: bool = false
	var moved: bool = false
	var origin: Vector2 = Vector2.ZERO
	for _frame: int in range(360):
		field.advance(1.0 / 60.0)
		if field._camera_pan_id >= 0:
			saw_wait = saw_wait or field.story._pending.get("kind") == "camera"
			if origin == Vector2.ZERO:
				origin = field._camera_pan_actor.position
			elif field._camera_pan_actor.position.distance_to(origin) > 0.1:
				moved = true
		if saw_wait and field._camera_pan_id < 0:
			break
		await get_tree().physics_frame
	assert_true(saw_wait and moved, "真实事件的慢速镜头移动期间必须等待")
	assert_lt(field._camera_pan_id, 0, "真实镜头到位后完成等待")
	assert_gte(int(field.story.progress.cursor), 9, "到位后才继续原剧情下一条")


func test_story_fade_then_dialogue_releases_cover() -> void:
	var field: FieldRuntime = _field(92, 0, Vector2i(8, 8), 2)
	var deadline: int = Time.get_ticks_msec() + 8000
	for _frame: int in range(300):
		if Time.get_ticks_msec() >= deadline:
			break
		field.advance(get_process_delta_time())
		await get_tree().process_frame
		if not field.dialogue.is_empty():
			break
	assert_false(field.dialogue.is_empty(), "真实剧情淡黑后进入对白")
	assert_false(field._fade.visible, "对白显示时不再保留前一淡黑片段的遮罩")
	assert_false(field._cover.visible)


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


func test_rescue_battle_return_repositions_during_blackout() -> void:
	var field: FieldRuntime = _field(2, 42, Vector2i(9, 12), 2)
	var handoffs: Array[Dictionary] = []
	var reveal_alphas: Array[float] = []
	field._story_performance_host.fade_changed.connect(func(_id: int, color: int, alpha: float) -> void:
		if color == 0 and int(field.story.progress.cursor) == 10:
			reveal_alphas.append(alpha))
	field._story_performance_host.segment_finished.connect(func(_id: int) -> void:
		if int(field.story.progress.cursor) == 10:
			handoffs.append({"hero": field.story._actor(0).duplicate(),
				"reia": field.story._actor(2).duplicate(),
				"clown": field.story._actor(6).duplicate(),
				"visible": field._fade.visible, "alpha": field._fade.color.a}))
	var deadline: int = Time.get_ticks_msec() + 8000
	for _frame: int in range(400):
		if Time.get_ticks_msec() >= deadline:
			break
		field.advance(get_process_delta_time())
		await get_tree().process_frame
		if int(field.story.progress.cursor) >= 11:
			break
	assert_eq(handoffs.size(), 1, "战后摆位后须进入揭幕")
	if handoffs.is_empty():
		return
	assert_true(handoffs[0].visible and handoffs[0].alpha == 1.0, "揭幕接手时保持不透明黑幕")
	assert_eq(Vector2(handoffs[0].hero.x, handoffs[0].hero.y), Vector2(9, 12))
	assert_eq(Vector2(handoffs[0].reia.x, handoffs[0].reia.y), Vector2(12, 12))
	assert_eq(Vector2(handoffs[0].clown.x, handoffs[0].clown.y), Vector2(6, 12))
	assert_true(reveal_alphas.has(0.0), "揭幕结束后恢复透明，下一条闪光可立即接手")


func test_rescue_blackout_covers_rendered_scene() -> void:
	var field: FieldRuntime = _field(2, 42, Vector2i(9, 12), 3)
	field._story_performance_host.set_active(false)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	for point: Vector2i in [Vector2i(100, 100), Vector2i(200, 120), Vector2i(300, 160)]:
		var pixel: Color = image.get_pixel(point.x, point.y)
		assert_lt(maxf(pixel.r, maxf(pixel.g, pixel.b)), 0.02,
			"黑幕保持期间实际画面应为黑色")


func test_dialogue_backdrop_and_fade_are_independent() -> void:
	var field: FieldRuntime = _field(1, 42, Vector2i(6, 12), 26)
	var host := field._story_performance_host
	host.set_active(true)
	host._animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var fade := {"kind": "fade", "color": 0, "start_alpha": 1.0, "final_alpha": 0.0}
	assert_true(host.play_segment(&"fade_out", 930, fade))
	host._animation_player.advance(0.2)
	assert_almost_eq(field._fade.color.a, 0.5, 0.001)
	assert_true(host.cancel_segment(930))
	assert_true(field._dialogue_backdrop.visible, "结束渐变不能关闭即时黑幕")

	assert_true(host.play_segment(&"fade_out", 931, fade))
	host._animation_player.advance(0.2)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var covered: Image = get_viewport().get_texture().get_image()
	var pixel: Color = covered.get_pixel(200, 100)
	assert_lt(maxf(pixel.r, maxf(pixel.g, pixel.b)), 0.02, "即时黑幕覆盖正在进行的渐变")
	assert_true(field.story._instructions._op_screen_effect(
		[Story.ScreenEffect.DIALOGUE_BACKDROP, 0, 0, 0, 0]))
	assert_true(field._drain_effects())
	assert_false(field._dialogue_backdrop.visible)
	assert_true(field._chat_view.visible)
	assert_almost_eq(field._fade.color.a, 0.5, 0.001, "取消黑幕不改变渐变进度")
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var fading: Image = get_viewport().get_texture().get_image()
	assert_gt(_lit_pixels(fading, Rect2i(0, 0, 400, 180)), 0, "取消黑幕后显示尚未结束的渐变")
	host._animation_player.advance(0.1)
	assert_almost_eq(field._fade.color.a, 0.25, 0.001, "渐变仍由原时间轴继续")
	assert_true(host.cancel_segment(931))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var revealed: Image = get_viewport().get_texture().get_image()
	assert_gt(_changed_pixels(fading, revealed, Rect2i(0, 0, 400, 180)), 0,
		"结束渐变后画面继续变化")


func test_rescue_dialogue_backdrop_and_reveal_render() -> void:
	var field: FieldRuntime = _field(1, 42, Vector2i(6, 12), 26)
	assert_true(field.story._instructions._op_place_actor([2, 812, 0, 0, 0]))
	assert_true(field._drain_effects())
	field._refresh()
	assert_eq(int(field.dialogue.get("group", -1)), 2, "真实事件进入黑底对白")
	assert_true(field._dialogue_backdrop.visible and field._chat_view.visible)
	field._set_cover_state(0, true)
	field._set_cover_state(0, false)
	assert_true(field._dialogue_backdrop.visible, "普通遮罩结束不能解除对白黑底")
	field._chat_view.advance(1.0)
	field._chat_view.reveal_text_page()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	var pixel: Color = image.get_pixel(200, 100)
	assert_lt(maxf(pixel.r, maxf(pixel.g, pixel.b)), 0.02, "对白期间地图与角色被黑底遮住")
	assert_gt(_lit_pixels(image, Rect2i(0, 184, 400, 56)), 0, "黑底上实际绘制对白")
	field._chat_view._text_label.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var without_text: Image = get_viewport().get_texture().get_image()
	field._chat_view._text_label.visible = true
	assert_gt(_changed_pixels(image, without_text, Rect2i(0, 200, 400, 35)), 0,
		"黑底对白的正文实际绘制在画面上")
	assert_eq(Vector2(field.story._actor(2).x, field.story._actor(2).y), Vector2(8, 12))

	var placement_at_reveal: Array[Dictionary] = []
	field._dialogue_backdrop.visibility_changed.connect(func() -> void:
		if not field._dialogue_backdrop.visible:
			placement_at_reveal.append({
				"reia": field._actors._actors[2].group.position,
				"clown": field._actors._actors[6].group.position,
			}))
	for _step in range(40):
		if int(field.story.progress.cursor) != 27:
			break
		assert_true(field._dialogue_backdrop.visible, "对白结束前保持黑底")
		assert_true(field.confirm_dialogue())
		if int(field.story.progress.cursor) != 27:
			break
		await get_tree().process_frame
	assert_eq(int(field.story.progress.cursor), 35, "摆位和取消黑幕不增加等待")
	assert_eq(Vector2(field.story._actor(2).x, field.story._actor(2).y), Vector2(12, 12))
	assert_eq(Vector2(field.story._actor(6).x, field.story._actor(6).y), Vector2(9, 12))
	assert_eq(placement_at_reveal, [{"reia": Vector2(200, 200), "clown": Vector2(152, 200)}],
		"取消黑幕时两个演员节点已完成摆位")
	assert_false(field._fade.visible)
	assert_false(field._cover.visible)
	assert_false(field._dialogue_backdrop.visible)
	await RenderingServer.frame_post_draw
	image = get_viewport().get_texture().get_image()
	assert_gt(_lit_pixels(image, Rect2i(0, 0, 400, 180)), 0, "揭幕后实际画面恢复")


func _lit_pixels(image: Image, area: Rect2i) -> int:
	var count := 0
	for y in range(area.position.y, area.end.y, 4):
		for x in range(area.position.x, area.end.x, 4):
			var pixel := image.get_pixel(x, y)
			if maxf(pixel.r, maxf(pixel.g, pixel.b)) > 0.1:
				count += 1
	return count


func _changed_pixels(first: Image, second: Image, area: Rect2i) -> int:
	var count := 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var a := first.get_pixel(x, y)
			var b := second.get_pixel(x, y)
			if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.1:
				count += 1
	return count


func test_covered_wait_hands_real_actor_placement_to_reveal() -> void:
	var field: FieldRuntime = _field(65, 136, Vector2i(4, 5), 9)
	var handoffs: Array[Dictionary] = []
	field._story_performance_host.cover_changed.connect(func(_id: int, _color: int, enabled: bool) -> void:
		if not enabled:
			handoffs.append({"actor": field.story._actor(3).duplicate(),
				"fade_visible": field._fade.visible, "fade_alpha": field._fade.color.a,
				"cover_visible": field._cover.visible}))
	var saw_wait: bool = false
	var wait_exposed: bool = false
	var deadline: int = Time.get_ticks_msec() + 8000
	for _frame: int in range(400):
		if Time.get_ticks_msec() >= deadline:
			break
		field.advance(get_process_delta_time())
		await get_tree().process_frame
		if int(field.story.progress.cursor) == 13:
			saw_wait = true
			wait_exposed = wait_exposed or not field._cover.visible or field._cover.color.a != 1.0
		if int(field.story.progress.cursor) >= 16:
			break
	assert_true(saw_wait and not wait_exposed, "真实剧情的带色等待必须全程使用不透明黑幕")
	assert_eq(handoffs.size(), 1, "等待黑幕只在揭幕接手后解除一次")
	if handoffs.is_empty():
		return
	assert_eq(Vector2(handoffs[0].actor.x, handoffs[0].actor.y), Vector2(5, 7),
		"后续演员须按记录直接摆位")
	assert_true(handoffs[0].fade_visible and handoffs[0].fade_alpha == 1.0 \
		and not handoffs[0].cover_visible, "摆位后的揭幕接手瞬间不能暴露场景")
	assert_almost_eq(field._fade.color.a, 0.0, 0.001, "原剧情揭幕完成后恢复显示")


func test_infirmary_placement_stays_covered_until_reveal() -> void:
	var field: FieldRuntime = _field(33, 128, Vector2i(4, 3), 162)
	var handoffs: Array[Dictionary] = []
	field._story_performance_host.segment_finished.connect(func(_id: int) -> void:
		if int(field.story.progress.cursor) == 168:
			handoffs.append({"hero": field.story._actor(0).duplicate(),
				"companion": field.story._actor(3).duplicate(),
				"visible": field._fade.visible, "alpha": field._fade.color.a}))
	var deadline: int = Time.get_ticks_msec() + 8000
	for _frame: int in range(400):
		if Time.get_ticks_msec() >= deadline:
			break
		field.advance(get_process_delta_time())
		await get_tree().process_frame
		if int(field.story.progress.cursor) >= 169:
			break
	assert_eq(handoffs.size(), 1, "保持黑幕后须进入原剧情揭幕")
	if handoffs.is_empty():
		return
	assert_true(handoffs[0].visible and handoffs[0].alpha == 1.0, "摆位和揭幕交接须完全遮盖")
	assert_eq(Vector2(handoffs[0].hero.x, handoffs[0].hero.y), Vector2(4, 5))
	assert_eq(Vector2(handoffs[0].companion.x, handoffs[0].companion.y), Vector2(4, 3))
	assert_almost_eq(field._fade.color.a, 0.0, 0.001, "按剧情揭幕后恢复显示")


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


## evt0009 第 6–11 条：定在 (16,2)，跟随主角走到 (16,8)，等待后开口。
## 原版 Map_posFOCUS 的模式 2 只向目标推进，地图上沿把可见原点限制在 y=0..16。
func test_rein_city_walk_keeps_the_town_in_frame_until_first_dialogue() -> void:
	var field := _field(9, 5, Vector2i(10, 28))
	field.story.progress.warpEnabled["6"] = true
	field.press(KEY_DOWN)
	var origins: Array[Vector2] = []
	var fps := Engine.max_fps
	var steps := Engine.max_physics_steps_per_frame
	for _frame in range(900):
		field.advance(get_process_delta_time())
		if int(field.story.progress.mapId) == 6 and int(field.story.progress.cursor) >= 8:
			# 模拟 Web 长帧，允许物理步追上 250 ms 内的角色移动。
			Engine.max_fps = 4
			Engine.max_physics_steps_per_frame = 16
			var origin := -field._world_viewport.canvas_transform.origin
			if origins.is_empty() or origins.back() != origin:
				origins.append(origin)
		if not field.dialogue.is_empty():
			break
		await get_tree().process_frame
	Engine.max_fps = fps
	Engine.max_physics_steps_per_frame = steps
	assert_eq(int(field.dialogue.get("group", -1)), 0)
	var previous := Vector2(64, 0)
	for origin in origins:
		if origin.x != 64 or origin.y < previous.y or origin.y > 16:
			fail_test("进城镜头偏离主角路线：%s" % [origins])
			return
		previous = origin
	assert_eq(previous, Vector2(64, 16), "首段对话前镜头应停在主角所在格：%s" % [origins])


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
