class_name FieldActor
extends RigidBody2D

## Shared motion owner for manual input, ambient NPC movement and story targets.
## The physics engine advances the body; an Area marks targeted arrival. Only the
## arrival boundary calibrates the body to the requested endpoint. Continuous
## input changes update an active body without freezing or restarting it. Contacts can
## slide natively. Manual input and NPC wandering retry their
## requested direction each physics update; when
## blocked, offsets 1..31px assist local entrance alignment (up/down or left/right).
## A side step uses only this update's budget, with no persistent goal or path search.
## Actual forward velocity detects corner contacts missed by the inset probe.
## Godot owns displacement, animation and rendering; there is no second clock.
## Only the explicit story-walk action bypasses terrain; its original collision mask
## is restored whenever that motion stops.
## The body uses the original 16px footprint; solver contacts still differ from
## the original integer rectangle checks. Ray CCD avoids spurious corner contacts
## during the map 51 scripted walk.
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
const TERRAIN_CLEARANCE := 1.0
## Treat solver residuals below 1% of requested speed as stationary.
const STOP_SPEED_RATIO_SQUARED := 0.0001
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")

@onready var _interaction_area: Area2D = $InteractionArea
@onready var _body_shape: CollisionShape2D = $CollisionShape2D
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
var _arrival_pending := false
var _collision_pending := false
var _redirected := false
var _redirect_distance := INF
var _committed_position := Vector2.ZERO
var _interaction_ready := false
var _manual_probe_shape: RectangleShape2D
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
	_manual_probe_shape = (_body_shape.shape as RectangleShape2D).duplicate() as RectangleShape2D
	_manual_probe_shape.size -= Vector2.ONE * TERRAIN_CLEARANCE
	_committed_position = position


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
	_commit_position(effect_id)
	if _motion_effect_id != effect_id:
		return false
	var velocity: Vector2 = direction.normalized() * speed
	_manual_velocity = velocity
	_motion_action = action
	FieldActorState.begin_motion(_motion_actor, position, position + direction, action)
	motion_pose_changed.emit(effect_id)
	if _motion_effect_id != effect_id:
		return false
	return true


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
	_collision_pending = false
	_redirected = false
	_redirect_distance = INF
	_manual_detouring = false
	if targeted and direction.is_zero_approx():
		call_deferred("_finish_target", effect_id)
		return true
	var velocity := direction.normalized() * speed
	_motion_velocity = velocity
	_manual_velocity = velocity
	FieldActorState.begin_motion(actor, start, start + direction, action)
	motion_pose_changed.emit(effect_id)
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


func _physics_process(delta: float) -> void:
	if not _interaction_ready:
		call_deferred("_mark_interaction_ready")
	if _motion_effect_id == -1 or _motion_paused:
		return
	_manual_stalled = not _motion_targeted and \
		not get_colliding_bodies().is_empty() and \
		(position.is_equal_approx(_committed_position) or \
		linear_velocity.length_squared() <= _motion_velocity.length_squared() * STOP_SPEED_RATIO_SQUARED)
	if not _motion_targeted or _motion_action == FieldActorState.Action.WANDER:
		_update_manual_motion(delta)
	if not position.is_equal_approx(_committed_position):
		_committed_position = position
		motion_position_changed.emit(_motion_effect_id, position)


func _mark_interaction_ready() -> void:
	_interaction_ready = true


func _on_arrival_area_entered(area: Area2D) -> void:
	if area != _arrival_goal and area != _redirect_goal:
		return
	if not _motion_targeted or _motion_effect_id == -1:
		return
	if _motion_paused or _arrival_pending:
		return
	_arrival_pending = true
	call_deferred("_finish_target", _motion_effect_id)


func _on_terrain_shape_entered(_rid: RID, _body: Node, _body_shape: int,
		_local_shape: int) -> void:
	if _motion_effect_id == -1 or _motion_paused:
		return
	if not _motion_targeted or _motion_action == FieldActorState.Action.WANDER:
		return
	if not is_zero_approx(_motion_velocity.x) and not is_zero_approx(_motion_velocity.y) \
			and linear_velocity.length() > 0.1:
		return
	_collision_pending = true
	call_deferred("_finish_blocked", _motion_effect_id)


func _update_manual_motion(delta: float) -> void:
	var previous_velocity: Vector2 = _motion_velocity
	var forward_stalled: bool = not _manual_detouring and \
		previous_velocity.normalized().is_equal_approx(_manual_velocity.normalized()) and \
		_manual_forward_stalled()
	_manual_detouring = false
	_motion_velocity = _manual_velocity
	if forward_stalled or not _manual_forward_clear(_manual_velocity.normalized()):
		_choose_manual_side_step(delta)
	if _motion_targeted and forward_stalled and not _manual_detouring:
		_finish_blocked(_motion_effect_id)
		return
	linear_velocity = _motion_velocity
	constant_force = _motion_velocity * mass * linear_damp
	if not previous_velocity.normalized().is_equal_approx(_motion_velocity.normalized()):
		motion_pose_changed.emit(_motion_effect_id)


func _manual_forward_stalled() -> bool:
	if get_colliding_bodies().is_empty():
		return false
	var forward_speed: float = linear_velocity.dot(_manual_velocity.normalized())
	return forward_speed <= 0.0 or \
		forward_speed * forward_speed <= _manual_velocity.length_squared() * STOP_SPEED_RATIO_SQUARED


func _choose_manual_side_step(delta: float) -> void:
	var forward: Vector2 = _manual_velocity.normalized()
	var sides: Array[Vector2] = [Vector2.UP, Vector2.DOWN]
	if absf(forward.x) < absf(forward.y):
		sides = [Vector2.LEFT, Vector2.RIGHT]
	for distance: int in range(1, MANUAL_SIDE_SCAN):
		for side: Vector2 in sides:
			if _manual_detour_clear(side, float(distance), forward):
				_manual_detouring = true
				_motion_velocity = side * minf(_manual_velocity.length(), float(distance) / delta)
				return


func _manual_forward_clear(forward: Vector2) -> bool:
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = _manual_probe_shape
	query.transform = _body_shape.global_transform
	query.collision_mask = TERRAIN_LAYER
	query.exclude = [get_rid()]
	query.motion = global_transform.basis_xform(forward)
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	return space.cast_motion(query)[0] >= 1.0


func _manual_detour_clear(side: Vector2, distance: float, forward: Vector2) -> bool:
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = _manual_probe_shape
	query.transform = _body_shape.global_transform
	query.collision_mask = TERRAIN_LAYER
	query.exclude = [get_rid()]
	query.motion = global_transform.basis_xform(side * distance)
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space.cast_motion(query)[0] < 1.0:
		return false
	query.transform.origin += query.motion
	query.motion = Vector2.ZERO
	if not space.intersect_shape(query, 1).is_empty():
		return false
	query.motion = global_transform.basis_xform(forward)
	return space.cast_motion(query)[0] >= 1.0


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
	if _motion_effect_id != effect_id or _motion_paused or _collision_pending:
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
	_motion_actor = {}
	constant_force = Vector2.ZERO
	linear_velocity = Vector2.ZERO
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, global_transform)
	_arrival_goal.collision_layer = 0
	_redirect_goal.collision_layer = 0
	_arrival_pending = false
	_collision_pending = false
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
