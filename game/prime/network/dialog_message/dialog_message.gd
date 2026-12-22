extends Node2D
## Prime 模态与警告复用共用 Box2 确认框；状态机只请求相位，窗口播放器负责动画。

const ConfirmBox = preload("res://engine/ui/confirm_box/confirm_box.gd")
const ConfirmLayout = preload("res://engine/ui/confirm_layout/confirm_layout.gd")
const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")

@onready var _box: Control = $ConfirmBox

func _ready() -> void:
	_box.set_choice_mouse_enabled(false)


func presentation_phase() -> Vector2i:
	if not visible:
		return Vector2i.ZERO
	return _box.window.presentation_phase()


func finish_message(state: int) -> void:
	if not visible:
		return
	if state == WindowTransition.BoxPhase.CLOSING_BODY:
		_box.present_player_phase(state)
		return
	_box.present_player_phase(0)
	_box.hide()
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


func open_message(layout: Dictionary, state: int, single: bool, selected: int) -> void:
	show()
	var text: String = "\n".join(layout.lines)
	_box.width = layout.rect.size.x
	_box.present_dialog(text, ConfirmBox.Footer.OK if single else ConfirmBox.Footer.YES_NO, selected)
	_box.show()
	_box.present_player_phase(state)


func present_selection(selected: int) -> void:
	_box.set_selection(selected)
