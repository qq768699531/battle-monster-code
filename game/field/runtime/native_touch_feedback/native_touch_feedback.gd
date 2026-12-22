extends CanvasLayer
## 触控按下反馈的环形容量与输入状态；每个触环由场景播放器驱动。

const LOGICAL_RECT := Rect2(0, 0, 400, 240)
const EFFECT_CAPACITY := 4
const EFFECT_SCENE = preload("res://game/field/runtime/touch_effect/touch_effect.tscn")

## 基准 50ms；Main 会按速度档位改写（120/100/80/60/50），退出时不再还原。
const DEFAULT_FRAME_INTERVAL_MS := int(FramePacing.NATIVE_FRAME_SECONDS * 1000.0)

var frame_interval_ms := DEFAULT_FRAME_INTERVAL_MS:
	set(value):
		frame_interval_ms = value
		for effect: Node2D in _effects:
			effect.set_interval(value)
var _effects: Array[Node2D] = []
var _touch_index := -1
## 没有触控落点时的哨兵值（屏幕坐标恒为正）。
const NO_POSITION := Vector2i(-1000, -1000)
var _last_position := NO_POSITION


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if not event.pressed or event.canceled:
			if event.index == _touch_index:
				_touch_index = -1
				_last_position = NO_POSITION
		elif _touch_index == -1:
			_touch_index = event.index
			_accept_position(event.position, false)
	elif event is InputEventScreenDrag:
		if event.index == _touch_index:
			_accept_position(event.position, true)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if event.pressed:
			_accept_position(event.position, false)
		else:
			_last_position = NO_POSITION
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			_accept_position(event.position, true)


func _accept_position(viewport_position: Vector2, dragging: bool) -> void:
	var point := Vector2i(transform.affine_inverse() * viewport_position)
	if dragging and absi(point.x - _last_position.x) <= 7 and \
			absi(point.y - _last_position.y) <= 7:
		return
	_last_position = point
	if not LOGICAL_RECT.has_point(Vector2(point)):
		return
	for effect: Node2D in _effects:
		effect.stop_effect()
	var effect: Node2D
	if _effects.size() == EFFECT_CAPACITY:
		effect = _effects.pop_front()
	else:
		effect = EFFECT_SCENE.instantiate()
		$Effects.add_child(effect)
		effect.finished.connect(_clear_effects)
	effect.position = Vector2(point)
	_effects.append(effect)
	effect.start(frame_interval_ms)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touch_index = -1
		_last_position = NO_POSITION
		_clear_effects()


## 拖动中只有最新的触环在播放。它结束时一并释放已停播的触环。
func _clear_effects() -> void:
	for effect: Node2D in _effects:
		effect.finished.disconnect(_clear_effects)
		effect.hide()
		effect.queue_free()
	_effects.clear()
