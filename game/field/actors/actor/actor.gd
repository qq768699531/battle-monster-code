class_name FieldActor
extends RigidBody2D

## Shared motion owner for manual input, ambient NPC movement and story targets.
## The physics engine advances the body; an Area marks targeted arrival. Only the
## arrival boundary calibrates the body to the requested endpoint. Contacts can
## slide natively; a missed arrival plane redirects only while making progress.
## The 14px body leaves 1px clearance in 16px cells; ray CCD avoids shape CCD's
## spurious corner contacts during the map 51 scripted walk.
signal motion_position_changed(effect_id: int, position: Vector2)
signal motion_arrived(effect_id: int)
signal motion_cancelled(effect_id: int)
signal motion_blocked(effect_id: int)
signal motion_pose_changed(effect_id: int)

const HERO_DEFAULT_SPEED := 120.0
const NPC_DEFAULT_SPEED := 80.0
const ARRIVAL_LAYER := 4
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
var _motion_targeted := false
var _motion_paused := false
var _arrival_pending := false
var _collision_pending := false
var _redirected := false
var _redirect_distance := INF
var _committed_position := Vector2.ZERO
var _interaction_ready := false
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
	_motion_destination = destination
	_arrival_pending = false
	_collision_pending = false
	_redirected = false
	_redirect_distance = INF
	if targeted and direction.is_zero_approx():
		call_deferred("_finish_target", effect_id)
		return true
	var velocity := direction.normalized() * speed
	_motion_velocity = velocity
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


func _physics_process(_delta: float) -> void:
	if not _interaction_ready:
		call_deferred("_mark_interaction_ready")
	if _motion_effect_id == -1 or _motion_paused:
		return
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
	if not _motion_targeted or _motion_effect_id == -1 or _motion_paused:
		return
	if not is_zero_approx(_motion_velocity.x) and not is_zero_approx(_motion_velocity.y) \
			and linear_velocity.length() > 0.1:
		return
	_collision_pending = true
	call_deferred("_finish_blocked", _motion_effect_id)


func _finish_target(effect_id: int) -> void:
	if _motion_effect_id != effect_id or _motion_paused or _collision_pending:
		return
	var arrival_tolerance := _motion_velocity.length() / float(Engine.physics_ticks_per_second) + 0.1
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
	_motion_velocity = direction * _motion_velocity.length()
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
	freeze = true
	_motion_actor = {}
	constant_force = Vector2.ZERO
	linear_velocity = Vector2.ZERO
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, global_transform)
	_arrival_goal.collision_layer = 0
	_redirect_goal.collision_layer = 0
	_arrival_pending = false
	_collision_pending = false


func cancel_motion(effect_id: int) -> bool:
	if _motion_effect_id != effect_id:
		return false
	_stop_motion()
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
