class_name StoryPerformanceHost
extends Node2D

## Shared story timeline host: AnimationPlayer owns timing and event-wait boundaries; method
## tracks bind fade, visibility, and completion while CameraLane supplies camera motion.
signal actor_visibility_changed(effect_id: int, actor_id: int, visible: bool)
signal fade_changed(effect_id: int, color: int, alpha: float)
signal cover_changed(effect_id: int, color: int, enabled: bool)
signal shake_changed(effect_id: int, offset: Vector2)
signal segment_finished(effect_id: int)

@onready var _animation_player: AnimationPlayer = $AnimationPlayer
@onready var _camera_lane: Node2D = $CameraLane

var _active_effect_id := -1
var _active_data: Dictionary = {}
var _pending_finish_ids: Dictionary = {}


func play_segment(animation: StringName, effect_id: int, data: Dictionary = {}) -> bool:
	if not _animation_player.has_animation(animation):
		push_error("剧情时间轴不存在：%s" % animation)
		return false
	if effect_id < 0:
		push_error("剧情时间轴缺少效果编号。")
		return false
	if _active_effect_id >= 0 or _animation_player.is_playing():
		push_error("剧情时间轴仍有未完成的片段。")
		return false
	_active_effect_id = effect_id
	_active_data = data.duplicate(true)
	_begin_timeline()
	_animation_player.play(animation)
	return true


func cancel_segment(effect_id: int) -> bool:
	if _pending_finish_ids.has(effect_id):
		_pending_finish_ids.erase(effect_id)
		return true
	if _active_effect_id != effect_id:
		return false
	_animation_player.stop()
	_clear_timeline(effect_id)
	_active_effect_id = -1
	_active_data.clear()
	return true


func set_active(active: bool) -> void:
	_animation_player.active = active


func camera_offset() -> Vector2:
	return _camera_lane.position


func notify_actor_visibility(actor_id: int, visible: bool) -> void:
	if _active_effect_id < 0:
		push_error("演员可见性轨道未绑定剧情时间轴。")
		return
	call_deferred("_emit_actor_visibility", _active_effect_id, actor_id, visible)


func notify_fade(alpha: float) -> void:
	if _active_effect_id < 0:
		push_error("剧情淡入淡出轨道未绑定剧情时间轴。")
		return
	call_deferred("_emit_fade", _active_effect_id, int(_active_data.get("color", 0)), alpha)


func notify_shake(offset: Vector2) -> void:
	if _active_effect_id < 0:
		push_error("剧情震屏轨道未绑定剧情时间轴。")
		return
	var amplitude := float(_active_data.get("amplitude", 0.0))
	call_deferred("_emit_shake", _active_effect_id, offset * amplitude)


func _on_animation_finished(_animation: StringName) -> void:
	var effect_id := _active_effect_id
	if effect_id < 0:
		return
	_clear_timeline(effect_id)
	_active_effect_id = -1
	_active_data.clear()
	_pending_finish_ids[effect_id] = true
	call_deferred("_emit_segment_finished", effect_id)


func _begin_timeline() -> void:
	var color := int(_active_data.get("color", 0))
	match _active_data.get("kind", ""):
		"fade", "flash":
			fade_changed.emit(_active_effect_id, color, float(_active_data.get("start_alpha", 0.0)))
		"wait":
			var cover_enabled := bool(_active_data.get("cover_enabled", false))
			if cover_enabled:
				cover_changed.emit(_active_effect_id, color, true)
		"shake":
			shake_changed.emit(_active_effect_id, Vector2.ZERO)


func _clear_timeline(effect_id: int) -> void:
	var color := int(_active_data.get("color", 0))
	match _active_data.get("kind", ""):
		"fade", "flash":
			fade_changed.emit(effect_id, color, float(_active_data.get("final_alpha", 0.0)))
		"wait":
			if bool(_active_data.get("cover_enabled", false)):
				cover_changed.emit(effect_id, color, false)
		"shake":
			shake_changed.emit(effect_id, Vector2.ZERO)


func _emit_actor_visibility(effect_id: int, actor_id: int, visible: bool) -> void:
	actor_visibility_changed.emit(effect_id, actor_id, visible)


func _emit_fade(effect_id: int, color: int, alpha: float) -> void:
	fade_changed.emit(effect_id, color, alpha)


func _emit_shake(effect_id: int, offset: Vector2) -> void:
	shake_changed.emit(effect_id, offset)


func _emit_segment_finished(effect_id: int) -> void:
	if not _pending_finish_ids.has(effect_id):
		return
	_pending_finish_ids.erase(effect_id)
	segment_finished.emit(effect_id)
