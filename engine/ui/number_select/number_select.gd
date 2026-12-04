extends Control
## 数字输入／是非确认的只读视图，与数量框共用窗口、字体及确认键组件。
## 宿主提供数字、单位和输入阶段；正文交给通用窗口挂载，开合只由其 AnimationPlayer 推进。
## transition_finished 后宿主才恢复输入或提交，不能用显隐切换截断收窗。

signal transition_finished(opened: bool)

const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")

@onready var window: Control = $Window
@onready var amount: Control = $Body/Value
@onready var unit_label: Control = $Body/Unit
@onready var _prompt: Control = $Body/Prompt
@onready var _label: Control = $Body/Label
@onready var _value_box: Control = $Body/ValueBox
@onready var _yes: Control = $Body/Yes
@onready var _no: Control = $Body/No
@onready var _body: Control = $Body

var _opened := false
var _geometry: Dictionary = {}


func _ready() -> void:
	layout_geometry()
	window.set_content(_body)


func open_window() -> void:
	if _opened:
		return
	_opened = true
	show()
	window.open_window()


func close_window() -> void:
	if not _opened:
		return
	_opened = false
	window.close_window()


func is_active() -> bool:
	return _opened or window.is_transitioning()


func _on_transition_finished(opened: bool) -> void:
	if not opened:
		hide()
	transition_finished.emit(opened)


func layout_geometry() -> Dictionary:
	if not _geometry.is_empty():
		return _geometry
	var frame := WindowGeometry.box4_window_frame($Window.window_size)
	var origin := frame.position
	_geometry = {"panel": frame,
		"value": Rect2i(origin + Vector2i($Body/ValueBox.position), Vector2i($Body/ValueBox.size)),
		"yes": Rect2i(origin + Vector2i($Body/Yes.position), Vector2i($Body/Yes.size)),
		"no": Rect2i(origin + Vector2i($Body/No.position), Vector2i($Body/No.size))}
	return _geometry


func present(value: int, editing: bool, selected: int, prompt: String, label: String,
		unit: String, yes: String, no: String) -> void:
	_prompt.text = prompt
	_label.text = label
	amount.text = str(value)
	unit_label.text = unit
	_value_box.background_color = Color("#FF9200") if editing else Color("#808080")
	amount.color = Color.BLACK if editing else Color.WHITE
	_yes.present(yes, selected == 0, not editing)
	_no.present(no, selected == 1, not editing)
