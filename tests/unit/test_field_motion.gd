extends "res://tests/unit/gut_case.gd"

const ACTOR_SCENE = preload("res://game/field/actors/actor/actor.tscn")
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")


class DetourProbe extends FieldActor:
	var checked_forward: Vector2 = Vector2.ZERO
	var forward_clear: bool = false
	var clear_side: Vector2 = Vector2.ZERO
	var clear_distance: float = 1.0

	func _manual_forward_clear(_forward: Vector2) -> bool:
		return forward_clear

	func _manual_detour_clear(side: Vector2, distance: float, forward: Vector2) -> bool:
		checked_forward = forward
		return side == clear_side and distance == clear_distance


func _actor(start: Vector2, actor_id: int = 0) -> FieldActor:
	var actor := ACTOR_SCENE.instantiate() as FieldActor
	actor.position = start
	add_child_autofree(actor)
	actor.configure(actor_id)
	return actor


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


func test_diagonal_detour_checks_actual_direction() -> void:
	var actor := ACTOR_SCENE.instantiate() as FieldActor
	actor.set_script(DetourProbe)
	add_child_autofree(actor)
	actor.configure(0)
	assert_true(actor.start_continuous_motion(1, {"direction": 32}, Vector2.ZERO,
		Vector2(1, 1), 80.0, FieldActorState.Action.WALK))
	actor.linear_velocity = Vector2.ZERO
	actor._update_manual_motion(1.0 / 60.0)
	assert_true((actor as DetourProbe).checked_forward.is_equal_approx(Vector2(1, 1).normalized()))
	assert_true(actor.cancel_motion(1))


func test_diagonal_contact_probes_side_route_while_solver_slides() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var wall := StaticBody2D.new()
	wall.position = Vector2(40, 40)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 16)
	var collider := CollisionShape2D.new()
	collider.shape = shape
	wall.add_child(collider)
	add_child_autofree(wall)
	var actor := _actor(Vector2(24, 40))
	assert_true(actor.start_continuous_motion(1, {}, actor.position,
		Vector2(1, -1), 80.0, FieldActorState.Action.WALK))
	await get_tree().process_frame
	actor.linear_velocity = Vector2.UP * 80.0
	actor._update_manual_motion(1.0 / 60.0)
	assert_true(actor._manual_detouring,
		"斜向请求仍有切向速度时，接触地形也应搜索可恢复请求方向的侧路")
	assert_true(actor.cancel_motion(1))
	Engine.max_fps = previous_fps


func test_side_step_uses_budget_and_retries_forward_next_update() -> void:
	var actor: FieldActor = ACTOR_SCENE.instantiate() as FieldActor
	actor.set_script(DetourProbe)
	add_child_autofree(actor)
	actor.configure(0)
	var probe: DetourProbe = actor as DetourProbe
	probe.clear_side = Vector2.UP
	assert_true(actor.start_continuous_motion(1, {}, actor.position,
		Vector2.RIGHT, 160.0, FieldActorState.Action.RUN))
	actor._update_manual_motion(1.0 / 60.0)
	assert_eq(actor.linear_velocity, Vector2.UP * 60.0, "1像素侧移不应消耗完整跑步步长")
	probe.forward_clear = true
	actor._update_manual_motion(1.0 / 60.0)
	assert_eq(actor.linear_velocity, Vector2.RIGHT * 160.0, "下一次更新立即重试请求方向")
	probe.forward_clear = false
	probe.clear_distance = 32.0
	actor._update_manual_motion(1.0 / 60.0)
	assert_false(actor._manual_detouring, "原版侧向搜索不包括32像素")
	assert_true(actor.cancel_motion(1))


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
	for actor: FieldActor in actors:
		start.append(actor.position.x)
		last.append(actor.position.x)
	var started := Time.get_ticks_usec()
	for frame in range(90):
		await get_tree().process_frame
		for index in range(actors.size()):
			if is_equal_approx(actors[index].position.x, last[index]):
				still[index] += 1
			last[index] = actors[index].position.x
	var elapsed := float(Time.get_ticks_usec() - started) / 1000000.0
	var measured := []
	for index in range(actors.size()):
		measured.append((actors[index].position.x - float(start[index])) / elapsed)
		assert_almost_eq(measured[index], speeds[index], 5.0)
		assert_lt(still[index], 4)
		assert_true(actors[index].cancel_motion(int(speeds[index])))
		assert_eq(actors[index].constant_force, Vector2.ZERO)
		assert_eq(actors[index].linear_velocity, Vector2.ZERO)
	var stopped := actors[3].position
	for frame in range(10):
		await get_tree().process_frame
	assert_eq(actors[3].position, stopped)
	print("FIELD_MOTION speeds=%s stationary_frames=%s" % [measured, still])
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
		if saw_detour and not actor._manual_detouring and actor.linear_velocity.x > 0.0:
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
	var largest_step := 0.0
	var previous := actor.position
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
		largest_step = maxf(largest_step, previous.distance_to(actor.position))
		previous = actor.position
		if (arrived[0] or blocked[0]) and (npc_arrived[0] or npc_blocked[0]):
			break
	assert_true(arrived[0], "native sliding should lead to the reachable destination")
	assert_false(blocked[0])
	assert_eq(actor.position, destination)
	assert_true(npc_arrived[0], "斜向自主游走应到达可通行的目标")
	assert_false(npc_blocked[0])
	assert_eq(npc.position, destination)
	assert_lt(largest_step, 4.0, "arrival must not teleport across the wall")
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


func test_native_slide_and_speed_after_wall_removal() -> void:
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
	assert_lt(max_step, 1.0)
	assert_true(actor.cancel_motion(1))
	Engine.max_fps = previous_fps
