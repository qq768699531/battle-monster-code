extends "res://tests/unit/gut_case.gd"

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const FieldActor = preload("res://game/field/actors/actor/actor.gd")
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")
const FIELD_EVENT_ID := 9999
const COAST_MAP_ID := 7
const COAST_START_TILE := Vector2i(20, 10)

enum InputSource { STICK, DPAD, KEYBOARD, TOUCH }


class FieldInputEntry extends "res://game/prime/entry/entry.gd":
	func _ready() -> void:
		set_process(false)
		set_process_input(true)


class StorySlot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, value: Dictionary) -> int:
		progress = value.duplicate(true)
		return OK


class TerrainWall extends Node2D:
	var map: BattleMap
	var previous: Dictionary = {}

	func _exit_tree() -> void:
		for cell: Vector2i in previous:
			map._cell_flags[cell.y][cell.x] = previous[cell]


func _make_field(map_id: int, tile: Vector2i) -> FieldRuntime:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var store := StorySlot.new()
	store.progress = Story.initial_progress(0, 2)
	Story.place_hero(store.progress, map_id, tile)
	store.progress.eventId = FIELD_EVENT_ID
	store.progress.monsters = [{"species": 49, "level": 10,
		"nativeArguments": [49, 10, 0, -1, 0], "nickname": 0, "experience": 0,
		"hp": 100, "sp": 100}]
	store.progress.partyOrder = [0]
	var scene: PackedScene = load("res://game/field/runtime/field_runtime/field_runtime.tscn")
	var field := scene.instantiate() as FieldRuntime
	add_child_autofree(field)
	assert_true(field.start_slot(store, 0, resources, AssetCatalog))
	field.story._battle_returned = true
	field.story._step_index_idle = true
	field.story.progress.cursor = Story.STEP_INDEX_TRIGGER
	field.story.pump()
	assert_true(field._drain_effects())
	return field


func _make_input_entry(field: FieldRuntime) -> FieldInputEntry:
	var entry := FieldInputEntry.new()
	for node_name: String in ["Title", "Background", "PrimeView"]:
		var node := Node2D.new()
		node.name = node_name
		entry.add_child(node)
	add_child_autofree(entry)
	entry._field = field
	return entry


func _push_stick(entry: FieldInputEntry, axis: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	entry._input(event)


func _push_dpad(entry: FieldInputEntry, button_index: int, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button_index
	event.pressed = pressed
	entry._input(event)


func _advance(field: FieldRuntime) -> void:
	field.advance(get_process_delta_time())
	await get_tree().process_frame


func _advance_physics_step(field: FieldRuntime) -> void:
	field.advance(get_process_delta_time())
	await get_tree().physics_frame
	await get_tree().process_frame


func _add_wall(field: FieldRuntime, position: Vector2, size: Vector2) -> TerrainWall:
	var wall := TerrainWall.new()
	wall.position = position
	wall.map = field._actors._collision_map
	var first := Vector2i(floori((position.x - size.x / 2.0) / BattleMap.TILE_SIZE),
		floori((position.y - size.y / 2.0) / BattleMap.TILE_SIZE))
	var last := Vector2i(ceili((position.x + size.x / 2.0) / BattleMap.TILE_SIZE),
		ceili((position.y + size.y / 2.0) / BattleMap.TILE_SIZE))
	for y: int in range(maxi(0, first.y), mini(wall.map.size_tiles.y, last.y)):
		for x: int in range(maxi(0, first.x), mini(wall.map.size_tiles.x, last.x)):
			var cell := Vector2i(x, y)
			wall.previous[cell] = wall.map._cell_flags[y][x]
			wall.map._cell_flags[y][x] = 1
	field.add_child(wall)
	return wall


func test_narrow_route_matches_stick_dpad_keyboard_and_touch() -> void:
	var previous_fps: int = Engine.max_fps
	Engine.max_fps = 60
	var reference: Vector2 = await _measure_narrow_route(InputSource.STICK, false)
	for input_source: int in [InputSource.DPAD, InputSource.KEYBOARD, InputSource.TOUCH]:
		var result: Vector2 = await _measure_narrow_route(input_source, false)
		assert_lt(result.distance_to(reference), 3.0, "同一窄地形的设备路径应一致")
	await _measure_narrow_route(InputSource.STICK, true)
	await _measure_narrow_route(InputSource.DPAD, true)
	Engine.max_fps = previous_fps


func _measure_narrow_route(input_source: int, reverse: bool) -> Vector2:
	var field: FieldRuntime = _make_field(42, Vector2i(8, 24))
	var entry: FieldInputEntry = _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var start: Vector2 = actor.position
	var walls: Array[TerrainWall] = [
		_add_wall(field, start + Vector2(32, 0), Vector2(16, 16)),
		_add_wall(field, start + Vector2(64, -16), Vector2(16, 16)),
		_add_wall(field, start + Vector2(40, -32), Vector2(128, 16)),
		_add_wall(field, start + Vector2(40, 48), Vector2(128, 16))]
	await get_tree().physics_frame
	_set_narrow_direction(entry, field, input_source, Vector2i.RIGHT)
	assert_eq(actor._manual_velocity, Vector2.RIGHT * 120.0)
	var saw_detour: bool = false
	var reverse_frame: int = -1
	var resumed: bool = false
	var previous_progress: float = actor.position.x
	var largest_backstep: float = 0.0
	for frame: int in range(180):
		field.advance(get_physics_process_delta_time())
		await get_tree().physics_frame
		if saw_detour and not reverse and not actor._manual_detouring:
			largest_backstep = maxf(largest_backstep, previous_progress - actor.position.x)
		previous_progress = actor.position.x
		saw_detour = saw_detour or actor._manual_detouring
		if reverse and saw_detour and reverse_frame < 0:
			reverse_frame = frame
			_set_narrow_direction(entry, field, input_source, Vector2i.LEFT, Vector2i.RIGHT)
		if reverse_frame >= 0 and not resumed and frame >= reverse_frame + 15:
			assert_lt(actor.position.x, start.x - 4.0, "手柄反向应离开窄入口")
			_set_narrow_direction(entry, field, input_source, Vector2i.RIGHT, Vector2i.LEFT)
			resumed = true
		if actor.position.x > start.x + 32.0 and actor.position.x < start.x + 47.0:
			assert_gte(absf(actor.position.y - start.y), 15.5, "必须沿合法侧路，不能穿过挡路地形")
		if actor.position.x >= start.x + 88.0:
			break
	assert_true(saw_detour)
	assert_gte(actor.position.x, start.x + 88.0, "窄地形应能自动绕行通过")
	if not reverse:
		assert_lte(largest_backstep, 0.5, "恢复请求方向后不得回环")
	var result: Vector2 = actor.position - start
	print("PAD_NARROW source=%s reverse=%s displacement=%s" % [
		InputSource.keys()[input_source], reverse, result])
	for wall: TerrainWall in walls:
		wall.queue_free()
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	return result


func _set_narrow_direction(entry: FieldInputEntry, field: FieldRuntime, input_source: int,
		direction: Vector2i, previous: Vector2i = Vector2i.ZERO) -> void:
	if input_source == InputSource.STICK:
		_push_stick(entry, JOY_AXIS_LEFT_X, float(direction.x) * 0.6)
		_push_stick(entry, JOY_AXIS_LEFT_Y, 0.0)
		return
	_narrow_digital_input(entry, field, input_source, direction, true)
	if previous != Vector2i.ZERO:
		_narrow_digital_input(entry, field, input_source, previous, false)


func _narrow_digital_input(entry: FieldInputEntry, field: FieldRuntime, input_source: int,
		direction: Vector2i, pressed: bool) -> void:
	var button: int = JOY_BUTTON_DPAD_RIGHT
	var keycode: int = KEY_RIGHT
	var touch: int = TouchCode.Pad.RIGHT
	if direction.x < 0:
		button = JOY_BUTTON_DPAD_LEFT
		keycode = KEY_LEFT
		touch = TouchCode.Pad.LEFT
	match input_source:
		InputSource.DPAD:
			_push_dpad(entry, button, pressed)
		InputSource.KEYBOARD:
			var event: InputEventKey = InputEventKey.new()
			event.physical_keycode = keycode
			event.pressed = pressed
			entry._input(event)
		InputSource.TOUCH:
			if pressed:
				field._touch_view.key_pressed.emit(touch)
			else:
				field._touch_view.key_released.emit(touch)


func _measure_right_wall(input_source: int, seed_stick: bool) -> Vector2:
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	assert_false(field._motions_paused(), "field must be able to advance for source %s" % input_source)
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var start_position := actor.position
	var wall := _add_wall(field, start_position + Vector2(32.0, 0.0),
		Vector2(16.0, 1000.0))
	await get_tree().physics_frame
	if seed_stick:
		_push_stick(entry, JOY_AXIS_LEFT_X, -0.6)
		_push_stick(entry, JOY_AXIS_LEFT_Y, 0.1)
	match input_source:
		InputSource.STICK:
			_push_stick(entry, JOY_AXIS_LEFT_X, 0.6)
			_push_stick(entry, JOY_AXIS_LEFT_Y, 0.0)
		InputSource.DPAD:
			_push_dpad(entry, JOY_BUTTON_DPAD_RIGHT, true)
		InputSource.KEYBOARD:
			var key := InputEventKey.new()
			key.physical_keycode = KEY_RIGHT
			key.pressed = true
			entry._input(key)
		InputSource.TOUCH:
			field._touch_view.key_pressed.emit(TouchCode.Pad.RIGHT)
	if input_source != InputSource.STICK:
		assert_eq(field._walk_stick.direction, Vector2.ZERO,
			"方向键应接管上一条摇杆输入")
	assert_eq(field._walk_direction, Vector2i.RIGHT,
		"source %s must request the same rightward direction" % input_source)
	for frame in range(60):
		await _advance(field)
	assert_lte(actor.position.x, wall.position.x - 15.5,
		"所有输入都必须停在同一面地形墙前；actor %s wall %s" % [actor.position, wall.position])
	assert_gte(actor.position.x, wall.position.x - 16.5,
		"角色应沿同一碰撞边界前进，而非提前停住；actor %s wall %s" % [actor.position, wall.position])
	var contact_position := actor.position
	match input_source:
		InputSource.STICK:
			_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
			_push_stick(entry, JOY_AXIS_LEFT_Y, 0.0)
		InputSource.DPAD:
			_push_dpad(entry, JOY_BUTTON_DPAD_RIGHT, false)
		InputSource.KEYBOARD:
			var key := InputEventKey.new()
			key.physical_keycode = KEY_RIGHT
			entry._input(key)
		InputSource.TOUCH:
			field._touch_view.key_released.emit(TouchCode.Pad.RIGHT)
	for frame in range(2):
		await _advance(field)
	assert_false(actor.has_active_motion(), "松开输入后公共移动应停止")
	assert_lt(actor.position.distance_to(contact_position), 1.0)
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	return contact_position


func test_stick_dpad_and_keyboard_share_coast_wall_reach() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var stick_position := await _measure_right_wall(InputSource.STICK, false)
	var dpad_position := await _measure_right_wall(InputSource.DPAD, true)
	var keyboard_position := await _measure_right_wall(InputSource.KEYBOARD, true)
	var touch_position := await _measure_right_wall(InputSource.TOUCH, true)
	assert_lt(absf(stick_position.x - dpad_position.x), 0.75,
		"stick/d-pad x mismatch: %s vs %s" % [stick_position, dpad_position])
	assert_lt(absf(stick_position.x - keyboard_position.x), 0.75,
		"stick/keyboard x mismatch: %s vs %s" % [stick_position, keyboard_position])
	assert_lt(absf(stick_position.y - dpad_position.y), 0.75,
		"stick/d-pad y mismatch: %s vs %s" % [stick_position, dpad_position])
	assert_lt(absf(stick_position.y - keyboard_position.y), 0.75,
		"stick/keyboard y mismatch: %s vs %s" % [stick_position, keyboard_position])
	assert_lt(stick_position.distance_to(touch_position), 0.75,
		"stick/touch mismatch: %s vs %s" % [stick_position, touch_position])
	Engine.max_fps = previous_fps


func test_diagonal_stick_uses_shared_wall_collision() -> void:
	var field: FieldRuntime = _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry: FieldInputEntry = _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var start: Vector2 = actor.position
	var wall := _add_wall(field, start + Vector2(32.0, 0.0),
		Vector2(16.0, 1000.0))
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.8)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.4)
	assert_true(actor._manual_velocity.is_equal_approx(Vector2(0.8, 0.4).normalized() * 120.0),
		"斜向输入应直接进入公共移动")
	for frame: int in range(4):
		field.advance(get_physics_process_delta_time())
		await get_tree().physics_frame
	var displacement: Vector2 = actor.position - start
	assert_lt(displacement.distance_to(Vector2(0.8, 0.4).normalized() * displacement.length()), 1.5,
		"无碰撞时实际位移角度应与摇杆一致")
	assert_almost_eq(displacement.length(), 8.0, 3.0, "无碰撞时实际速度应为走路速度")
	for frame: int in range(26):
		field.advance(get_physics_process_delta_time())
		await get_tree().physics_frame
	assert_lte(actor.position.x, wall.position.x - 15.5, "斜向移动不能穿过地形墙")
	assert_gt(actor.position.y, start.y + 2.0, "斜向移动应保留纵向分量")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.0)
	assert_false(actor.has_active_motion())
	entry._field = null
	wall.queue_free()
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame


func test_diagonal_corner_uses_layout_then_resumes_complete_direction() -> void:
	var map: BattleMap = BattleMap.new()
	var rows: Array = []
	for y: int in range(8):
		var row: Array = []
		row.resize(8)
		row.fill(0)
		rows.append(row)
	rows[2][2] = 1
	assert_true(map.setup_terrain({"width_tiles": 8, "height_tiles": 8, "cell_flags": rows}))
	add_child_autofree(map)
	var scene: PackedScene = load("res://game/field/actors/actor/actor.tscn")
	var actor: FieldActor = scene.instantiate()
	add_child_autofree(actor)
	actor.configure(0)
	actor.set_collision_map(map)
	actor.motion_position = Vector2(24, 24)
	actor._manual_velocity = Vector2(1, 1).normalized() * 120.0
	assert_eq(actor._manual_side_step(Vector2i(1, 1)), Vector2i.RIGHT,
		"完全对称且等距时优先横轴")
	actor._manual_velocity = Vector2(0.5, 1.0).normalized() * 120.0
	assert_eq(actor._manual_side_step(Vector2i(1, 1)), Vector2i.RIGHT,
		"局部通路对称时不因摇杆倾角改变横轴优先")
	actor._manual_velocity = Vector2(1, 1).normalized() * 120.0
	map._cell_flags[1][4] = 1
	assert_eq(actor._manual_side_step(Vector2i(1, 1)), Vector2i.RIGHT,
		"局部侧移与首次恢复通路等价时不预判后续障碍")
	var state: Dictionary = {"action": 0, "direction": 32}
	assert_true(actor.start_continuous_motion(1, state, actor.position, Vector2(1, 1),
		120.0, FieldActorState.Action.WALK))
	actor._motion_tween.pause()
	for step: int in range(34):
		actor._travel_progress += 1.0
		actor._advance_integer_motion()
	assert_eq(actor._motion_velocity.normalized(), Vector2.DOWN,
		"实际遇到出口后的新障碍时应重新选择可通行方向")
	assert_true(actor.cancel_motion(1))
	actor.motion_position = Vector2(24, 24)
	map._cell_flags[1][4] = 0
	map._cell_flags[1][3] = 1
	assert_eq(actor._manual_side_step(Vector2i(1, 1)), Vector2i.DOWN,
		"横向通路受阻时按实际地形选择纵向")
	assert_true(actor.start_continuous_motion(1, state, actor.position, Vector2(1, 1),
		120.0, FieldActorState.Action.WALK))
	actor._motion_tween.pause()
	for step: int in range(31):
		actor._travel_progress += 1.0
		actor._advance_integer_motion()
	assert_eq(actor.position, Vector2(24, 55), "绕障按完整方向和距离移动")
	for step: int in range(6):
		actor._travel_progress += 1.0
		actor._advance_integer_motion()
	assert_false(actor._manual_detouring, "通路恢复后结束侧移")
	assert_true(actor._motion_velocity.normalized().is_equal_approx(Vector2(1, 1).normalized()),
		"绕障后恢复完整斜向，而非单轴分量")
	assert_gt(actor.position.x, 24.0)
	assert_gt(actor.position.y, 55.0)


func test_diagonal_stick_keeps_complete_direction_when_path_is_clear() -> void:
	var previous_fps: int = Engine.max_fps
	Engine.max_fps = 60
	var field: FieldRuntime = _make_field(42, Vector2i(8, 24))
	var entry: FieldInputEntry = _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var start: Vector2 = actor.position
	var map: BattleMap = field._actors._collision_map
	for y: int in range(16, 29):
		for x: int in range(4, 17):
			map._cell_flags[y][x] = 0
	_add_wall(field, start + Vector2(32, 16), Vector2(16, 16))
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.8)
	_push_stick(entry, JOY_AXIS_LEFT_Y, -0.4)
	var detoured: bool = false
	var previous: Vector2 = actor.position
	for frame: int in range(180):
		field.advance(get_physics_process_delta_time())
		await get_tree().physics_frame
		detoured = detoured or actor._manual_detouring
		assert_true(field._actors._collision_map.actor_footprint_clear(Vector2i(actor.position)))
		assert_lte(actor.position.distance_to(previous), 120.0 / Engine.physics_ticks_per_second + 2.0,
			"绕障每步不能超过移动预算及整数像素取整误差")
		previous = actor.position
		if actor.position.x >= start.x + 40.0:
			break
	assert_false(detoured, "完整斜向可通行时不应因单轴受阻而绕障")
	assert_gte(actor.position.x, start.x + 40.0, "完整斜向应继续前进")
	assert_lt(actor.position.y, start.y - 8.0, "完整斜向应保留纵向移动")
	_push_stick(entry, JOY_AXIS_LEFT_X, -1.0)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.0)
	assert_false(actor._manual_detouring, "反向输入必须丢弃旧侧移方向")
	assert_true(actor._manual_velocity.is_equal_approx(Vector2.LEFT * 160.0),
		"反向满幅摇杆仍使用原有跑步速度")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_stick_with_axis_noise_detours_and_keeps_animating() -> void:
	var previous_fps: int = Engine.max_fps
	Engine.max_fps = 60
	var field: FieldRuntime = _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry: FieldInputEntry = _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var start: Vector2 = actor.position
	_add_wall(field, start + Vector2(32.0, 0.0), Vector2(16.0, 16.0))
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.6)
	var motion_id: int = field._manual_motion_id
	var frames: Array[int] = []
	for frame: int in range(120):
		var noise: float = 0.001
		if frame % 2 == 0:
			noise = -0.001
		_push_stick(entry, JOY_AXIS_LEFT_Y, noise)
		await _advance_physics_step(field)
		var displayed: int = field._actors.snapshot()[0].body.frame
		if not frames.has(displayed):
			frames.append(displayed)
	assert_gte(actor.position.x, start.x + 48.0, "摇杆轴轻微抖动时应绕过有限障碍并恢复前进")
	assert_eq(field._manual_motion_id, motion_id, "持续输入不应重启移动")
	assert_gt(frames.size(), 1, "持续撞墙时走路动画应继续")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.0)
	assert_false(actor.has_active_motion(), "松开摇杆后应停止")
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_blocked_input_stays_blocked_between_pixel_steps() -> void:
	var field: FieldRuntime = _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry: FieldInputEntry = _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	_add_wall(field, actor.position + Vector2(32.0, 0.0), Vector2(16.0, 1000.0))
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.6)
	for frame: int in range(90):
		await _advance_physics_step(field)
		if actor.manual_pushing_terrain():
			break
	assert_true(actor.manual_pushing_terrain(), "撞墙后应保持受阻状态")
	actor._motion_tween.pause()
	actor._virtual_position = actor.position
	actor._previous_distance = float(actor._travel_cycles) * actor._travel_extent \
		+ actor._travel_progress
	actor._travel_progress += 0.1
	actor._advance_integer_motion()
	assert_true(actor.manual_pushing_terrain(), "未跨越下一像素时不能清除受阻状态")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.6)
	actor._motion_tween.pause()
	assert_false(actor.manual_pushing_terrain(), "刚开始走动时不依赖受阻状态")
	var frames: Array[int] = []
	for frame: int in range(90):
		field.advance(1.0 / 60.0)
		var displayed: int = field._actors.snapshot()[0].body.frame
		if not frames.has(displayed):
			frames.append(displayed)
	assert_gt(frames.size(), 1, "走路状态即使没有位移或受阻标记也应驱动动画")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
	assert_false(actor.has_active_motion(), "松开摇杆后应停止")
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame


func test_shallow_stick_stops_at_wall_without_axis_sliding() -> void:
	var field: FieldRuntime = _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry: FieldInputEntry = _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var start: Vector2 = actor.position
	_add_wall(field, start + Vector2(32.0, 0.0), Vector2(16.0, 1000.0))
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.8)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.02)
	var frames: Array[int] = []
	var blocked_position: Vector2 = Vector2.ZERO
	for frame: int in range(90):
		var stick_y: float = 0.02
		if frame % 2 == 0:
			stick_y = 0.03
		_push_stick(entry, JOY_AXIS_LEFT_Y, stick_y)
		field.advance(get_physics_process_delta_time())
		await get_tree().physics_frame
		if frame == 45:
			blocked_position = actor.position
		var displayed: int = field._actors.snapshot()[0].body.frame
		if not frames.has(displayed):
			frames.append(displayed)
	assert_lte(actor.position.x, start.x + 16.0, "不能穿过墙")
	assert_eq(actor.position, blocked_position, "无可通行侧路时不得沿输入分量滑行")
	assert_true(actor.manual_pushing_terrain(), "方向受阻时应保持走路状态")
	assert_gt(frames.size(), 1, "持续输入时步态应继续推进")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.0)
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame


func test_stick_adjustments_keep_pose_until_state_changes() -> void:
	var field: FieldRuntime = _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry: FieldInputEntry = _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var changes: Array[int] = [0]
	actor.motion_pose_changed.connect(func(_effect_id: int) -> void: changes[0] += 1)
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.8)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.1)
	var initial_changes: int = changes[0]
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.2)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.3)
	assert_eq(changes[0], initial_changes, "同朝向同动作的摇杆变化不应重新提交姿态")
	var start: Vector2 = actor.position
	actor._motion_tween.pause()
	for step: int in range(30):
		actor._travel_progress += 0.1
		var axis: float = 0.2
		if step % 2 == 0:
			axis = 0.3
		_push_stick(entry, JOY_AXIS_LEFT_Y, axis)
	assert_gt(actor.position.x, start.x, "持续细微更新不应丢失亚像素位移")
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.9)
	assert_gt(changes[0], initial_changes, "朝向或走跑状态变化应提交姿态")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.0)
	assert_eq(int(field._actor(0).action), FieldActorState.Action.IDLE, "松开摇杆应恢复待机")
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame


func test_turning_during_detour_drops_old_side_velocity_for_keys_and_stick() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var keyboard: Dictionary = await _measure_keyboard_turn_during_detour()
	var stick: Dictionary = await _measure_stick_turn_during_detour()
	assert_true(keyboard.detoured and stick.detoured,
		"方向键和摇杆都必须先进入绕障侧移")
	assert_true(keyboard.cleared and stick.cleared and stick.speed_change_preserved and
			is_equal_approx(stick.walk_speed, 120.0) and
			is_equal_approx(stick.run_speed, 160.0),
		"转向应立即清除旧速度和力，同向变速仍应保留绕障")
	var old_side_step: float = maxf(keyboard.next_step.dot(keyboard.old_side),
		stick.next_step.dot(stick.old_side))
	assert_lte(old_side_step, 0.0,
		"转向后的下一物理步不得沿旧侧移方向: %s" % str([keyboard, stick]))
	Engine.max_fps = previous_fps


func test_low_tick_warp_stops_movement_at_first_contact() -> void:
	var previous_ticks := Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = 10
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var map: BattleMap = field._actors._collision_map
	for x: int in range(COAST_START_TILE.x, COAST_START_TILE.x + 4):
		map._cell_flags[COAST_START_TILE.y][x] = 0
	var start := actor.position
	field.story.map.info.warps = [{
		"tile_x": COAST_START_TILE.x + 2, "tile_y": COAST_START_TILE.y,
		"destination_map_id": 6, "destination_tile_x": 11, "destination_tile_y": 19}]
	field.story.progress.warpEnabled["6"] = true
	var steps: Array[Vector2] = []
	actor.motion_position_changed.connect(func(_id: int, point: Vector2) -> void: steps.append(point))
	_push_stick(entry, JOY_AXIS_LEFT_X, 1.0)
	for frame: int in range(40):
		await _advance_physics_step(field)
		if int(field.story.map.id) == 6:
			break
	assert_eq(int(field.story.map.id), 6, "接触传送格时应切换地图")
	assert_true(steps.has(start + Vector2(17, 0)), "必须到达第一次相交的位置")
	for point: Vector2 in steps:
		assert_lte(point.x, start.x + 17.0, "传送待处理时不能继续越过触发位置")
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	Engine.physics_ticks_per_second = previous_ticks


func _measure_keyboard_turn_during_detour() -> Dictionary:
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var map: BattleMap = field._actors._collision_map
	var tile := Vector2i(actor.position / BattleMap.TILE_SIZE)
	map._cell_flags[tile.y][tile.x - 1] = 1
	await get_tree().physics_frame
	var left_key := InputEventKey.new()
	left_key.physical_keycode = KEY_LEFT
	left_key.pressed = true
	entry._input(left_key)
	var detoured := false
	for frame: int in range(90):
		await _advance(field)
		if actor._manual_detouring:
			detoured = true
			break
	await _advance_physics_step(field)
	var old_side: Vector2 = actor._motion_velocity.normalized()
	var right_key := InputEventKey.new()
	right_key.physical_keycode = KEY_RIGHT
	right_key.pressed = true
	entry._input(right_key)
	var cleared: bool = (actor._motion_velocity.is_zero_approx() or \
		actor._motion_velocity.is_equal_approx(actor._manual_velocity)) and \
		actor.constant_force.is_zero_approx()
	var before := actor.position
	await _advance_physics_step(field)
	var next_step: Vector2 = actor.position - before
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	return {"detoured": detoured, "cleared": cleared, "old_side": old_side,
		"next_step": next_step}


func _measure_stick_turn_during_detour() -> Dictionary:
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var map: BattleMap = field._actors._collision_map
	var tile := Vector2i(actor.position / BattleMap.TILE_SIZE)
	map._cell_flags[tile.y][tile.x - 1] = 1
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, -0.6)
	var walk_speed: float = actor._manual_velocity.length()
	var detoured := false
	for frame: int in range(90):
		await _advance(field)
		if actor._manual_detouring:
			detoured = true
			break
	await _advance_physics_step(field)
	var old_side: Vector2 = actor._motion_velocity.normalized()
	_push_stick(entry, JOY_AXIS_LEFT_X, -1.0)
	var run_speed: float = actor._manual_velocity.length()
	var speed_change_preserved: bool = actor._manual_detouring and \
		actor._motion_velocity.dot(old_side) > 0.0
	_push_stick(entry, JOY_AXIS_LEFT_X, 1.0)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 1.0)
	var cleared: bool = (actor._motion_velocity.is_zero_approx() or \
		actor._motion_velocity.is_equal_approx(actor._manual_velocity)) and \
		actor.constant_force.is_zero_approx()
	var before := actor.position
	await _advance_physics_step(field)
	var next_step: Vector2 = actor.position - before
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	return {
		"detoured": detoured,
		"cleared": cleared,
		"speed_change_preserved": speed_change_preserved,
		"walk_speed": walk_speed,
		"run_speed": run_speed,
		"old_side": old_side,
		"next_step": next_step}


func test_stick_input_event_uses_shared_detour_and_resumes_direction() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	assert_false(field._motions_paused(), "野外回归测试必须从可推进的状态开始")
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var start_x := actor.position.x
	_add_wall(field, actor.position + Vector2(-32.0, 0.0),
		Vector2(16.0, 16.0))
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, -0.6)
	assert_eq(field._walk_stick.direction, Vector2.LEFT, "摇杆轴事件应进入野外方向状态")
	assert_true(actor.has_active_motion(), "摇杆方向应启动公共连续移动")
	var saw_detour := false
	for frame in range(90):
		await _advance(field)
		if actor._manual_detouring:
			saw_detour = true
			break
	assert_true(saw_detour, "摇杆输入事件应触发公共侧向探测")
	var finished_detour := false
	for frame in range(90):
		await _advance(field)
		if not actor._manual_detouring and actor.position.x < start_x - 8.0:
			finished_detour = true
			break
	assert_true(finished_detour)
	assert_lt(actor.position.x, start_x - 8.0, "绕过障碍后应沿原摇杆方向继续移动")
	assert_lt(actor._manual_velocity.x, 0.0)
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_dpad_cannot_cross_wall_when_both_side_routes_are_blocked() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var wall := _add_wall(field, actor.position + Vector2(16.0, 0.0),
		Vector2(16.0, 1000.0))
	var wall_right := wall.global_position.x + 8.0
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, -0.6)
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.1)
	_push_dpad(entry, JOY_BUTTON_DPAD_RIGHT, true)
	assert_eq(field._walk_stick.direction, Vector2.ZERO,
		"十字键按下后应清除上一次的连续摇杆方向")
	assert_eq(field._walk_direction, Vector2i.RIGHT)
	for frame in range(60):
		await _advance(field)
	assert_lte(actor.global_position.x, wall.global_position.x - 15.5,
		"两侧都无通路时不得穿过地形墙")
	assert_true(actor.manual_pushing_terrain())
	wall.queue_free()
	await get_tree().process_frame
	for frame in range(30):
		await _advance(field)
	assert_gt(actor.global_position.x, wall_right, "障碍移除后应恢复仍按住的手柄方向")
	_push_dpad(entry, JOY_BUTTON_DPAD_RIGHT, false)
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_stick_dead_end_can_reverse_with_dpad_and_release() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	_add_wall(field, actor.position + Vector2(-32.0, 0.0),
		Vector2(16.0, 1000.0))
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, -0.6)
	for frame in range(60):
		await _advance(field)
	assert_true(actor.manual_pushing_terrain(),
		"持续摇杆输入应停在死胡同墙前；位置 %s，请求速度 %s，物理速度 %s，接触 %d" % [
			actor.position, actor._manual_velocity, actor.linear_velocity,
			actor.get_colliding_bodies().size()])
	var blocked_frames: Array[int] = []
	for frame: int in range(30):
		var strength: float = -0.6
		if frame % 2 == 0:
			strength = -0.7
		_push_stick(entry, JOY_AXIS_LEFT_X, strength)
		await _advance(field)
		var displayed: int = field._actors.snapshot()[0].body.frame
		if not blocked_frames.has(displayed):
			blocked_frames.append(displayed)
	assert_gt(blocked_frames.size(), 1, "受阻持续输入时步态不能反复重置或停滞")
	var blocked_position := actor.position
	_push_dpad(entry, JOY_BUTTON_DPAD_RIGHT, true)
	assert_eq(field._walk_stick.direction, Vector2.ZERO)
	assert_eq(field._walk_direction, Vector2i.RIGHT)
	var detour_starts := 0
	var was_detouring := false
	for frame in range(60):
		await _advance(field)
		if actor._manual_detouring and not was_detouring:
			detour_starts += 1
		was_detouring = actor._manual_detouring
	assert_gt(actor.position.x, blocked_position.x + 8.0,
		"方向键反向后应能离开死胡同；状态：%s" % str([
			field._walk_direction, field._walk_stack, field._manual_motion_id,
			field._hero_motion_id, actor._manual_velocity, actor.linear_velocity,
			actor._manual_detouring, actor._manual_stalled, actor.manual_pushing_terrain()]))
	assert_lte(detour_starts, 1, "反向脱困后不得反复侧移回环")
	_push_dpad(entry, JOY_BUTTON_DPAD_RIGHT, false)
	for frame in range(2):
		await _advance(field)
	assert_false(actor.has_active_motion(), "松开方向键后应停止")
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_keyboard_still_uses_shared_detour_and_stops_on_release() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var hero := field.story._actor(0)
	var start_x := actor.position.x
	_add_wall(field, actor.position + Vector2(-32.0, 0.0),
		Vector2(16.0, 16.0))
	await get_tree().physics_frame
	var key := InputEventKey.new()
	key.physical_keycode = KEY_LEFT
	key.pressed = true
	entry._input(key)
	var saw_detour := false
	for frame in range(60):
		await _advance(field)
		if actor._manual_detouring:
			saw_detour = true
			break
	assert_true(saw_detour, "键盘输入仍应使用公共侧向探测")
	for frame in range(90):
		await _advance(field)
		if not actor._manual_detouring and actor.position.x < start_x - 8.0:
			break
	assert_lt(actor.position.x, start_x - 8.0, "键盘绕障后应恢复请求方向")
	key.pressed = false
	get_tree().root.push_input(key, true)
	assert_eq(int(hero.action), FieldActorState.Action.IDLE)
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func _measure_coast_escape(input_source: int) -> Vector2:
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var start := actor.position
	await get_tree().physics_frame
	_push_stick(entry, JOY_AXIS_LEFT_X, -0.6)
	var saw_detour := false
	for frame in range(90):
		await _advance(field)
		if actor._manual_detouring:
			saw_detour = true
			break
	assert_true(saw_detour, "海岸原有地形应触发公共绕障，无需添加测试墙")
	match input_source:
		InputSource.DPAD:
			_push_dpad(entry, JOY_BUTTON_DPAD_RIGHT, true)
		InputSource.KEYBOARD:
			var key := InputEventKey.new()
			key.physical_keycode = KEY_RIGHT
			key.pressed = true
			entry._input(key)
		InputSource.TOUCH:
			field._touch_view.key_pressed.emit(TouchCode.Pad.RIGHT)
	assert_eq(field._walk_stick.direction, Vector2.ZERO, "新设备方向应接管摇杆")
	var detour_starts := 0
	var was_detouring := actor._manual_detouring
	for frame in range(15):
		await _advance(field)
		if actor._manual_detouring and not was_detouring:
			detour_starts += 1
		was_detouring = actor._manual_detouring
	assert_gt(actor.position.x, start.x, "反向输入应离开原有海岸障碍")
	assert_eq(detour_starts, 0, "反向脱困不得重新侧移回环")
	match input_source:
		InputSource.DPAD:
			_push_dpad(entry, JOY_BUTTON_DPAD_RIGHT, false)
		InputSource.KEYBOARD:
			var key := InputEventKey.new()
			key.physical_keycode = KEY_RIGHT
			entry._input(key)
		InputSource.TOUCH:
			field._touch_view.key_released.emit(TouchCode.Pad.RIGHT)
	var stopped := actor.position
	for frame in range(3):
		await _advance(field)
	assert_false(actor.has_active_motion())
	assert_lt(actor.position.distance_to(stopped), 1.0, "松开后不恢复残留摇杆输入")
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	return stopped


func test_coast_terrain_escape_and_release_share_all_digital_inputs() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var dpad := await _measure_coast_escape(InputSource.DPAD)
	var keyboard := await _measure_coast_escape(InputSource.KEYBOARD)
	var touch := await _measure_coast_escape(InputSource.TOUCH)
	assert_lt(dpad.distance_to(keyboard), 3.0, "同一海岸地形上的脱困路径应一致")
	assert_lt(dpad.distance_to(touch), 3.0, "触控不得使用不同的脱困或碰撞规则")
	Engine.max_fps = previous_fps


func test_stick_retains_deadzone_run_threshold_and_held_touch_direction() -> void:
	var field := _make_field(COAST_MAP_ID, COAST_START_TILE)
	var entry := _make_input_entry(field)
	var actor: FieldActor = field._actors._actors[0]["group"]
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.4)
	assert_eq(field._walk_direction, Vector2i.ZERO, "径向死区边界不移动")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.6)
	_push_stick(entry, JOY_AXIS_LEFT_Y, -0.2)
	assert_eq(field._walk_direction, Vector2i.RIGHT, "斜推以主轴选择朝向")
	assert_true(actor._manual_velocity.is_equal_approx(Vector2(0.6, -0.2).normalized() * 120.0),
		"轻推应保持角度并使用走路速度")
	_push_stick(entry, JOY_AXIS_LEFT_Y, 0.0)
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.95)
	assert_eq(actor._manual_velocity, Vector2.RIGHT * 160.0, "同方向达到阈值切换奔跑")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.6)
	assert_eq(actor._manual_velocity, Vector2.RIGHT * 120.0, "收回幅度恢复走路")
	field._touch_view.key_pressed.emit(TouchCode.Pad.LEFT)
	assert_eq(field._walk_direction, Vector2i.LEFT)
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.6)
	assert_eq(field._walk_direction, Vector2i.RIGHT, "新摇杆事件接管仍按住的触控")
	_push_stick(entry, JOY_AXIS_LEFT_X, 0.0)
	assert_eq(field._walk_direction, Vector2i.LEFT, "摇杆回中恢复仍按住的触控")
	field._touch_view.key_released.emit(TouchCode.Pad.LEFT)
	assert_false(actor.has_active_motion(), "全部释放后停止公共移动")
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
