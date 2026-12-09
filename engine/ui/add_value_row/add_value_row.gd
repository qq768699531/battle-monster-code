extends Control
## Shared add row: caption, value/caret and plus icon. Optional native text input keeps keyboard support.

signal focus_entered_input
signal value_changed(value: String)
signal value_submitted(value: String)

@onready var _frame: Control = $Frame
@onready var _caption: Control = $Caption
@onready var _value: Control = $Value
@onready var _caret: Control = $Caret
@onready var input_field: LineEdit = $Input


func set_caption(text: String) -> void:
	_caption.text = text


func value_text() -> String:
	return _value.text


func layout_geometry() -> Dictionary:
	var value: Control = $Value
	var plus: Control = $Plus
	return {"value": Rect2(position + value.position, value.size),
		"plus": Rect2(position + plus.position, plus.size)}


func present(value: String, active: bool, keyboard := false, interactive := true,
		editing := true) -> void:
	if active and editing:
		_frame.border_color = Color("#ff9200")
	elif active:
		_frame.border_color = Color("#06cae9")
	else:
		_frame.border_color = Color("#196485")
	_value.visible = not (keyboard and active)
	_value.text = value
	_caret.visible = active and editing and not keyboard
	input_field.visible = keyboard and active
	if interactive:
		input_field.mouse_filter = Control.MOUSE_FILTER_STOP
	else:
		input_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	input_field.editable = interactive
	if input_field.text != value:
		input_field.text = value
	if keyboard and active and interactive and not input_field.has_focus():
		input_field.grab_focus()
	elif (not active or not interactive) and input_field.has_focus():
		input_field.release_focus()


func _on_focus_entered() -> void:
	focus_entered_input.emit()


func _on_text_changed(value: String) -> void:
	value_changed.emit(value)


func _on_text_submitted(value: String) -> void:
	value_submitted.emit(value)
