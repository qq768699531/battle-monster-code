class_name FieldActor
extends Node2D

## Shared motion owner for manual input, ambient NPC movement, and story targets.
## MotionPlayer owns each segment's timing; FieldRuntime supplies endpoints and collision policy.
signal motion_position_changed(effect_id: int, position: Vector2)
signal motion_arrived(effect_id: int)
signal motion_cancelled(effect_id: int)
signal motion_blocked(effect_id: int)
signal motion_pose_changed(effect_id: int)

const MOTION_LIBRARY_NAME: StringName = &"field_motion"
const MOTION_TEMPLATE_NAME: StringName = &"motion_segment_template"
const MOTION_ANIMATION_NAME: StringName = &"motion_segment"
const HERO_STEP_PIXELS := 6.0
const NPC_STEP_PIXELS := 4.0
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")

@onready var _motion_player: AnimationPlayer = $MotionPlayer

var _motion_animation: Animation
var _motion_step_length := 0.0
var _motion_effect_id := -1
var _motion_actor: Dictionary = {}
var _motion_destination := Vector2.ZERO
var _motion_direction := Vector2.ZERO
var _motion_speed_scale := 1.0
var _motion_action := FieldActorState.Action.SCRIPT_WALK
var _motion_targeted := false
var _motion_segment_resolver: Callable
var _motion_paused := false
var _committed_position := Vector2.ZERO
var motion_position: Vector2:
	set(value):
		motion_position = value
		position = value
		_committed_position = value
		if _motion_effect_id != -1:
			motion_position_changed.emit(_motion_effect_id, value)


func configure(actor_id: int) -> void:
	_motion_step_length = NPC_STEP_PIXELS
	if actor_id == 0:
		_motion_step_length = HERO_STEP_PIXELS
	var template: Animation = _motion_player.get_animation(MOTION_TEMPLATE_NAME)
	if template == null or not _is_valid_motion_template(template):
		push_error("通用演员移动场景缺少端点插值时间轴。")
		_motion_step_length = 0.0
		return
	_motion_animation = template.duplicate() as Animation
	var library := AnimationLibrary.new()
	if library.add_animation(MOTION_ANIMATION_NAME, _motion_animation) != OK:
		push_error("无法注册通用演员移动时间轴。")
		_motion_step_length = 0.0
		return
	if _motion_player.add_animation_library(MOTION_LIBRARY_NAME, library) != OK:
		push_error("无法绑定通用演员移动时间轴。")
		_motion_step_length = 0.0
		return
	_committed_position = position


func start_motion(effect_id: int, actor: Dictionary, start: Vector2,
		destination: Vector2, speed_scale: float = 1.0,
		action: int = FieldActorState.Action.SCRIPT_WALK,
		segment_resolver: Callable = Callable()) -> bool:
	return _begin_motion(effect_id, actor, start, destination, Vector2.ZERO, true,
		speed_scale, action, segment_resolver)


func start_continuous_motion(effect_id: int, actor: Dictionary, start: Vector2,
		direction: Vector2, speed_scale: float, action: int,
		segment_resolver: Callable = Callable()) -> bool:
	if direction.is_zero_approx():
		push_error("连续演员移动需要非零方向。")
		return false
	return _begin_motion(effect_id, actor, start, Vector2.ZERO, direction.normalized(), false,
		speed_scale, action, segment_resolver)


func _begin_motion(effect_id: int, actor: Dictionary, start: Vector2, destination: Vector2,
		direction: Vector2, targeted: bool, speed_scale: float, action: int,
		segment_resolver: Callable) -> bool:
	if effect_id == -1 or _motion_step_length <= 0.0 or _motion_animation == null:
		push_error("通用演员移动未绑定有效的端点时间轴。")
		return false
	if _motion_effect_id != -1:
		push_error("演员已有未结束的通用移动。")
		return false
	if not is_finite(speed_scale) or speed_scale <= 0.0:
		push_error("通用演员移动速度倍率无效。")
		return false
	if not position.is_equal_approx(start):
		push_error("通用演员移动起点与当前视图位置不匹配。")
		return false
	_motion_effect_id = effect_id
	_motion_actor = actor
	_motion_destination = destination
	_motion_direction = direction
	_motion_targeted = targeted
	_motion_speed_scale = speed_scale
	_motion_action = action
	_motion_segment_resolver = segment_resolver
	if targeted and position.is_equal_approx(destination):
		call_deferred("_finish_zero_distance_motion", effect_id)
		return true
	_start_next_segment()
	return true


func _start_next_segment() -> bool:
	var segment_start := position
	var segment_end := segment_start + _motion_direction * _motion_step_length
	if _motion_targeted:
		segment_end = segment_start.move_toward(_motion_destination, _motion_step_length)
	if _motion_segment_resolver.is_valid():
		var resolved: Variant = _motion_segment_resolver.call(segment_start, segment_end)
		if not resolved is Vector2:
			push_error("通用演员移动策略没有返回 Vector2 终点。")
			_stop_blocked_motion()
			return false
		segment_end = resolved
	if segment_start.is_equal_approx(segment_end):
		_stop_blocked_motion()
		return false
	FieldActorState.begin_motion(_motion_actor, segment_start, segment_end, _motion_action)
	motion_pose_changed.emit(_motion_effect_id)
	_motion_player.stop(true)
	_motion_animation.track_set_key_value(0, 0, segment_start)
	_motion_animation.track_set_key_value(0, 1, segment_end)
	_motion_player.speed_scale = _motion_speed_scale
	_motion_player.play(_motion_animation_path())
	if _motion_paused:
		_motion_player.pause()
	return true


func cancel_motion(effect_id: int) -> bool:
	if _motion_effect_id != effect_id:
		return false
	_motion_effect_id = -1
	_motion_segment_resolver = Callable()
	_motion_player.stop(true)
	motion_cancelled.emit(effect_id)
	return true


func set_motion_paused(paused: bool) -> void:
	_motion_paused = paused
	if not has_active_motion():
		return
	if paused:
		_motion_player.pause()
		return
	_motion_player.play()


func has_active_motion() -> bool:
	return _motion_effect_id != -1


func active_motion_id() -> int:
	return _motion_effect_id


func committed_position() -> Vector2:
	return _committed_position


func _is_valid_motion_template(animation: Animation) -> bool:
	if animation.get_track_count() != 1:
		return false
	if animation.track_get_type(0) != Animation.TYPE_VALUE:
		return false
	if animation.track_get_path(0) != NodePath(".:motion_position"):
		return false
	if animation.track_get_key_count(0) != 2:
		return false
	return animation.step > 0.0 and animation.length > 0.0


func _motion_animation_path() -> StringName:
	return StringName("%s/%s" % [MOTION_LIBRARY_NAME, MOTION_ANIMATION_NAME])


func _on_motion_animation_finished(animation_name: StringName) -> void:
	if animation_name != _motion_animation_path() or _motion_effect_id == -1:
		return
	if _motion_targeted and position.is_equal_approx(_motion_destination):
		_finish_motion()
		return
	_start_next_segment()


func _finish_motion() -> void:
	var effect_id := _motion_effect_id
	_motion_effect_id = -1
	_motion_segment_resolver = Callable()
	motion_arrived.emit(effect_id)


func _finish_zero_distance_motion(effect_id: int) -> void:
	if _motion_effect_id == effect_id:
		_finish_motion()


func _stop_blocked_motion() -> void:
	var effect_id := _motion_effect_id
	_motion_effect_id = -1
	_motion_segment_resolver = Callable()
	_motion_player.stop(true)
	motion_blocked.emit(effect_id)
