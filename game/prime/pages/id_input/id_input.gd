extends Node2D
## 编号输入行与屏幕数字键盘；行挂到窗口正文以跟随窗口裁切。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")

enum Action { NONE, SUBMIT, EXIT, EXIT_UP, EXIT_DOWN }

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
	var input_row: Control = row if is_node_ready() else $AddEntry
	return UI.control_rect(input_row, panel)


func key_rects() -> Dictionary:
	return $TouchKeys.key_rects()


func present(row_visible: bool, active: bool, pad_visible: bool, text: String, cursor: int) -> void:
	row.visible = row_visible
	row.present(IslandId.input_text(text) if active else "", active)
	number_pad.visible = pad_visible
	number_pad.set_cursor(9 if cursor == 10 else cursor, pad_visible and cursor not in [9, 11])
	var focused_key := TouchCode.Key.BACK if cursor == 9 else TouchCode.Key.OK if cursor == 11 else 0
	touch_keys.present(TouchControls.Mask.OK | TouchControls.Mask.BACK \
		if pad_visible else TouchControls.Style.NONE, focused_key)


static func regions(touch_key_rects: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var rects := TouchNumberPad.digit_rects()
	for index in rects.size():
		result.append(UI._region(UI.NUMBER_PAD_DIGIT_0 + TouchNumberPad.DIGITS[index], rects[index]))
	for key: int in touch_key_rects:
		result.append(UI._region(key, touch_key_rects[key]))
	return result


static func edit(text: String, cursor: int, key: int) -> Dictionary:
	var action := Action.NONE
	if key in [NumberPad.Key.UP, NumberPad.Key.DOWN, NumberPad.Key.LEFT, NumberPad.Key.RIGHT]:
		cursor = NumberPad.move(cursor, key)
	elif key == NumberPad.Key.ACCEPT:
		return edit(text, cursor, UI.NUMBER_PAD_KEYS[cursor])
	elif key >= UI.NUMBER_PAD_DIGIT_0 and key <= UI.NUMBER_PAD_DIGIT_0 + 9:
		if text.length() < IslandId.LENGTH:
			text += str(key - UI.NUMBER_PAD_DIGIT_0)
	elif key == TouchCode.Key.BACK:
		if text.is_empty():
			action = Action.EXIT
		else:
			text = text.substr(0, text.length() - 1)
	elif key == TouchCode.Key.OK:
		action = Action.SUBMIT
	elif key == TouchCode.Pad.UP:
		text = ""
		action = Action.EXIT_UP
	elif key == TouchCode.Pad.DOWN:
		text = ""
		action = Action.EXIT_DOWN
	return {"text": text, "cursor": cursor, "action": action}
