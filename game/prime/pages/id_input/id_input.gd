extends Node2D
## 编号输入行与屏幕数字键盘；行挂到窗口正文以跟随窗口裁切。
## 选中行后 OK 进入编辑；方向只选数字，OK 输入，满 11 位后再按 OK 添加。
## 空内容时 CLR 回到选中但不编辑；空格不参与编号操作。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")

enum Action { NONE, SUBMIT, EXIT, EXIT_UP, EXIT_DOWN }
enum State { INACTIVE, SELECTED, EDITING }

@onready var row: Control = $AddEntry
@onready var number_pad: Node2D = $TouchNumberPad
@onready var touch_keys: Node2D = $TouchKeys


func _ready() -> void:
	touch_keys.set_interactive(false)


func mount_row(parent: Control) -> void:
	row.reparent(parent, false)


func set_caption(text: String) -> void:
	row.set_caption(text)


func row_rect(panel: Rect2i) -> Rect2i:
	var input_row: Control
	if is_node_ready():
		input_row = row
	else:
		input_row = $AddEntry
	return UI.control_rect(input_row, panel)


func key_rects() -> Dictionary:
	return $TouchKeys.key_rects()


func present(row_visible: bool, active: bool, pad_visible: bool, text: String, cursor: int) -> void:
	row.visible = row_visible
	var display_text := ""
	if active:
		display_text = IslandId.input_text(text)
	row.present(display_text, active)
	number_pad.visible = pad_visible
	number_pad.set_cursor(cursor, pad_visible)
	var touch_mask: int = TouchControls.Style.NONE
	if pad_visible:
		touch_mask = TouchControls.Mask.OK | TouchControls.Mask.BACK
	touch_keys.present(touch_mask, 0)


static func regions(touch_key_rects: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var rects := TouchNumberPad.digit_rects()
	for index in rects.size():
		result.append(UI._region(UI.NUMBER_PAD_DIGIT_0 + TouchNumberPad.DIGITS[index], rects[index]))
	for key: int in touch_key_rects:
		result.append(UI._region(key, touch_key_rects[key]))
	return result


static func edit(text: String, cursor: int, key: int, state: State = State.EDITING) -> Dictionary:
	var action := Action.NONE
	if state == State.SELECTED:
		if key in [TouchCode.Key.OK, NumberPad.Key.ACCEPT]:
			state = State.EDITING
		elif key == TouchCode.Key.BACK:
			action = Action.EXIT
		elif key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			if key == TouchCode.Pad.UP:
				action = Action.EXIT_UP
			else:
				action = Action.EXIT_DOWN
		return {"text": text, "cursor": cursor, "action": action, "state": state}
	if key in [NumberPad.Key.UP, NumberPad.Key.DOWN, NumberPad.Key.LEFT, NumberPad.Key.RIGHT]:
		cursor = NumberPad.move_digit(cursor, key)
	elif key in [NumberPad.Key.ACCEPT, TouchCode.Key.OK]:
		if text.length() == IslandId.LENGTH:
			return {"text": text, "cursor": cursor, "action": Action.SUBMIT, "state": state}
		return edit(text, cursor, UI.NUMBER_PAD_DIGIT_0 + NumberPad.DIGITS[cursor])
	elif key >= UI.NUMBER_PAD_DIGIT_0 and key <= UI.NUMBER_PAD_DIGIT_0 + 9:
		if text.length() < IslandId.LENGTH:
			text += str(key - UI.NUMBER_PAD_DIGIT_0)
	elif key == TouchCode.Key.BACK:
		if text.is_empty():
			state = State.SELECTED
		else:
			text = text.substr(0, text.length() - 1)
	elif key == TouchCode.Pad.UP:
		text = ""
		action = Action.EXIT_UP
	elif key == TouchCode.Pad.DOWN:
		text = ""
		action = Action.EXIT_DOWN
	return {"text": text, "cursor": cursor, "action": action, "state": state}
