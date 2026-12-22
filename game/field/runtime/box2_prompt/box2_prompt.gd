extends Control
## 存档与捕获结果沿用原有两种消息编号。布局、输入、开合和换窗队列交给标准确认框。

signal confirmed
signal transition_finished(opened: bool)

const ConfirmBox = preload("res://engine/ui/confirm_box/confirm_box.gd")
const ConfirmLayout = preload("res://engine/ui/confirm_layout/confirm_layout.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")

enum Form { MESSAGE, OK }

@export var width := 160
@export_range(0.1, 10.0, 0.1) var transition_speed := 1.0

@onready var _box: ConfirmBox = $ConfirmBox
var window: Control:
	get: return _box.window


func _enter_tree() -> void:
	# WindowFrame 在自己的 _ready 中把速度交给播放器。
	$ConfirmBox/WindowFrame.transition_speed = transition_speed


func _ready() -> void:
	_box.confirmed.connect(confirmed.emit)
	_box.transition_finished.connect(transition_finished.emit)
	visibility_changed.connect(_sync_visibility)
	present("", Form.MESSAGE)


func _sync_visibility() -> void:
	if not visible:
		_box.hide()


func open_window() -> void:
	show()
	_box.open_window()


func close_window() -> void:
	_box.close_window()


func is_transitioning() -> bool:
	return _box.is_transitioning()


func is_replacing() -> bool:
	return _box.is_replacing()


func present(text: String, mode: Form) -> void:
	_present(text, mode, width)


## 存档失败提示按可见文字宽度撑开，宽度只随本次消息入队，不影响下一条。
func present_fitted(text: String, mode: Form) -> void:
	var measured := TextLayout.single_line_width(UI_THEME.default_font, TextLayout.plain_text(text),
		UI_THEME.default_font_size)
	_present(text, mode, clampi(ceili(measured) + ConfirmLayout.WRAP_INSET,
		width, ConfirmLayout.FIT_MAX_WIDTH))


func _present(text: String, mode: Form, box_width: int) -> void:
	_box.width = box_width
	if mode == Form.MESSAGE:
		_box.present_status(text)
	else:
		_box.present_message(text)


func body_text() -> String:
	return _box.body_text()


func form() -> Form:
	return Form.OK if _box.form() == ConfirmBox.Form.OK else Form.MESSAGE


func confirm_visible() -> bool:
	return form() == Form.OK
