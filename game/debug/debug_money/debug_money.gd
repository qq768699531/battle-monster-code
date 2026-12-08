extends Control
## 组合通用数字窗与数字键盘；金额仅在收窗动画结束后提交。

signal decided(amount: int)
signal cancelled
signal editing_changed(editing: bool)

const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")

enum Mode { EDIT, CONFIRM, CLOSING }
const PAD_BACK := 9
const PAD_ZERO := 10
const PAD_OK := 11

@onready var dialog: Control = $Dialog
@onready var _pad: Node2D = $NumberPad

var _assets: Node
var _maximum := 1
var _value := 0
var _cursor := 0
var _selected := 0
var _mode := Mode.EDIT
var _submit := false
var _direct_input := false


func _ready() -> void:
	dialog.transition_finished.connect(_transition_finished)
	dialog.choice_pressed.connect(_choice_pressed)
	dialog.value_pressed.connect(_edit)
	_pad.digit_pressed.connect(_digit)


func open_dialog(assets: Node, maximum: int) -> void:
	_assets = assets
	_maximum = maximum
	_value = 0
	_cursor = 0
	_selected = 0
	_mode = Mode.EDIT
	_submit = false
	_direct_input = false
	editing_changed.emit(true)
	show()
	_render()
	dialog.open_window()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _mode != Mode.EDIT or dialog.window.is_transitioning() \
			or not event.is_pressed():
		return
	var digit := NumberPad.digit_of(event)
	if digit >= 0:
		_digit(digit)
		get_viewport().set_input_as_handled()


func handle_key(key: String) -> bool:
	if dialog.window.is_transitioning() or _mode == Mode.CLOSING:
		return true
	if _mode == Mode.EDIT:
		if not _handle_edit_key(key):
			return false
	else:
		match key:
			"ArrowUp", "ArrowDown":
				_edit()
			"ArrowLeft", "ArrowRight":
				_selected = 1 - _selected
			"Enter", "Space":
				_finish(_selected == 0)
			"Escape", "Backspace":
				_finish(false)
			_:
				return false
	_render()
	return true


func _handle_edit_key(key: String) -> bool:
	var directions := {"ArrowUp": NumberPad.Key.UP, "ArrowDown": NumberPad.Key.DOWN,
		"ArrowLeft": NumberPad.Key.LEFT, "ArrowRight": NumberPad.Key.RIGHT}
	if directions.has(key):
		_cursor = NumberPad.move(_cursor, directions[key])
		_direct_input = false
	elif key in ["Enter", "Space"]:
		if _direct_input or _cursor == PAD_OK:
			_confirm()
		elif _cursor == PAD_BACK:
			_back()
		else:
			var digit := _cursor + 1
			if _cursor == PAD_ZERO:
				digit = 0
			_digit(digit)
			_direct_input = false
	elif key in ["Escape", "Backspace"]:
		_back()
	else:
		return false
	return true


func _digit(digit: int) -> void:
	if _mode != Mode.EDIT or dialog.window.is_transitioning():
		return
	_value = mini(_value * 10 + digit, _maximum)
	_direct_input = true
	_render()


func _back() -> void:
	if _value > 0:
		_value = int(_value / 10)
	else:
		_finish(false)


func _confirm() -> void:
	if _value <= 0:
		return
	_mode = Mode.CONFIRM
	_selected = 0
	editing_changed.emit(false)


func _edit() -> void:
	if _mode == Mode.CONFIRM and not dialog.window.is_transitioning():
		_mode = Mode.EDIT
		editing_changed.emit(true)
		_render()


func _choice_pressed(index: int) -> void:
	if dialog.window.is_transitioning() or _mode == Mode.CLOSING:
		return
	if _mode == Mode.EDIT:
		_confirm()
		_selected = index
	elif _selected == index:
		_finish(index == 0)
	else:
		_selected = index
	_render()


func _finish(submit: bool) -> void:
	_submit = submit
	var was_editing := _mode == Mode.EDIT
	_mode = Mode.CLOSING
	if was_editing:
		editing_changed.emit(false)
	_pad.hide()
	dialog.close_window()


func _transition_finished(opened: bool) -> void:
	if opened:
		return
	hide()
	if _submit:
		decided.emit(_value)
	else:
		cancelled.emit()


func _render() -> void:
	dialog.present(_value, _mode == Mode.EDIT, _selected, "获得金币", "金币", "G",
		_assets.text_message(Msg.SOURCE, Msg.Id.ANSWER_YES),
		_assets.text_message(Msg.SOURCE, Msg.Id.ANSWER_NO))
	_pad.visible = _mode == Mode.EDIT
	var pad_cursor := _cursor
	if _cursor == PAD_ZERO:
		pad_cursor = 9
	_pad.set_cursor(pad_cursor,
		_mode == Mode.EDIT and _cursor not in [PAD_BACK, PAD_OK])
