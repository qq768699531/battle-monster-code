extends Node2D
## Prime 模态与警告复用共用 Box2 确认框；状态机只请求相位，窗口播放器负责动画。

const ConfirmLayout = preload("res://engine/ui/confirm_layout/confirm_layout.gd")
const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")

@onready var _box: Control = $ConfirmBox

var _content_key := ""


func _ready() -> void:
	_box.set_choice_mouse_enabled(false)


func presentation_phase() -> Vector2i:
	if not visible:
		return Vector2i.ZERO
	return _box.window.presentation_phase()


func dismiss() -> void:
	_box.window.present_player_phase(0)
	_box.hide()
	_content_key = ""
	hide()


func advance_transition(delta: float) -> void:
	_box.window.advance_transition(delta)


func text_width(width: int) -> int:
	return width - ConfirmLayout.WRAP_INSET


func measure(lines: Array, width: int) -> Dictionary:
	var size := ConfirmLayout.select_size(width, lines.size())
	var rect := WindowGeometry.box4_window_frame(size)
	return {"rect": rect, "lines": lines}


func button_rects(layout: Dictionary, _single: bool) -> Array[Rect2i]:
	return _box.choice_rects(layout.rect)


func present(layout: Dictionary, state: int, labels: Array, selected: int) -> void:
	var text := "\n".join(layout.lines)
	var single := labels.size() == 1
	var key := "%d:%s:%s" % [layout.rect.size.x, single, text]
	if key != _content_key:
		_content_key = key
		_box.width = layout.rect.size.x
		if single:
			_box.present_message(text)
		else:
			_box.present_select(text, selected)
	elif not single:
		_box.set_selection(selected)
	_box.show()
	_box.window.present_player_phase(state)
