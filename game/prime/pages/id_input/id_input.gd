extends Node2D
## 编号输入行与屏幕数字键盘；行挂到窗口正文以跟随窗口裁切。
## 选中行后确认进入编辑；编辑时方向选择数字，空格／X 输入选中的数字，确认完成编辑。
## 返回取消本次编辑并回到选中态。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const NumericInput = preload("res://engine/input/numeric_input.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")

enum Action { NONE, SUBMIT, EXIT, EXIT_UP, EXIT_DOWN }
const State = NumericInput.State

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


func present(row_visible: bool, active: bool, pad_visible: bool, text: String, cursor: int,
		pressed_digit := -1, held := false) -> void:
	row.visible = row_visible
	var display_text := IslandId.input_text(text)
	row.present(display_text, active, false, true, pad_visible)
	number_pad.visible = pad_visible
	number_pad.set_cursor(cursor, pad_visible, pressed_digit, held)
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


static func edit(text: String, cursor: int, key: int, state: int = State.EDITING) -> Dictionary:
	var action := Action.NONE
	if state == State.INACTIVE:
		return {"text": text, "cursor": cursor, "action": action, "state": state}
	var transition := NumericInput.transition(state, key)
	if transition.action == NumericInput.Action.COMMIT:
		action = Action.SUBMIT
	elif transition.action == NumericInput.Action.EXIT:
		action = Action.EXIT
	if transition.action != NumericInput.Action.NONE:
		return {"text": text, "cursor": cursor, "action": action, "state": transition.state}
	if state == State.SELECTED:
		if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			if key == TouchCode.Pad.UP:
				action = Action.EXIT_UP
			else:
				action = Action.EXIT_DOWN
		return {"text": text, "cursor": cursor, "action": action, "state": state}
	if key in [NumberPad.Key.UP, NumberPad.Key.DOWN, NumberPad.Key.LEFT, NumberPad.Key.RIGHT]:
		cursor = NumberPad.move_digit(cursor, key)
	elif key == NumberPad.Key.DIGIT:
		return edit(text, cursor, UI.NUMBER_PAD_DIGIT_0 + NumberPad.DIGITS[cursor])
	elif key == NumberPad.Key.DELETE:
		text = text.left(-1)
	elif key >= UI.NUMBER_PAD_DIGIT_0 and key <= UI.NUMBER_PAD_DIGIT_0 + 9:
		cursor = NumberPad.DIGITS.find(key - UI.NUMBER_PAD_DIGIT_0)
		if text.length() < IslandId.LENGTH:
			text += str(key - UI.NUMBER_PAD_DIGIT_0)
	elif key == TouchCode.Pad.UP:
		text = ""
		action = Action.EXIT_UP
	elif key == TouchCode.Pad.DOWN:
		text = ""
		action = Action.EXIT_DOWN
	return {"text": text, "cursor": cursor, "action": action, "state": state}
