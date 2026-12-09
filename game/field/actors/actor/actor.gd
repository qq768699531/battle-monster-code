class_name FieldActor
extends Node2D

signal motion_position_changed(effect_id: int, position: Vector2)
signal motion_arrived(effect_id: int)
signal motion_cancelled(effect_id: int)

const MOTION_CLOCK_ANIMATION: StringName = &"script_motion_clock"
# The scene-timed step cadence uses the native pixel offsets: 6 px for the hero, 4 px for NPCs.
const HERO_STEP_PIXELS := 6.0
const NPC_STEP_PIXELS := 4.0
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")

@onready var _motion_player: AnimationPlayer = $MotionPlayer

var _motion_step_length := 0.0
var _motion_effect_id := -1
var _motion_destination := Vector2.ZERO
var _committed_position := Vector2.ZERO
var _motion_paused := false


func configure(actor_id: int) -> void:
	_motion_step_length = NPC_STEP_PIXELS
	if actor_id == 0:
		_motion_step_length = HERO_STEP_PIXELS
	var motion_clock: Animation = _motion_player.get_animation(MOTION_CLOCK_ANIMATION)
	if motion_clock == null or motion_clock.get_track_count() != 1 or \
			motion_clock.track_get_type(0) != Animation.TYPE_METHOD:
		push_error("通用演员移动场景缺少步进时间轴。")
		return
	_committed_position = position


func start_motion(effect_id: int, actor: Dictionary, start: Vector2,
		destination: Vector2) -> bool:
	if effect_id < 0 or _motion_step_length <= 0.0:
		push_error("通用演员移动未绑定有效的移动轨道。")
		return false
	if _motion_effect_id >= 0:
		push_error("演员已有未结束的通用移动。")
		return false
	if not position.is_equal_approx(start):
		push_error("通用演员移动起点与当前视图位置不匹配。")
		return false
	FieldActorState.begin_script_motion(actor, start, destination)
	_motion_effect_id = effect_id
	_motion_destination = destination
	_committed_position = position
	if position.is_equal_approx(_motion_destination):
		call_deferred("_finish_zero_distance_motion", effect_id)
		return true
	_motion_player.play(MOTION_CLOCK_ANIMATION)
	if _motion_paused:
		_motion_player.pause()
	return true


func cancel_motion(effect_id: int) -> bool:
	if _motion_effect_id != effect_id:
		return false
	_motion_player.stop()
	position = _committed_position
	_motion_effect_id = -1
	motion_cancelled.emit(effect_id)
	return true


func set_motion_paused(paused: bool) -> void:
	_motion_paused = paused
	if not has_active_motion():
		return
	if paused:
		_motion_player.pause()
		return
	_motion_player.play(MOTION_CLOCK_ANIMATION)


func has_active_motion() -> bool:
	return _motion_effect_id >= 0


func active_motion_id() -> int:
	return _motion_effect_id


func committed_position() -> Vector2:
	return _committed_position


func _finish_motion() -> void:
	var effect_id := _motion_effect_id
	_motion_player.stop()
	_motion_effect_id = -1
	motion_arrived.emit(effect_id)


func _finish_zero_distance_motion(effect_id: int) -> void:
	if _motion_effect_id == effect_id:
		_finish_motion()


## AnimationPlayer 的方法轨在原生步进边界发出事件；此处只应用一个固定像素步。
func _on_motion_step() -> void:
	if _motion_effect_id < 0:
		return
	position = position.move_toward(_motion_destination, _motion_step_length)
	_committed_position = position
	var effect_id := _motion_effect_id
	motion_position_changed.emit(effect_id, position)
	if position.is_equal_approx(_motion_destination):
		_finish_motion()
