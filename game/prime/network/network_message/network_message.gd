extends Node2D
## 网络入口失败使用共用确认框；页面播放器是开窗相位的唯一时钟。

const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")

@onready var _box: Control = $ConfirmBox
var _message := ""


func _ready() -> void:
	_box.set_choice_mouse_enabled(false)


func presentation_window() -> Control:
	return _box.window


func okay_rect() -> Rect2i:
	return _box.choice_rects(WindowGeometry.box4_window_frame(_box.window_size))[0]


func present(paint: Dictionary) -> void:
	visible = int(paint.get("scene", -1)) == C.NETWORK and \
		paint.get("network_result", {}).get("entry_error", false)
	if not visible:
		_box.window.present_player_phase(0)
		_box.hide()
		_message = ""
		return
	var message: String = str(paint.network_result.get("payload", {}).get("message", ""))
	if message.is_empty():
		message = "网络连接失败。"
	if message != _message:
		_message = message
		_box.present_message(message)
	_box.show()
	_box.window.present_player_phase(int(paint.window_state))
