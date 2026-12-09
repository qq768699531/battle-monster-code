extends RefCounted
## 每个字段持有独立实例：管理焦点、编辑快照和数字键盘；宿主负责数值限制和焦点推进。

const NumberPad = preload("res://engine/input/virtual_number_pad.gd")

enum State { INACTIVE, SELECTED, EDITING }
enum Action { NONE, BEGIN, COMMIT, CANCEL, EXIT }

var state := State.INACTIVE
var cursor := 0
var value: Variant
var handled := false
var _edit_base: Variant


func focus(selected: bool) -> void:
	state = State.INACTIVE
	if selected:
		state = State.SELECTED


func handle(key: int, current: Variant, limit: int) -> int:
	value = current
	handled = false
	if state == State.SELECTED:
		if key in [TouchCode.Key.OK, NumberPad.Key.ACCEPT]:
			state = State.EDITING
			_edit_base = current
			return Action.BEGIN
		if key == TouchCode.Key.BACK:
			state = State.INACTIVE
			return Action.EXIT
	elif state == State.EDITING:
		if key in [TouchCode.Key.OK, NumberPad.Key.ACCEPT]:
			state = State.SELECTED
			return Action.COMMIT
		if key == TouchCode.Key.BACK:
			state = State.SELECTED
			value = _edit_base
			return Action.CANCEL
		handled = _edit_digit(key, limit)
	return Action.NONE


func _edit_digit(key: int, limit: int) -> bool:
	if key in [NumberPad.Key.UP, NumberPad.Key.DOWN, NumberPad.Key.LEFT, NumberPad.Key.RIGHT]:
		cursor = NumberPad.move_digit(cursor, key)
		return true
	if key == NumberPad.Key.DELETE:
		if value is String:
			value = value.left(-1)
		else:
			value = int(value / 10)
		return true
	var digit := key - NumberPad.DIGIT_0
	if key == NumberPad.Key.DIGIT:
		digit = NumberPad.DIGITS[cursor]
	if digit < 0 or digit > 9:
		return false
	cursor = NumberPad.DIGITS.find(digit)
	if value is String:
		if value.length() < limit:
			value += str(digit)
	else:
		value = mini(value * 10 + digit, limit)
	return true
