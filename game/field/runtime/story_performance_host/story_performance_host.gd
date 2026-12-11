class_name StoryPerformanceHost
extends Node2D

## Shared story timeline host: AnimationPlayer owns timing and event-wait boundaries; method
## tracks bind fade, visibility, and completion while CameraLane supplies camera motion.
## Fade alpha belongs to a linear value track. Covered markers run at opacity one before
## completion releases the story gate; completed fade-ins retain cover for following records.
signal actor_visibility_changed(effect_id: int, actor_id: int, visible: bool)
signal fade_changed(effect_id: int, color: int, alpha: float)
signal screen_covered(effect_id: int, color: int)
signal cover_changed(effect_id: int, color: int, enabled: bool)
signal shake_changed(effect_id: int, offset: Vector2)
signal segment_finished(effect_id: int)

@onready var _animation_player: AnimationPlayer = $AnimationPlayer
@onready var _camera_lane: Node2D = $CameraLane

var _active_effect_id := -1
var _active_data: Dictionary = {}
var _pending_finish_ids: Dictionary = {}
var _covered_notified := false
var _retained_cover_id := -1
var _retained_wait_cover_id: int = -1
var fade_alpha := 0.0:
	set(value):
		fade_alpha = value
		if _active_effect_id >= 0:
			fade_changed.emit(_active_effect_id, int(_active_data.get("color", 0)), value)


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
	# Stop may restore the previous clip's captured property values. Do this before
	# binding the new effect so those resets cannot repaint a following wait.
	_animation_player.stop()
	_active_effect_id = effect_id
	_active_data = data.duplicate(true)
	_covered_notified = false
	_begin_timeline()
	_animation_player.play(animation)
	_animation_player.advance(0.0)
	return true


func cancel_segment(effect_id: int) -> bool:
	if _pending_finish_ids.has(effect_id):
		_pending_finish_ids.erase(effect_id)
		release_completed_cover(effect_id)
		return true
	if _active_effect_id != effect_id:
		return false
	_animation_player.stop()
	_clear_timeline(effect_id, true)
	_active_effect_id = -1
	_active_data.clear()
	return true


func set_active(active: bool) -> void:
	_animation_player.active = active


## The caller releases a completed cover only after applying following story records.
## A following fade/flash takes ownership instead, keeping paired transitions covered.
func release_completed_cover(effect_id: int) -> void:
	if _retained_wait_cover_id == effect_id:
		_retained_wait_cover_id = -1
		cover_changed.emit(effect_id, 0, false)
	if _retained_cover_id != effect_id:
		return
	_retained_cover_id = -1
	fade_alpha = 0.0
	fade_changed.emit(effect_id, 0, 0.0)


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


func notify_screen_covered() -> void:
	if _active_effect_id < 0 or _covered_notified:
		return
	# Method/value tracks may be evaluated in either order at the same timestamp.
	fade_alpha = 1.0
	_covered_notified = true
	screen_covered.emit(_active_effect_id, int(_active_data.get("color", 0)))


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
			_retained_cover_id = -1
			fade_alpha = float(_active_data.get("start_alpha", 0.0))
			if _retained_wait_cover_id >= 0:
				cover_changed.emit(_retained_wait_cover_id, color, false)
				_retained_wait_cover_id = -1
		"wait":
			var cover_enabled := bool(_active_data.get("cover_enabled", false))
			if cover_enabled:
				_retained_wait_cover_id = -1
				cover_changed.emit(_active_effect_id, color, true)
		"shake":
			shake_changed.emit(_active_effect_id, Vector2.ZERO)


func _clear_timeline(effect_id: int, cancelled: bool = false) -> void:
	var color := int(_active_data.get("color", 0))
	match _active_data.get("kind", ""):
		"fade", "flash":
			var final_alpha := float(_active_data.get("final_alpha", 0.0))
			if cancelled:
				final_alpha = 0.0
			fade_alpha = final_alpha
			if final_alpha >= 1.0:
				_retained_cover_id = effect_id
		"wait":
			if bool(_active_data.get("cover_enabled", false)):
				if cancelled:
					cover_changed.emit(effect_id, color, false)
				else:
					_retained_wait_cover_id = effect_id
		"shake":
			shake_changed.emit(effect_id, Vector2.ZERO)


func _emit_actor_visibility(effect_id: int, actor_id: int, visible: bool) -> void:
	if not _owns_callback(effect_id):
		return
	actor_visibility_changed.emit(effect_id, actor_id, visible)


func _emit_fade(effect_id: int, color: int, alpha: float) -> void:
	if not _owns_callback(effect_id):
		return
	fade_changed.emit(effect_id, color, alpha)


func _emit_shake(effect_id: int, offset: Vector2) -> void:
	if not _owns_callback(effect_id):
		return
	shake_changed.emit(effect_id, offset)


func _owns_callback(effect_id: int) -> bool:
	return _active_effect_id == effect_id or _pending_finish_ids.has(effect_id)


func _emit_segment_finished(effect_id: int) -> void:
	if not _pending_finish_ids.has(effect_id):
		return
	_pending_finish_ids.erase(effect_id)
	segment_finished.emit(effect_id)
