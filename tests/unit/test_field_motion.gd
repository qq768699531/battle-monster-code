extends "res://tests/unit/gut_case.gd"

const ACTOR_SCENE = preload("res://game/field/actors/actor/actor.tscn")
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")


class MotionFixtureMap extends BattleMap:
	var offset := Vector2i(512, 512)

	func _ready() -> void:
		pass

	func actor_footprint_clear(center: Vector2i) -> bool:
		return super.actor_footprint_clear(center + offset)


func test_integer_motion_through_city_exit() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var scene := load(AssetCatalog.map_scene_path(6)) as PackedScene
	var map := scene.instantiate() as BattleMap
	assert_true(map.setup(resources.load_map(6)))
	add_child_autofree(map)
	var boundary := Vector2i(152, 504)
	assert_false(map.actor_footprint_clear(boundary + Vector2i.DOWN))
	for side: int in [-1, 1]:
		var local_exit := false
		for distance: int in range(1, 32):
			var point := boundary + Vector2i(side * distance, 0)
			if not map.actor_footprint_clear(point):
				break
			if map.actor_footprint_clear(point + Vector2i.DOWN):
				local_exit = true
				break
		assert_false(local_exit, "南侧边界没有可抵达的局部绕行出口")
	for speed: float in [120.0, 160.0]:
		for offset: float in [-0.001, 0.0, 0.001]:
			var attempts := 1
			if offset == 0.0:
				attempts = 2
			for attempt: int in range(attempts):
				await _assert_city_exit(map, speed, offset)


func _assert_city_exit(map: BattleMap, speed: float, offset: float) -> void:
	var actor := _actor(Vector2(184.0 + offset, 312.0))
	actor.set_collision_map(map)
	var invalid_footprint := [false]
	actor.motion_position_changed.connect(
		func(_id: int, point: Vector2) -> void:
			if not map.actor_footprint_clear(Vector2i(point)):
				invalid_footprint[0] = true)
	await get_tree().physics_frame
	var action := FieldActorState.Action.RUN
	if speed == 120.0:
		action = FieldActorState.Action.WALK
	assert_true(actor.start_continuous_motion(1, {}, actor.position, Vector2.DOWN, speed, action))
	for frame: int in range(240):
		await get_tree().physics_frame
		if actor.position == Vector2(152, 504):
			break
	assert_false(invalid_footprint[0], "完整碰撞矩形不能进入墙体")
	assert_eq(actor.position, Vector2(152, 504), "应通过出口并停在南侧封闭边界")
	for frame: int in range(10):
		await get_tree().physics_frame
	assert_eq(actor.position, Vector2(152, 504), "持续向南不能穿越边界或自动回退")
	assert_false(invalid_footprint[0], "持续受阻时不能穿墙")
	actor.cancel_motion(1)
	actor.queue_free()
	await get_tree().process_frame


func test_integer_motion_blocks_corners_and_slides() -> void:
	var map := BattleMap.new()
	var rows: Array = []
	for y: int in range(8):
		var row: Array = []
		row.resize(8)
		row.fill(0)
		rows.append(row)
	rows[2][3] = 1
	assert_true(map.setup_terrain({"width_tiles": 8, "height_tiles": 8, "cell_flags": rows}))
	add_child_autofree(map)
	var actor := _actor(Vector2(40, 40))
	actor.set_collision_map(map)
	await get_tree().physics_frame
	assert_true(actor.start_continuous_motion(1, {}, actor.position, Vector2.ONE,
		120.0, FieldActorState.Action.WALK))
	for frame: int in range(15):
		await get_tree().physics_frame
		if actor.position != Vector2(40, 40):
			break
	assert_eq(actor.position.x, 40.0, "受阻分量不能穿墙")
	assert_gt(actor.position.y, 40.0, "斜向受墙阻挡时沿未受阻分量滑动")
	assert_true(map.actor_footprint_clear(Vector2i(actor.position)))
	assert_true(actor.cancel_motion(1))

	rows[2][3] = 0
	rows[3][3] = 1
	actor.motion_position = Vector2(40, 40)
	assert_true(actor.start_continuous_motion(2, {}, actor.position, Vector2.ONE,
		120.0, FieldActorState.Action.WALK))
	for frame: int in range(15):
		await get_tree().physics_frame
		if actor.position != Vector2(40, 40):
			break
	assert_false(actor.position.x > 40.0 and actor.position.y > 40.0, "对角落点受阻时不能穿墙")
	assert_true(map.actor_footprint_clear(Vector2i(actor.position)))
	assert_true(actor.cancel_motion(2))


func test_integer_motion_low_tick_paths_pause_and_npc_target() -> void:
	var previous_ticks := Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = 10
	var rows: Array = []
	for y: int in range(16):
		var row: Array = []
		row.resize(16)
		row.fill(0)
		row[4] = 1
		rows.append(row)
	var map := BattleMap.new()
	assert_true(map.setup_terrain({"width_tiles": 16, "height_tiles": 16, "cell_flags": rows}))
	add_child_autofree(map)
	var actor := _actor(Vector2(40, 40), 2)
	actor.set_collision_map(map)
	var checked: Array[Vector2] = []
	var blocked := [false]
	var arrived := [false]
	actor.motion_position_changed.connect(func(_id: int, point: Vector2) -> void: checked.append(point))
	actor.motion_blocked.connect(func(_id: int) -> void: blocked[0] = true)
	actor.motion_arrived.connect(func(_id: int) -> void: arrived[0] = true)
	assert_true(actor.start_motion(1, {}, actor.position, Vector2(152, 40), 160.0,
		FieldActorState.Action.WANDER))
	for frame: int in range(20):
		await get_tree().physics_frame
		if blocked[0]:
			break
	assert_true(blocked[0], "跨越多个像素时，完整墙体仍应阻挡自主移动")
	for point: Vector2 in checked:
		assert_true(map.actor_footprint_clear(Vector2i(point)))
	assert_lte(actor.position.x, 56.0)
	for row: Array in rows:
		row[4] = 0
	actor.motion_position = Vector2(40, 40)
	assert_true(actor.start_motion(2, {}, actor.position, Vector2(152, 120), 160.0,
		FieldActorState.Action.WANDER))
	for frame: int in range(3):
		await get_tree().physics_frame
	actor.set_motion_paused(true)
	var paused := actor.position
	for frame: int in range(3):
		await get_tree().physics_frame
	assert_eq(actor.position, paused)
	actor.set_motion_paused(false)
	for frame: int in range(30):
		await get_tree().physics_frame
		if arrived[0]:
			break
	assert_true(arrived[0], "恢复后自主移动应到达整数目标")
	assert_eq(actor.position, Vector2(152, 120))
	Engine.physics_ticks_per_second = previous_ticks


func _actor(start: Vector2, actor_id: int = 0) -> FieldActor:
	var actor := ACTOR_SCENE.instantiate() as FieldActor
	actor.position = start
	add_child_autofree(actor)
	actor.configure(actor_id)
	actor.set_collision_map(_fixture_map())
	return actor


func _fixture_map() -> BattleMap:
	var map := MotionFixtureMap.new()
	for node: Node in get_children():
		if node is TileMapLayer:
			break
		if not node is StaticBody2D:
			continue
		for child: Node in node.get_children():
			if not (child is CollisionShape2D and child.shape is RectangleShape2D):
				continue
			var origin: Vector2 = node.position + child.position - child.shape.size / 2.0
			map.offset += Vector2i(posmod(-floori(origin.x), 16), posmod(-floori(origin.y), 16))
			break
		break
	var rows: Array = []
	for y: int in range(128):
		var row: Array = []
		row.resize(128)
		row.fill(0)
		rows.append(row)
	assert_true(map.setup_terrain({"width_tiles": 128, "height_tiles": 128, "cell_flags": rows}))
	add_child_autofree(map)
	for node: Node in get_children():
		if node is TileMapLayer:
			for cell: Vector2i in (node as TileMapLayer).get_used_cells():
				var shifted := cell + map.offset / 16
				rows[shifted.y][shifted.x] = 1
		elif node is StaticBody2D:
			_mark_fixture_body(node, map, rows)
	return map


func _mark_fixture_body(body: StaticBody2D, map: MotionFixtureMap, rows: Array) -> void:
	for child: Node in body.get_children():
		if not (child is CollisionShape2D and child.shape is RectangleShape2D):
			continue
		var size: Vector2 = child.shape.size
		var rect := Rect2(body.position + child.position - size / 2.0 + Vector2(map.offset), size)
		var first := Vector2i(floori(rect.position.x / 16.0), floori(rect.position.y / 16.0))
		var last := Vector2i(ceili(rect.end.x / 16.0), ceili(rect.end.y / 16.0))
		var cells: Array[Vector2i] = []
		for y: int in range(maxi(first.y, 0), mini(last.y, 128)):
			for x: int in range(maxi(first.x, 0), mini(last.x, 128)):
				rows[y][x] = 1
				cells.append(Vector2i(x, y))
		body.tree_exiting.connect(func() -> void:
			if is_instance_valid(map):
				for cell: Vector2i in cells:
					rows[cell.y][cell.x] = 0)


func _narrow_wall(position: Vector2, size: Vector2) -> StaticBody2D:
	var wall: StaticBody2D = StaticBody2D.new()
	wall.position = position
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = size
	var collision: CollisionShape2D = CollisionShape2D.new()
	collision.shape = shape
	wall.add_child(collision)
	add_child_autofree(wall)
	return wall


func test_manual_offset_narrow_entrance_does_not_oscillate() -> void:
	for forward: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		for offset: int in [-7, 7]:
			for speed: float in [120.0, 160.0, 480.0]:
				await _offset_narrow_entrance(forward, offset, speed)


func test_manual_narrow_exit_spends_budget_once() -> void:
	await _narrow_exit_budget(Vector2i.UP)
	await _narrow_exit_budget(Vector2i.DOWN)


func _narrow_exit_budget(forward: Vector2i) -> void:
	var map := _entrance_map(forward)
	var y: float = 72.0 - 16.0 * forward.y
	var actor := _actor(Vector2(87, y))
	actor.set_collision_map(map)
	await get_tree().physics_frame
	assert_true(actor.start_continuous_motion(1, {}, actor.position, Vector2(forward),
		120.0, FieldActorState.Action.WALK))
	actor._motion_tween.pause()
	actor._travel_progress = 8.0
	actor._advance_integer_motion()
	assert_eq(actor.position, Vector2(88, y + 7.0 * forward.y),
		"八像素预算应先侧移一像素，再前进七像素")
	assert_true(actor.cancel_motion(1))
	actor.queue_free()
	map.queue_free()
	await get_tree().process_frame


func _entrance_map(forward: Vector2i) -> BattleMap:
	var map := BattleMap.new()
	var rows: Array = []
	for y: int in range(12):
		var row: Array = []
		row.resize(12)
		row.fill(0)
		rows.append(row)
	for index: int in range(12):
		if index == 5:
			continue
		if forward.y != 0:
			rows[4][index] = 1
		else:
			rows[index][4] = 1
	assert_true(map.setup_terrain({"width_tiles": 12, "height_tiles": 12, "cell_flags": rows}))
	add_child_autofree(map)
	return map


func _offset_narrow_entrance(forward: Vector2i, offset: int, speed: float) -> void:
	var map := _entrance_map(forward)
	var center: int = 72 - 32 * (forward.x + forward.y)
	var start := Vector2(88 + offset, center)
	if forward.x != 0:
		start = Vector2(center, 88 + offset)
	var actor := _actor(start)
	actor.set_collision_map(map)
	await get_tree().physics_frame
	assert_true(actor.start_continuous_motion(1, {}, actor.position, Vector2(forward),
		speed, FieldActorState.Action.WALK))
	var path: Array[Vector2] = []
	actor.motion_position_changed.connect(func(_id: int, point: Vector2) -> void: path.append(point))
	var previous_frame_position: Vector2 = start
	var largest_frame_move: float = 0.0
	var resumed_in_frame: bool = false
	for frame: int in range(90):
		await get_tree().physics_frame
		var movement: Vector2 = actor.position - previous_frame_position
		largest_frame_move = maxf(largest_frame_move, movement.length())
		resumed_in_frame = resumed_in_frame or \
			(movement.dot(Vector2(forward)) > 0.0 and absf(movement.cross(Vector2(forward))) > 0.0)
		previous_frame_position = actor.position
		if (actor.position - start).dot(Vector2(forward)) >= 32.0:
			break
	assert_gte((actor.position - start).dot(Vector2(forward)), 32.0,
		"偏离窄入口后应对齐并前进：%s %s %s 轨迹 %s" % [forward, offset, speed, path])
	var previous: Vector2 = start
	var clear_path: bool = true
	var reversed: bool = false
	for point: Vector2 in path:
		clear_path = clear_path and map.actor_footprint_clear(Vector2i(point))
		var sideways: Vector2 = point - previous
		if forward.y != 0:
			reversed = reversed or sideways.x * offset > 0.0
		else:
			reversed = reversed or sideways.y * offset > 0.0
		previous = point
	assert_true(clear_path, "移动不得穿越地形")
	assert_false(reversed, "纠偏不能反复反向")
	if speed == 480.0:
		assert_gt(largest_frame_move, 2.0, "逐像素判断不得把移动限制为每帧一像素")
		assert_true(resumed_in_frame, "对齐后应在同一预算内继续请求方向")
	assert_true(actor.cancel_motion(1))
	actor.queue_free()
	map.queue_free()
	await get_tree().process_frame


func test_manual_detour_through_footprint_width_corridor() -> void:
	var previous_fps: int = Engine.max_fps
	Engine.max_fps = 60
	await _narrow_corridor(1.0)
	await _narrow_corridor(-1.0)
	Engine.max_fps = previous_fps


func test_narrow_detour_preserves_long_and_multicell_wall_progress() -> void:
	var previous_fps: int = Engine.max_fps
	Engine.max_fps = 60
	await _long_narrow_corridor(1.0, false)
	await _long_narrow_corridor(-1.0, false)
	await _long_narrow_corridor(1.0, true)
	await _long_narrow_corridor(-1.0, true)
	Engine.max_fps = previous_fps


func _long_narrow_corridor(direction: float, multicell: bool) -> void:
	var walls: Array[StaticBody2D] = [
		_narrow_wall(Vector2(40 * direction, -32), Vector2(128, 16)),
		_narrow_wall(Vector2(40 * direction, 72), Vector2(128, 128))]
	if multicell:
		for cell: int in range(3):
			walls.append(_narrow_wall(Vector2((32 + cell * 16) * direction, 0), Vector2(16, 16)))
	else:
		walls.append(_narrow_wall(Vector2(56 * direction, 0), Vector2(64, 16)))
	var actor: FieldActor = _actor(Vector2.ZERO)
	await get_tree().physics_frame
	assert_true(actor.start_continuous_motion(1, {}, actor.position,
		Vector2.RIGHT * direction, 80.0, FieldActorState.Action.WALK))
	var previous_progress: float = actor.position.x * direction
	var largest_backstep: float = 0.0
	var saw_detour: bool = false
	for frame: int in range(180):
		await get_tree().physics_frame
		var progress: float = actor.position.x * direction
		if saw_detour and not actor._manual_detouring:
			largest_backstep = maxf(largest_backstep, previous_progress - progress)
		previous_progress = progress
		saw_detour = saw_detour or actor._manual_detouring
		if progress > 104.0:
			break
	assert_gt(actor.position.x * direction, 104.0, "长墙和连续多格障碍应保持前进")
	assert_true(saw_detour, "必须实际沿16像素窄通道绕障")
	assert_lte(largest_backstep, 0.5, "绕障不能向来路反复回退")
	assert_true(actor.cancel_motion(1))
	actor.queue_free()
	for wall: StaticBody2D in walls:
		wall.queue_free()
	await get_tree().process_frame


func _narrow_corridor(direction: float) -> void:
	var walls: Array[StaticBody2D] = [
		_narrow_wall(Vector2(32 * direction, 0), Vector2(16, 16)),
		_narrow_wall(Vector2(64 * direction, -16), Vector2(16, 16)),
		_narrow_wall(Vector2(40 * direction, -32), Vector2(128, 16)),
		_narrow_wall(Vector2(40 * direction, 72), Vector2(128, 128))]
	var actor: FieldActor = _actor(Vector2.ZERO)
	await get_tree().physics_frame
	assert_true(actor.start_continuous_motion(1, {}, actor.position,
		Vector2.RIGHT * direction, 80.0, FieldActorState.Action.WALK))
	for frame: int in range(180):
		await get_tree().physics_frame
		if actor.position.x * direction > 88.0:
			break
	assert_gt(actor.position.x * direction, 88.0, "合法通路应连续绕过地形而非进入窄死角")
	assert_true(actor.cancel_motion(1))
	actor.queue_free()
	for wall: StaticBody2D in walls:
		wall.queue_free()
	await get_tree().process_frame


func test_too_narrow_route_blocks_without_preventing_reverse() -> void:
	var previous_fps: int = Engine.max_fps
	Engine.max_fps = 60
	var walls: Array[StaticBody2D] = [
		_narrow_wall(Vector2(32, 0), Vector2(16, 16)),
		_narrow_wall(Vector2(40, -30), Vector2(128, 16)),
		_narrow_wall(Vector2(40, 72), Vector2(128, 128))]
	var actor: FieldActor = _actor(Vector2.ZERO)
	await get_tree().physics_frame
	assert_true(actor.start_continuous_motion(1, {}, actor.position,
		Vector2.RIGHT, 80.0, FieldActorState.Action.WALK))
	for frame: int in range(90):
		await get_tree().physics_frame
	assert_lte(actor.position.x, 16.5, "不足脚宽的通路不能穿墙")
	assert_true(actor.manual_pushing_terrain())
	assert_true(actor.update_continuous_motion(1, Vector2.LEFT, 80.0, FieldActorState.Action.WALK))
	for frame: int in range(30):
		await get_tree().physics_frame
	assert_lt(actor.position.x, -8.0, "反向输入必须能离开窄入口")
	assert_false(actor._manual_detouring)
	assert_true(actor.cancel_motion(1))
	actor.queue_free()
	for wall: StaticBody2D in walls:
		wall.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_continuous_speeds_and_cancel() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var speeds := [20.0, 40.0, 120.0, 160.0]
	var actors: Array[FieldActor] = []
	for speed: float in speeds:
		var actor := _actor(Vector2.ZERO)
		assert_true(actor.start_continuous_motion(int(speed), {"direction": 32},
			Vector2.ZERO, Vector2.RIGHT, speed, FieldActorState.Action.WALK))
		actors.append(actor)
	for frame in range(15):
		await get_tree().process_frame
	var start := []
	var last := []
	var still := [0, 0, 0, 0]
	var longest_still := [0, 0, 0, 0]
	for actor: FieldActor in actors:
		start.append(actor.position.x)
		last.append(actor.position.x)
	var started := Time.get_ticks_usec()
	for frame in range(90):
		await get_tree().process_frame
		for index in range(actors.size()):
			if is_equal_approx(actors[index].position.x, last[index]):
				still[index] += 1
				longest_still[index] = maxi(longest_still[index], still[index])
			else:
				still[index] = 0
			last[index] = actors[index].position.x
	var elapsed := float(Time.get_ticks_usec() - started) / 1000000.0
	var measured := []
	for index in range(actors.size()):
		measured.append((actors[index].position.x - float(start[index])) / elapsed)
		assert_almost_eq(measured[index], speeds[index], 5.0)
		assert_lte(longest_still[index], ceili(60.0 / speeds[index]) + 2)
		assert_true(actors[index].cancel_motion(int(speeds[index])))
		assert_eq(actors[index].constant_force, Vector2.ZERO)
		assert_eq(actors[index].linear_velocity, Vector2.ZERO)
	var stopped := actors[3].position
	for frame in range(10):
		await get_tree().process_frame
	assert_eq(actors[3].position, stopped)
	print("FIELD_MOTION speeds=%s max_stationary_frames=%s" % [measured, longest_still])
	Engine.max_fps = previous_fps


func test_target_arrival_is_exact_without_visible_backstep() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var actors: Array[FieldActor] = []
	var destinations: Array[Vector2] = []
	var arrived := [false, false, false, false]
	var last := []
	var backsteps := [0.0, 0.0, 0.0, 0.0]
	for index in range(4):
		var start := Vector2(24, 40 + index * 32)
		var destination := start + Vector2(80 + index, 0)
		var actor := _actor(start)
		actor.motion_arrived.connect(func(_id: int) -> void: arrived[index] = true)
		assert_true(actor.start_motion(index + 1, {"direction": 32}, start, destination, 160.0))
		actors.append(actor)
		destinations.append(destination)
		last.append(start.x)
	for frame in range(50):
		await get_tree().process_frame
		for index in range(actors.size()):
			backsteps[index] = maxf(backsteps[index], float(last[index]) - actors[index].position.x)
			last[index] = actors[index].position.x
	for index in range(actors.size()):
		assert_true(arrived[index])
		assert_eq(actors[index].position, destinations[index])
		assert_eq(actors[index].linear_velocity, Vector2.ZERO)
		assert_eq(actors[index].constant_force, Vector2.ZERO)
		assert_lte(backsteps[index], 0.01)
	print("FIELD_MOTION rendered_backsteps=%s" % [backsteps])
	Engine.max_fps = previous_fps


func test_continuous_motion_bypasses_wall_and_continues() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var wall := TileMapLayer.new()
	wall.tile_set = preload("res://game/field/map/terrain_collision.tres")
	add_child_autofree(wall)
	wall.set_cell(Vector2i(5, 2), 0, Vector2i.ZERO)
	wall.set_cell(Vector2i(4, 1), 0, Vector2i.ZERO)
	wall.set_cell(Vector2i(10, 5), 0, Vector2i.ZERO)
	var actor := _actor(Vector2(24, 40))
	var vertical := _actor(Vector2(168, 24))
	var state := {"direction": 32, "action": 0}
	var vertical_state := {"direction": 32, "action": 0}
	assert_true(actor.start_continuous_motion(1, state, actor.position,
		Vector2.RIGHT, 80.0, FieldActorState.Action.WALK))
	assert_true(vertical.start_continuous_motion(2, vertical_state, vertical.position,
		Vector2.DOWN, 80.0, FieldActorState.Action.WALK))
	for frame in range(150):
		await get_tree().process_frame
	assert_gt(actor.position.x, 104.0, "actor must pass the obstacle")
	assert_gt(actor.position.y, 47.0, "actor must use the unobstructed side")
	assert_gt(vertical.position.y, 104.0, "vertical motion must also pass the obstacle")
	assert_gt(absf(vertical.position.x - 168.0), 7.0)
	assert_eq(state.action, FieldActorState.Action.WALK)
	assert_eq(state.lastDirection, FieldActorState.Facing.RIGHT)
	assert_true(actor.cancel_motion(1))
	assert_true(vertical.cancel_motion(2))
	Engine.max_fps = previous_fps


func test_manual_motion_traverses_one_tile_corridor() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var walls := TileMapLayer.new()
	walls.tile_set = preload("res://game/field/map/terrain_collision.tres")
	add_child_autofree(walls)
	for x in range(1, 10):
		walls.set_cell(Vector2i(x, 1), 0, Vector2i.ZERO)
		walls.set_cell(Vector2i(x, 3), 0, Vector2i.ZERO)
	var actors: Array[FieldActor] = []
	for offset in [-1.0, -0.5, 0.0, 0.5, 1.0]:
		var actor := _actor(Vector2(24, 40 + offset))
		assert_true(actor.start_continuous_motion(1, {"direction": 32}, actor.position,
			Vector2.RIGHT, 80.0, FieldActorState.Action.WALK))
		actors.append(actor)
	for frame in range(120):
		await get_tree().process_frame
	for actor: FieldActor in actors:
		assert_gt(actor.position.x, 130.0, "角色应能通过一格宽的通道")
		assert_almost_eq(actor.position.y, 40.0, 0.4)
		assert_true(actor.cancel_motion(1))
	Engine.max_fps = previous_fps


func test_manual_motion_bypasses_wall_left_and_up() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var wall := TileMapLayer.new()
	wall.tile_set = preload("res://game/field/map/terrain_collision.tres")
	add_child_autofree(wall)
	wall.set_cell(Vector2i(5, 2), 0, Vector2i.ZERO)
	wall.set_cell(Vector2i(20, 5), 0, Vector2i.ZERO)
	var left := _actor(Vector2(168, 40))
	var up := _actor(Vector2(328, 168))
	assert_true(left.start_continuous_motion(1, {"direction": 32}, left.position,
		Vector2.LEFT, 80.0, FieldActorState.Action.WALK))
	assert_true(up.start_continuous_motion(2, {"direction": 32}, up.position,
		Vector2.UP, 80.0, FieldActorState.Action.WALK))
	for frame in range(150):
		await get_tree().process_frame
	assert_lt(left.position.x, 64.0)
	assert_gt(absf(left.position.y - 40.0), 7.0)
	assert_lt(up.position.y, 64.0)
	assert_gt(absf(up.position.x - 328.0), 7.0)
	assert_true(left.cancel_motion(1))
	assert_true(up.cancel_motion(2))
	Engine.max_fps = previous_fps


func test_manual_blocked_motion_resumes_when_wall_is_removed() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var wall := StaticBody2D.new()
	wall.position = Vector2(88, 40)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 1000)
	var collider := CollisionShape2D.new()
	collider.shape = shape
	wall.add_child(collider)
	add_child_autofree(wall)
	var actor := _actor(Vector2(24, 40))
	var state := {"direction": 32, "action": 0}
	assert_true(actor.start_continuous_motion(1, state, actor.position,
		Vector2.RIGHT, 80.0, FieldActorState.Action.WALK))
	for frame in range(80):
		await get_tree().process_frame
	assert_lt(actor.position.x, 80.0)
	assert_true(actor.manual_pushing_terrain())
	assert_eq(state.action, FieldActorState.Action.WALK)
	assert_eq(state.lastDirection, FieldActorState.Facing.RIGHT)
	wall.queue_free()
	for frame in range(60):
		await get_tree().process_frame
	assert_gt(actor.position.x, 104.0)
	assert_false(actor.manual_pushing_terrain())
	assert_true(actor.cancel_motion(1))
	var stopped := actor.position
	for frame in range(10):
		await get_tree().process_frame
	assert_eq(actor.position, stopped)
	Engine.max_fps = previous_fps


func test_changed_input_leaves_terrain_contact() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var wall := StaticBody2D.new()
	wall.position = Vector2(40, 16)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 16)
	var collider := CollisionShape2D.new()
	collider.shape = shape
	wall.add_child(collider)
	add_child_autofree(wall)
	var actor := _actor(Vector2(40, 40))
	assert_true(actor.start_continuous_motion(1, {"direction": 32}, actor.position,
		Vector2.UP, 80.0, FieldActorState.Action.WALK))
	for frame: int in range(30):
		await get_tree().physics_frame
	assert_true(actor.update_continuous_motion(1, Vector2.RIGHT, 80.0, FieldActorState.Action.WALK))
	for frame in range(90):
		await get_tree().process_frame
	assert_gt(actor.position.x, 80.0, "改变输入后应离开真实接触地形，实际位置 %s" % actor.position)
	assert_true(actor.cancel_motion(1))
	Engine.max_fps = previous_fps


func test_targeted_motion_stops_at_terrain() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var wall := StaticBody2D.new()
	wall.position = Vector2(88, 40)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 80)
	var collider := CollisionShape2D.new()
	collider.shape = shape
	wall.add_child(collider)
	add_child_autofree(wall)
	var actor := _actor(Vector2(24, 40))
	var blocked := [false]
	var arrived := [false]
	actor.motion_blocked.connect(func(_id: int) -> void: blocked[0] = true)
	actor.motion_arrived.connect(func(_id: int) -> void: arrived[0] = true)
	assert_true(actor.start_motion(1, {"direction": 32}, actor.position, Vector2(160, 40),
		160.0, FieldActorState.Action.WALK))
	for frame in range(60):
		await get_tree().process_frame
	assert_true(blocked[0])
	assert_false(arrived[0])
	assert_lt(actor.position.x, 74.0)
	assert_eq(actor.constant_force, Vector2.ZERO)
	assert_eq(actor.linear_velocity, Vector2.ZERO)
	Engine.max_fps = previous_fps


func test_npc_wander_assists_narrow_entry_and_reaches_target() -> void:
	var previous_fps: int = Engine.max_fps
	Engine.max_fps = 60
	_narrow_wall(Vector2(32, 0), Vector2(16, 16))
	_narrow_wall(Vector2(64, -16), Vector2(16, 16))
	_narrow_wall(Vector2(40, -32), Vector2(128, 16))
	_narrow_wall(Vector2(40, 72), Vector2(128, 128))
	var actor: FieldActor = _actor(Vector2.ZERO, 2)
	var destination: Vector2 = Vector2(120, 0)
	var arrived: Array[bool] = [false]
	var blocked: Array[bool] = [false]
	actor.motion_arrived.connect(func(_id: int) -> void: arrived[0] = true)
	actor.motion_blocked.connect(func(_id: int) -> void: blocked[0] = true)
	await get_tree().physics_frame
	assert_true(actor.start_motion(1, {"direction": 32}, actor.position, destination, 80.0,
		FieldActorState.Action.WANDER))
	var saw_detour: bool = false
	var recovered: bool = false
	var largest_step: float = 0.0
	var moving_samples: int = 0
	var stationary_samples: int = 0
	var previous: Vector2 = actor.position
	for frame: int in range(240):
		await get_tree().physics_frame
		largest_step = maxf(largest_step, previous.distance_to(actor.position))
		if recovered and actor.position.x > 80.0 and actor.position.x < 110.0:
			moving_samples += 1
			if previous.is_equal_approx(actor.position):
				stationary_samples += 1
		previous = actor.position
		saw_detour = saw_detour or actor._manual_detouring
		if saw_detour and not actor._manual_detouring and actor._motion_velocity.x > 0.0:
			recovered = true
		if arrived[0] or blocked[0]:
			break
	assert_true(saw_detour, "自主游走应使用现有窄入口辅助")
	assert_true(recovered, "侧移后应恢复目标方向")
	assert_true(arrived[0], "自主游走应到达原目标")
	assert_false(blocked[0])
	assert_eq(actor.position, destination)
	assert_lt(largest_step, 4.0, "60 FPS 下不能跳跃到目标")
	assert_gt(moving_samples, 10, "应检查恢复前进后的连续帧")
	assert_lt(stationary_samples, 4, "60 FPS 下不能人为分段推进")
	Engine.max_fps = previous_fps


func test_slow_npc_preserves_detour_until_forward_is_clear() -> void:
	var map := BattleMap.new()
	var rows: Array = []
	for y: int in range(8):
		var row: Array = []
		row.resize(8)
		row.fill(0)
		rows.append(row)
	rows[2][3] = 1
	assert_true(map.setup_terrain({"width_tiles": 8, "height_tiles": 8, "cell_flags": rows}))
	add_child_autofree(map)
	var actor := _actor(Vector2(40, 40), 2)
	actor.set_collision_map(map)
	var arrived := [false]
	var blocked := [false]
	var invalid_footprint := [false]
	actor.motion_arrived.connect(func(_id: int) -> void: arrived[0] = true)
	actor.motion_blocked.connect(func(_id: int) -> void: blocked[0] = true)
	actor.motion_position_changed.connect(func(_id: int, point: Vector2) -> void:
		if not map.actor_footprint_clear(Vector2i(point)):
			invalid_footprint[0] = true)
	assert_true(actor.start_motion(1, {}, actor.position, Vector2(72, 40), 20.0,
		FieldActorState.Action.WANDER))
	for frame: int in range(600):
		await get_tree().physics_frame
		if arrived[0] or blocked[0]:
			break
	assert_true(arrived[0], "低速绕障应持续侧移并到达可通行目标")
	assert_false(blocked[0])
	assert_false(invalid_footprint[0])
	assert_eq(actor.position, Vector2(72, 40))


func test_slow_city_npc_passes_multiple_detours() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var scene := load(AssetCatalog.map_scene_path(6)) as PackedScene
	var map := scene.instantiate() as BattleMap
	assert_true(map.setup(resources.load_map(6)))
	add_child_autofree(map)
	var actor := _actor(Vector2(184, 328), 48)
	actor.set_collision_map(map)
	var arrived := [false]
	var blocked := [false]
	var invalid_footprint := [false]
	actor.motion_arrived.connect(func(_id: int) -> void: arrived[0] = true)
	actor.motion_blocked.connect(func(_id: int) -> void: blocked[0] = true)
	actor.motion_position_changed.connect(func(_id: int, point: Vector2) -> void:
		if not map.actor_footprint_clear(Vector2i(point)):
			invalid_footprint[0] = true)
	assert_true(actor.start_motion(1, {}, actor.position, Vector2(184, 392), 20.0,
		FieldActorState.Action.WANDER))
	var furthest_left := actor.position.x
	for frame: int in range(600):
		await get_tree().physics_frame
		furthest_left = minf(furthest_left, actor.position.x)
		if arrived[0] or blocked[0]:
			break
	assert_lte(furthest_left, 152.0, "真实地图上应连续绕过两处地形")
	assert_true(arrived[0], "连续绕障后应到达可通行目标")
	assert_false(blocked[0])
	assert_false(invalid_footprint[0])
	assert_eq(actor.position, Vector2(184, 392))


func test_slow_city_npc_finishes_when_destination_is_blocked() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var scene := load(AssetCatalog.map_scene_path(6)) as PackedScene
	var map := scene.instantiate() as BattleMap
	assert_true(map.setup(resources.load_map(6)))
	add_child_autofree(map)
	for sample: Array in [[Vector2(104, 184), Vector2(72, 184)],
			[Vector2(419, 104), Vector2(418, 102)]]:
		var actor := _actor(sample[0], 48)
		actor.set_collision_map(map)
		var blocked := [false]
		var invalid_footprint := [false]
		actor.motion_blocked.connect(func(_id: int) -> void: blocked[0] = true)
		actor.motion_position_changed.connect(func(_id: int, point: Vector2) -> void:
			if not map.actor_footprint_clear(Vector2i(point)):
				invalid_footprint[0] = true)
		assert_false(map.actor_footprint_clear(Vector2i(sample[1])))
		assert_true(actor.start_motion(1, {}, actor.position, sample[1], 20.0,
			FieldActorState.Action.WANDER))
		for frame: int in range(600):
			await get_tree().physics_frame
			if blocked[0]:
				break
		assert_true(blocked[0], "不可通行的目标应结束本段自主移动")
		assert_false(invalid_footprint[0])
		actor.queue_free()
		await get_tree().process_frame


func test_npc_wander_reports_impenetrable_terrain() -> void:
	var previous_fps: int = Engine.max_fps
	Engine.max_fps = 60
	_narrow_wall(Vector2(64, 0), Vector2(16, 1000))
	var actor: FieldActor = _actor(Vector2.ZERO, 2)
	var blocked: Array[bool] = [false]
	var arrived: Array[bool] = [false]
	actor.motion_blocked.connect(func(_id: int) -> void: blocked[0] = true)
	actor.motion_arrived.connect(func(_id: int) -> void: arrived[0] = true)
	await get_tree().physics_frame
	assert_true(actor.start_motion(1, {"direction": 32}, actor.position,
		Vector2(120, 0), 80.0, FieldActorState.Action.WANDER))
	for frame: int in range(120):
		await get_tree().physics_frame
		if blocked[0]:
			break
	assert_true(blocked[0], "无侧路时应结束本段自主游走")
	assert_false(arrived[0])
	assert_lt(actor.position.x, 50.0)
	assert_eq(actor.linear_velocity, Vector2.ZERO)
	Engine.max_fps = previous_fps


func test_targeted_motion_slides_and_reaches_free_destination() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var wall := StaticBody2D.new()
	wall.position = Vector2(88, 80)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 60)
	var collider := CollisionShape2D.new()
	collider.shape = shape
	wall.add_child(collider)
	add_child_autofree(wall)
	var actor := _actor(Vector2(24, 40))
	var npc: FieldActor = _actor(Vector2(24, 40), 2)
	var destination := Vector2(120, 120)
	var arrived := [false]
	var blocked := [false]
	var npc_arrived: Array[bool] = [false]
	var npc_blocked: Array[bool] = [false]
	var largest_step: Array[float] = [0.0]
	var previous: Array[Vector2] = [actor.position]
	actor.motion_position_changed.connect(func(_id: int, point: Vector2) -> void:
		largest_step[0] = maxf(largest_step[0], previous[0].distance_to(point))
		previous[0] = point)
	actor.motion_arrived.connect(func(_id: int) -> void: arrived[0] = true)
	actor.motion_blocked.connect(func(_id: int) -> void: blocked[0] = true)
	npc.motion_arrived.connect(func(_id: int) -> void: npc_arrived[0] = true)
	npc.motion_blocked.connect(func(_id: int) -> void: npc_blocked[0] = true)
	assert_true(actor.start_motion(1, {"direction": 32}, actor.position, destination, 80.0,
		FieldActorState.Action.WALK))
	assert_true(npc.start_motion(2, {"direction": 32}, npc.position, destination, 80.0,
		FieldActorState.Action.WANDER))
	for frame in range(220):
		await get_tree().process_frame
		if (arrived[0] or blocked[0]) and (npc_arrived[0] or npc_blocked[0]):
			break
	assert_true(arrived[0], "native sliding should lead to the reachable destination")
	assert_false(blocked[0])
	assert_eq(actor.position, destination)
	assert_true(npc_arrived[0], "斜向自主游走应到达可通行的目标")
	assert_false(npc_blocked[0])
	assert_eq(npc.position, destination)
	assert_lt(largest_step[0], 4.0, "arrival must not teleport across the wall")
	assert_eq(actor.constant_force, Vector2.ZERO)
	Engine.max_fps = previous_fps


func test_targeted_slide_reports_unreachable_destination() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var wall := StaticBody2D.new()
	wall.position = Vector2(88, 80)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 1000)
	var collider := CollisionShape2D.new()
	collider.shape = shape
	wall.add_child(collider)
	add_child_autofree(wall)
	var actor := _actor(Vector2(24, 40))
	var blocked := [false]
	var arrived := [false]
	actor.motion_blocked.connect(func(_id: int) -> void: blocked[0] = true)
	actor.motion_arrived.connect(func(_id: int) -> void: arrived[0] = true)
	assert_true(actor.start_motion(1, {"direction": 32}, actor.position, Vector2(120, 120),
		80.0, FieldActorState.Action.WALK))
	for frame in range(600):
		await get_tree().process_frame
		if blocked[0] or arrived[0]:
			break
	assert_true(blocked[0], "an unreachable target must stop instead of looping")
	assert_false(arrived[0])
	assert_lt(actor.position.x, 74.0)
	assert_eq(actor.constant_force, Vector2.ZERO)
	Engine.max_fps = previous_fps


func test_diagonal_and_short_targets_arrive_exactly() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var diagonal := _actor(Vector2(24, 40))
	var short := _actor(Vector2(24, 200))
	var diagonal_end := Vector2(104, 120)
	var short_end := Vector2(25, 200)
	var arrivals := [false, false]
	diagonal.motion_arrived.connect(func(_id: int) -> void: arrivals[0] = true)
	short.motion_arrived.connect(func(_id: int) -> void: arrivals[1] = true)
	assert_true(diagonal.start_motion(1, {"direction": 32}, diagonal.position, diagonal_end, 160))
	assert_true(short.start_motion(2, {"direction": 32}, short.position, short_end, 160))
	for frame in range(70):
		await get_tree().process_frame
	assert_true(arrivals[0])
	assert_true(arrivals[1])
	assert_eq(diagonal.position, diagonal_end)
	assert_eq(short.position, short_end)
	assert_eq(diagonal.constant_force, Vector2.ZERO)
	assert_eq(short.constant_force, Vector2.ZERO)
	Engine.max_fps = previous_fps


func test_actors_cross_and_interaction_area_detects_contact() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var first := _actor(Vector2(24, 40), 0)
	var second := _actor(Vector2(104, 40), 2)
	var npc_first: FieldActor = _actor(Vector2(24, 100), 3)
	var npc_second: FieldActor = _actor(Vector2(104, 100), 4)
	assert_true(first.start_continuous_motion(1, {"direction": 32}, first.position,
		Vector2.RIGHT, 80.0, FieldActorState.Action.WALK))
	assert_true(second.start_continuous_motion(2, {"direction": 32}, second.position,
		Vector2.LEFT, 80.0, FieldActorState.Action.WALK))
	assert_true(npc_first.start_motion(3, {}, npc_first.position, Vector2(104, 100), 80.0,
		FieldActorState.Action.WANDER))
	assert_true(npc_second.start_motion(4, {}, npc_second.position, Vector2(24, 100), 80.0,
		FieldActorState.Action.WANDER))
	var detected := false
	for frame in range(80):
		await get_tree().process_frame
		detected = detected or first.nearby_actor_ids().has(2)
	assert_true(detected)
	assert_gt(first.position.x, second.position.x)
	assert_eq(npc_first.position, Vector2(104, 100))
	assert_eq(npc_second.position, Vector2(24, 100))
	assert_true(first.cancel_motion(1))
	assert_true(second.cancel_motion(2))
	Engine.max_fps = previous_fps


func test_pause_resume_keeps_configured_speed() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var actor := _actor(Vector2.ZERO)
	assert_true(actor.start_continuous_motion(1, {"direction": 32}, actor.position,
		Vector2.RIGHT, 40.0, FieldActorState.Action.WALK))
	for frame in range(20):
		await get_tree().process_frame
	actor.set_motion_paused(true)
	for frame in range(3):
		await get_tree().process_frame
	var paused := actor.position
	for frame in range(15):
		await get_tree().process_frame
	assert_eq(actor.position, paused)
	actor.set_motion_paused(false)
	for frame in range(45):
		await get_tree().process_frame
	assert_almost_eq(actor.position.x - paused.x, 30.0, 2.0)
	assert_true(actor.cancel_motion(1))
	Engine.max_fps = previous_fps


func test_integer_slide_and_speed_after_wall_removal() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var wall := StaticBody2D.new()
	wall.position = Vector2(88, 80)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 160)
	var collider := CollisionShape2D.new()
	collider.shape = shape
	wall.add_child(collider)
	add_child_autofree(wall)
	var actor := _actor(Vector2(24, 40))
	assert_true(actor.start_continuous_motion(1, {"direction": 32}, actor.position,
		Vector2.ONE, 40.0, FieldActorState.Action.WALK))
	for frame in range(120):
		await get_tree().process_frame
	var sliding := actor.position
	assert_lt(sliding.x, 74.0)
	assert_gt(sliding.y, 85.0)
	wall.queue_free()
	for frame in range(15):
		await get_tree().process_frame
	var start := actor.position
	var started := Time.get_ticks_usec()
	var last := start
	var max_step := 0.0
	for frame in range(60):
		await get_tree().process_frame
		max_step = maxf(max_step, last.distance_to(actor.position))
		last = actor.position
	var elapsed := float(Time.get_ticks_usec() - started) / 1000000.0
	var speed := start.distance_to(actor.position) / elapsed
	print("FIELD_MOTION slide=%s recovered_speed=%.2f max_step=%.3f" %
		[sliding, speed, max_step])
	assert_almost_eq(speed, 40.0, 3.0)
	assert_lte(max_step, sqrt(2.0))
	assert_true(actor.cancel_motion(1))
	Engine.max_fps = previous_fps
