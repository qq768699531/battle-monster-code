class_name FieldActor
extends RigidBody2D

## Map movement consumes distance interpolated by a physics-mode Tween and commits
## only integer positions validated against the map's 16px footprint. Cardinal
## detours search offsets 1..31px. Manual input slides along any clear requested
## component and detours only when every nonzero component is blocked.
## A detour retains its side while viable and stops at the first clear forward exit.
## Script walks bypass terrain, but still commit integer positions. The separate
## camera-pan instance uses its existing unconstrained physics-driven target motion.
signal motion_position_changed(effect_id: int, position: Vector2)
signal motion_arrived(effect_id: int)
signal motion_cancelled(effect_id: int)
signal motion_blocked(effect_id: int)
signal motion_pose_changed(effect_id: int)

const HERO_DEFAULT_SPEED := 120.0
const NPC_DEFAULT_SPEED := 80.0
const ARRIVAL_LAYER := 4
const TERRAIN_LAYER := 1
const MANUAL_SIDE_SCAN := 32
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")

@onready var _interaction_area: Area2D = $InteractionArea
@onready var _arrival_goal: Area2D = $ArrivalGoal
@onready var _arrival_shape: CollisionShape2D = $ArrivalGoal/CollisionShape2D
@onready var _redirect_goal: Area2D = $RedirectGoal
@onready var _redirect_shape: CollisionShape2D = $RedirectGoal/CollisionShape2D

var _default_speed := NPC_DEFAULT_SPEED
var _actor_id := -1
var _motion_actor: Dictionary = {}
var _motion_action := FieldActorState.Action.SCRIPT_WALK
var _motion_effect_id := -1
var _motion_destination := Vector2.ZERO
var _motion_velocity := Vector2.ZERO
var _manual_velocity := Vector2.ZERO
var _manual_detouring := false
var _manual_stalled := false
var _script_original_collision_mask := 0
var _script_terrain_bypass_active := false
var _motion_targeted := false
var _motion_paused := false
var _target_realign := false
var _arrival_pending := false
var _redirected := false
var _redirect_distance := INF
var _committed_position := Vector2.ZERO
var _interaction_ready := false
var _collision_map: BattleMap
var _motion_tween: Tween
var _travel_progress := 0.0
var _travel_cycles := 0
var _travel_extent := 0.0
var _previous_distance := 0.0
var _virtual_position := Vector2.ZERO
var motion_position: Vector2:
	set(value):
		if position != value:
			_interaction_ready = false
			position = value
			if is_inside_tree():
				PhysicsServer2D.body_set_state(get_rid(),
					PhysicsServer2D.BODY_STATE_TRANSFORM, global_transform)
		motion_position = value
		_committed_position = value


func configure(actor_id: int) -> void:
	_actor_id = actor_id
	_default_speed = NPC_DEFAULT_SPEED
	if actor_id == 0:
		_default_speed = HERO_DEFAULT_SPEED
	_arrival_shape.shape = _arrival_shape.shape.duplicate()
	_redirect_shape.shape = _redirect_shape.shape.duplicate()
	_committed_position = position


func set_collision_map(map: BattleMap) -> void:
	_collision_map = map


func start_motion(effect_id: int, actor: Dictionary, start: Vector2,
		destination: Vector2, speed_pixels_per_second: float = 0.0,
		action: int = FieldActorState.Action.SCRIPT_WALK) -> bool:
	return _begin_motion(effect_id, actor, start, destination - start, destination,
		true, speed_pixels_per_second, action)


func start_continuous_motion(effect_id: int, actor: Dictionary, start: Vector2,
		direction: Vector2, speed_pixels_per_second: float, action: int) -> bool:
	if direction.is_zero_approx():
		push_error("连续演员移动需要有效方向。")
		return false
	return _begin_motion(effect_id, actor, start, direction, Vector2.ZERO,
		false, speed_pixels_per_second, action)


func update_continuous_motion(effect_id: int, direction: Vector2,
		speed: float, action: int) -> bool:
	if _motion_effect_id != effect_id or _motion_targeted or direction.is_zero_approx() \
			or not is_finite(speed) or speed <= 0.0:
		push_error("连续演员移动更新的编号、方向或速度无效。")
		return false
	if _uses_integer_motion():
		_advance_integer_motion()
	else:
		_commit_position(effect_id)
	if _motion_effect_id != effect_id:
		return false
	var requested_direction: Vector2 = direction.normalized()
	var direction_changed: bool = not _manual_velocity.normalized().is_equal_approx(
		requested_direction)
	var retain_detour: bool = _manual_detouring and \
		_same_manual_heading(_manual_velocity, requested_direction)
	var velocity: Vector2 = requested_direction * speed
	_manual_velocity = velocity
	var detour_changed: bool = direction_changed and _manual_detouring and not retain_detour
	if direction_changed and not retain_detour:
		_manual_detouring = false
		_target_realign = false
		if detour_changed:
			_motion_velocity = Vector2.ZERO
			linear_velocity = Vector2.ZERO
			constant_force = Vector2.ZERO
			_virtual_position = position
		else:
			_motion_velocity = velocity
	if _uses_integer_motion():
		_motion_tween.set_speed_scale(speed)
	_motion_action = action
	var pose: Dictionary = _motion_actor.duplicate()
	FieldActorState.begin_motion(pose, position, position + direction, action)
	var pose_changed: bool = pose.get("direction") != _motion_actor.get("direction") or \
		pose.get("lastDirection") != _motion_actor.get("lastDirection") or \
		pose.get("action") != _motion_actor.get("action")
	if pose_changed:
		_motion_actor["direction"] = pose["direction"]
		_motion_actor["lastDirection"] = pose["lastDirection"]
		_motion_actor["action"] = pose["action"]
		_motion_actor.erase("animationEndMode")
	if pose_changed or detour_changed:
		motion_pose_changed.emit(effect_id)
	if _motion_effect_id != effect_id:
		return false
	return true


func _same_manual_heading(previous: Vector2, next: Vector2) -> bool:
	var horizontal: bool = absf(previous.x) >= absf(previous.y)
	if horizontal != (absf(next.x) >= absf(next.y)):
		return false
	if horizontal:
		return signf(previous.x) == signf(next.x)
	return signf(previous.y) == signf(next.y)


func _begin_motion(effect_id: int, actor: Dictionary, start: Vector2, direction: Vector2,
		destination: Vector2, targeted: bool, speed: float, action: int) -> bool:
	if effect_id == -1 or _motion_effect_id != -1:
		push_error("通用演员移动的编号无效或已有移动。")
		return false
	if not is_finite(speed) or speed < 0.0 or not position.is_equal_approx(start):
		push_error("通用演员移动的速度或起点无效。")
		return false
	if speed == 0.0:
		speed = _default_speed
	var integer_motion: bool = _actor_id >= 0
	if integer_motion and _collision_map == null:
		push_error("地形移动未绑定地图通行规则。")
		return false
	_motion_effect_id = effect_id
	_motion_actor = actor
	_motion_action = action
	_motion_targeted = targeted
	if targeted and action == FieldActorState.Action.SCRIPT_WALK:
		_script_original_collision_mask = collision_mask
		collision_mask &= ~TERRAIN_LAYER
		_script_terrain_bypass_active = true
	_motion_destination = destination
	_arrival_pending = false
	_redirected = false
	_redirect_distance = INF
	_manual_detouring = false
	_target_realign = false
	if targeted and direction.is_zero_approx():
		call_deferred("_finish_target", effect_id)
		return true
	var velocity := direction.normalized() * speed
	_motion_velocity = velocity
	_manual_velocity = velocity
	FieldActorState.begin_motion(actor, start, start + direction, action)
	motion_pose_changed.emit(effect_id)
	if _motion_effect_id != effect_id:
		return true
	if integer_motion:
		var before_rounding := position
		motion_position = Vector2(roundi(position.x), roundi(position.y))
		if before_rounding != position:
			motion_position_changed.emit(effect_id, position)
			if _motion_effect_id != effect_id:
				return true
		if targeted:
			_motion_destination = Vector2(roundi(destination.x), roundi(destination.y))
			if _motion_destination == position:
				call_deferred("_finish_target", effect_id)
				return true
			_motion_velocity = (_motion_destination - position).normalized() * speed
			_manual_velocity = _motion_velocity
		_start_integer_motion(speed)
		freeze = true
		return true
	if targeted:
		_place_arrival_goal(start, destination, velocity, _arrival_goal, _arrival_shape)
	linear_velocity = velocity
	constant_force = velocity * mass * linear_damp
	freeze = _motion_paused
	return true


func _place_arrival_goal(start: Vector2, destination: Vector2, velocity: Vector2,
		goal: Area2D, collision: CollisionShape2D) -> void:
	var direction := velocity.normalized()
	var length := maxf(start.distance_to(destination), velocity.length()) + 16.0
	var lead := velocity.length() / float(Engine.physics_ticks_per_second)
	var shape := collision.shape as RectangleShape2D
	shape.size = Vector2(length, length * 2.0)
	goal.global_position = to_global(
		destination - position + direction * (length * 0.5 - lead))
	goal.global_rotation = global_rotation + direction.angle()
	goal.collision_layer = ARRIVAL_LAYER


func _physics_process(_delta: float) -> void:
	if not _interaction_ready:
		call_deferred("_mark_interaction_ready")
	if _motion_effect_id == -1 or _motion_paused:
		return
	if _uses_integer_motion():
		_advance_integer_motion()
		return
	if not position.is_equal_approx(_committed_position):
		_committed_position = position
		motion_position_changed.emit(_motion_effect_id, position)


func _mark_interaction_ready() -> void:
	_interaction_ready = true


func _uses_integer_motion() -> bool:
	return _actor_id >= 0


func _start_integer_motion(speed: float) -> void:
	_virtual_position = position
	_travel_progress = 0.0
	_travel_cycles = 0
	_previous_distance = 0.0
	_travel_extent = float(_collision_map.size_tiles.x + _collision_map.size_tiles.y) * BattleMap.TILE_SIZE
	_motion_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS).set_loops()
	_motion_tween.set_speed_scale(speed)
	_motion_tween.loop_finished.connect(_on_travel_cycle_finished)
	_motion_tween.tween_property(self, "_travel_progress", _travel_extent, _travel_extent).from(0.0)
	if _motion_paused:
		_motion_tween.pause()


func _on_travel_cycle_finished(_count: int) -> void:
	_travel_cycles += 1
	_travel_progress = 0.0


func _commit_integer_step(point: Vector2i) -> bool:
	if not _integer_footprint_clear(point):
		return false
	var effect_id := _motion_effect_id
	motion_position = Vector2(point)
	motion_position_changed.emit(effect_id, position)
	if _motion_effect_id != effect_id:
		return false
	if _motion_targeted and position == _motion_destination:
		_finish_target(effect_id)
		return false
	return true


func _integer_footprint_clear(point: Vector2i) -> bool:
	return (_motion_targeted and _motion_action == FieldActorState.Action.SCRIPT_WALK) or \
		_collision_map.actor_footprint_clear(point)


func _target_has_clear_step() -> bool:
	var center: Vector2i = Vector2i(position)
	var remaining: Vector2 = _motion_destination - position
	var horizontal: int = signi(_manual_velocity.x)
	var vertical: int = signi(_manual_velocity.y)
	if horizontal * remaining.x > 0.0 and \
			_integer_footprint_clear(center + Vector2i(horizontal, 0)):
		return true
	if vertical * remaining.y > 0.0 and \
			_integer_footprint_clear(center + Vector2i(0, vertical)):
		return true
	return false


func _integer_side_step(forward: Vector2i, preferred: Vector2i = Vector2i.ZERO) -> Dictionary:
	var sides: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN]
	if forward.y != 0:
		sides = [Vector2i.LEFT, Vector2i.RIGHT]
	if sides[1] == preferred:
		sides.reverse()
	var center := Vector2i(position)
	for distance: int in range(1, MANUAL_SIDE_SCAN):
		for side: Vector2i in sides:
			if _integer_footprint_clear(center + side * distance + forward):
				return {"direction": side, "distance": distance}
	return {}


func _manual_side_step(forward: Vector2i) -> Vector2i:
	var sides: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN]
	if forward.y != 0 and forward.x == 0:
		sides = [Vector2i.LEFT, Vector2i.RIGHT]
	elif forward.x != 0 and forward.y != 0:
		sides = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
	var center: Vector2i = Vector2i(position)
	var reachable: Array[Vector2i] = sides.duplicate()
	var current: Vector2i = Vector2i(signi(_motion_velocity.x), signi(_motion_velocity.y))
	var best: Vector2i = Vector2i.ZERO
	var opposite: Vector2i = Vector2i.ZERO
	for distance: int in range(1, MANUAL_SIDE_SCAN):
		for side: Vector2i in sides:
			if not reachable.has(side):
				continue
			if (absf(_manual_velocity.x) >= absf(_manual_velocity.y) and side.x * forward.x < 0) \
					or (absf(_manual_velocity.y) > absf(_manual_velocity.x) and side.y * forward.y < 0):
				continue
			var candidate: Vector2i = center + side * distance
			if not _integer_footprint_clear(candidate):
				reachable.erase(side)
				continue
			if not _integer_footprint_clear(candidate + forward):
				continue
			if _manual_detouring and side == current:
				return side
			if side.x * forward.x + side.y * forward.y < 0 and opposite == Vector2i.ZERO:
				opposite = side
			if side.x * forward.x + side.y * forward.y < 0:
				continue
			if best == Vector2i.ZERO:
				best = side
		if best != Vector2i.ZERO and (not _manual_detouring or not reachable.has(current)):
			return best
	if best != Vector2i.ZERO:
		return best
	return opposite


func _advance_integer_motion() -> void:
	var distance := float(_travel_cycles) * _travel_extent + _travel_progress
	var old_velocity := _motion_velocity
	var was_detouring: bool = _manual_detouring
	var detour_direction: Vector2i = Vector2i.ZERO
	var forward: Vector2i = Vector2i(signi(_manual_velocity.x), signi(_manual_velocity.y))
	var travel_direction: Vector2 = _manual_velocity.normalized()
	if not _motion_targeted:
		var center := Vector2i(position)
		var x_clear := forward.x != 0 and _integer_footprint_clear(center + Vector2i(forward.x, 0))
		var y_clear := forward.y != 0 and _integer_footprint_clear(center + Vector2i(0, forward.y))
		var needs_detour := not x_clear and not y_clear
		if _manual_detouring:
			needs_detour = not _integer_footprint_clear(center + forward)
		if needs_detour:
			detour_direction = _manual_side_step(forward)
			if detour_direction == Vector2i.ZERO:
				_previous_distance = distance
				_virtual_position = position
				_manual_stalled = true
				return
			travel_direction = Vector2(detour_direction)
		if (_manual_detouring or detour_direction != Vector2i.ZERO) and \
				not old_velocity.normalized().is_equal_approx(travel_direction):
			_virtual_position = position
		_manual_detouring = detour_direction != Vector2i.ZERO
		_motion_velocity = travel_direction * _manual_velocity.length()
	var travel: Vector2 = travel_direction * (distance - _previous_distance)
	_previous_distance = distance
	if travel.is_zero_approx():
		if (_motion_targeted or was_detouring or _manual_detouring) and \
				not old_velocity.normalized().is_equal_approx(_motion_velocity.normalized()):
			motion_pose_changed.emit(_motion_effect_id)
		return
	var start: Vector2 = _virtual_position
	var initial_position: Vector2 = position
	var end := start + travel
	var cursor := Vector2i(roundi(start.x), roundi(start.y))
	var target := Vector2i(roundi(end.x), roundi(end.y))
	var direction := Vector2i(signi(target.x - cursor.x), signi(target.y - cursor.y))
	var reroute := false
	var blocked_x := false
	var blocked_y := false
	var side := Vector2i.ZERO
	var side_remaining := 0
	var passed_target_axis := false
	# Subpixel travel cannot resolve a manual detour or blocked movement.
	if cursor != target or _motion_targeted:
		_manual_stalled = false
	while cursor != target and _motion_effect_id != -1 and not _motion_paused:
		var tx := INF
		var ty := INF
		if cursor.x != target.x:
			tx = (float(cursor.x) + 0.5 * direction.x - start.x) / travel.x
		if cursor.y != target.y:
			ty = (float(cursor.y) + 0.5 * direction.y - start.y) / travel.y
		var step := Vector2i.ZERO
		if tx <= ty:
			step.x = direction.x
			cursor.x += direction.x
		if ty <= tx:
			step.y = direction.y
			cursor.y += direction.y
		if side != Vector2i.ZERO:
			if not _commit_integer_step(Vector2i(position) + side):
				break
			side_remaining -= 1
			if side_remaining == 0:
				side = Vector2i.ZERO
			continue
		if _motion_targeted:
			if step.x != 0 and step.x * (position.x - _motion_destination.x) >= 0.0:
				step.x = 0
				blocked_x = true
				passed_target_axis = true
				reroute = true
			if step.y != 0 and step.y * (position.y - _motion_destination.y) >= 0.0:
				step.y = 0
				blocked_y = true
				passed_target_axis = true
				reroute = true
			if step == Vector2i.ZERO:
				continue
		if step.x != 0 and step.y != 0:
			var center := Vector2i(position)
			var x_step := Vector2i(step.x, 0)
			var y_step := Vector2i(0, step.y)
			var x_clear := not blocked_x and _integer_footprint_clear(center + x_step)
			var y_clear := not blocked_y and _integer_footprint_clear(center + y_step)
			if x_clear and y_clear and _integer_footprint_clear(center + step):
				_commit_integer_step(center + step)
			elif x_clear:
				blocked_y = true
				reroute = true
				_commit_integer_step(center + x_step)
			elif y_clear:
				blocked_x = true
				reroute = true
				_commit_integer_step(center + y_step)
			else:
				_manual_stalled = true
				reroute = true
				break
			continue
		if (step.x != 0 and blocked_x) or (step.y != 0 and blocked_y):
			continue
		if _commit_integer_step(Vector2i(position) + step):
			if detour_direction == Vector2i.ZERO:
				_manual_detouring = false
			elif _integer_footprint_clear(Vector2i(position) + forward):
				var remaining: float = maxf(travel.length() - position.distance_to(start), 0.0)
				detour_direction = Vector2i.ZERO
				_manual_detouring = false
				travel_direction = _manual_velocity.normalized()
				_motion_velocity = _manual_velocity
				start = position
				travel = travel_direction * remaining
				end = start + travel
				cursor = Vector2i(position)
				target = Vector2i(roundi(end.x), roundi(end.y))
				direction = Vector2i(signi(target.x - cursor.x), signi(target.y - cursor.y))
			continue
		if _motion_effect_id == -1 or _motion_paused:
			break
		if detour_direction != Vector2i.ZERO:
			_manual_stalled = true
			reroute = true
			break
		if not _motion_targeted or \
				(not is_zero_approx(_manual_velocity.x) and not is_zero_approx(_manual_velocity.y)):
			blocked_x = blocked_x or step.x != 0
			blocked_y = blocked_y or step.y != 0
			reroute = true
			continue
		# A blocked destination cannot be reached by alternating side routes.
		if _motion_targeted and not _integer_footprint_clear(Vector2i(_motion_destination)):
			_manual_stalled = true
			break
		var choice := _integer_side_step(step)
		reroute = true
		if choice.is_empty():
			_manual_stalled = true
			break
		side = choice.direction
		side_remaining = choice.distance
		if not _commit_integer_step(Vector2i(position) + side):
			_manual_stalled = true
			break
		side_remaining -= 1
		_manual_detouring = true
		_motion_velocity = Vector2(side) * _manual_velocity.length()
		if side_remaining == 0:
			side = Vector2i.ZERO
	if _motion_effect_id == -1 or _motion_paused:
		if _motion_paused:
			_virtual_position = position
		return
	if position == initial_position and (blocked_x or blocked_y) and not passed_target_axis:
		if not _motion_targeted or not _target_has_clear_step():
			_manual_stalled = true
	if _motion_targeted and _manual_stalled:
		_finish_blocked(_motion_effect_id)
		return
	if reroute:
		var remainder := Vector2.ZERO
		if cursor == target:
			remainder = end - Vector2(target)
			if blocked_x:
				remainder.x = 0.0
			if blocked_y:
				remainder.y = 0.0
		_virtual_position = position + remainder
	else:
		_virtual_position = end
	if _motion_targeted:
		_target_realign = _target_realign or reroute
		# Keep advancing toward the target axis after a detour; immediately
		# aiming back at the target can trap the actor between nearby walls.
		if _target_realign and not _manual_detouring and passed_target_axis:
			_manual_velocity = (_motion_destination - position).normalized() * _manual_velocity.length()
			_target_realign = false
	if not _manual_detouring:
		_motion_velocity = _manual_velocity
	if (_motion_targeted or was_detouring or _manual_detouring) and \
			not old_velocity.normalized().is_equal_approx(_motion_velocity.normalized()):
		motion_pose_changed.emit(_motion_effect_id)


func _on_arrival_area_entered(area: Area2D) -> void:
	if area != _arrival_goal and area != _redirect_goal:
		return
	if not _motion_targeted or _motion_effect_id == -1:
		return
	if _motion_paused or _arrival_pending:
		return
	_arrival_pending = true
	call_deferred("_finish_target", _motion_effect_id)


## Sideways movement changes the displayed pose, not the requested facing.
func manual_detour_facing() -> int:
	if not _manual_detouring:
		return 0
	if _motion_velocity.x < 0.0:
		return FieldActorState.Facing.LEFT
	if _motion_velocity.x > 0.0:
		return FieldActorState.Facing.RIGHT
	if _motion_velocity.y < 0.0:
		return FieldActorState.Facing.UP
	return FieldActorState.Facing.DOWN


func manual_pushing_terrain() -> bool:
	return _motion_effect_id != -1 and not _motion_targeted and not _motion_paused and \
		_manual_stalled


func _finish_target(effect_id: int) -> void:
	if _motion_effect_id != effect_id or _motion_paused:
		return
	var arrival_tolerance := _manual_velocity.length() / float(Engine.physics_ticks_per_second) + 0.1
	if position.distance_to(_motion_destination) > arrival_tolerance:
		_redirect_target(effect_id)
		return
	_stop_motion()
	motion_position = _motion_destination
	motion_position_changed.emit(effect_id, position)
	if _motion_effect_id != effect_id:
		return
	_motion_effect_id = -1
	motion_arrived.emit(effect_id)


func _redirect_target(effect_id: int) -> void:
	var distance := position.distance_to(_motion_destination)
	if distance >= _redirect_distance - 0.01:
		_finish_blocked(effect_id)
		return
	_redirect_distance = distance
	_arrival_pending = false
	_arrival_goal.collision_layer = 0
	_redirect_goal.collision_layer = 0
	var direction := (_motion_destination - position).normalized()
	_motion_velocity = direction * _manual_velocity.length()
	_manual_velocity = _motion_velocity
	_manual_detouring = false
	FieldActorState.begin_motion(_motion_actor, position, _motion_destination, _motion_action)
	motion_pose_changed.emit(effect_id)
	if _motion_effect_id != effect_id:
		return
	if _redirected:
		_place_arrival_goal(position, _motion_destination, _motion_velocity, _arrival_goal, _arrival_shape)
	else:
		_place_arrival_goal(position, _motion_destination, _motion_velocity, _redirect_goal, _redirect_shape)
	_redirected = not _redirected
	linear_velocity = _motion_velocity
	constant_force = _motion_velocity * mass * linear_damp


func _finish_blocked(effect_id: int) -> void:
	if _motion_effect_id != effect_id or _motion_paused:
		return
	_stop_motion()
	_commit_position(effect_id)
	if _motion_effect_id != effect_id:
		return
	_motion_effect_id = -1
	motion_blocked.emit(effect_id)


func _stop_motion() -> void:
	if _script_terrain_bypass_active:
		collision_mask = _script_original_collision_mask
		_script_original_collision_mask = 0
		_script_terrain_bypass_active = false
	freeze = true
	if _motion_tween != null:
		_motion_tween.kill()
		_motion_tween = null
	_motion_actor = {}
	constant_force = Vector2.ZERO
	linear_velocity = Vector2.ZERO
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, global_transform)
	_arrival_goal.collision_layer = 0
	_redirect_goal.collision_layer = 0
	_arrival_pending = false
	_manual_detouring = false
	_manual_stalled = false


func cancel_motion(effect_id: int, commit_position: bool = true) -> bool:
	if _motion_effect_id != effect_id:
		return false
	_stop_motion()
	if commit_position:
		_commit_position(effect_id)
	if _motion_effect_id != effect_id:
		return true
	_motion_effect_id = -1
	motion_cancelled.emit(effect_id)
	return true


func _commit_position(effect_id: int) -> void:
	if not position.is_equal_approx(_committed_position):
		_committed_position = position
		motion_position_changed.emit(effect_id, position)


func set_motion_paused(paused: bool) -> void:
	if _motion_paused == paused:
		return
	_motion_paused = paused
	if not has_active_motion():
		return
	if _uses_integer_motion():
		if _motion_tween != null:
			if paused:
				_motion_tween.pause()
			else:
				_motion_tween.play()
		elif not paused and _motion_targeted and position == _motion_destination:
			call_deferred("_finish_target", _motion_effect_id)
		return
	freeze = paused
	if not paused:
		linear_velocity = _motion_velocity


func has_active_motion() -> bool:
	return _motion_effect_id != -1


func active_motion_id() -> int:
	return _motion_effect_id


func committed_position() -> Vector2:
	return _committed_position


func nearby_actor_ids() -> Array[int]:
	var result: Array[int] = []
	for area: Area2D in _interaction_area.get_overlapping_areas():
		var actor := area.get_parent() as FieldActor
		if actor != null:
			result.append(actor._actor_id)
	return result


func interaction_ready() -> bool:
	return _interaction_ready
