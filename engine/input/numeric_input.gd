extends RefCounted
## 数值字段共享的焦点与编辑状态；宿主负责保存草稿、还原取消和推进焦点。

const NumberPad = preload("res://engine/input/virtual_number_pad.gd")

enum State { INACTIVE, SELECTED, EDITING }
enum Action { NONE, BEGIN, COMMIT, CANCEL, EXIT }


static func transition(state: int, key: int) -> Dictionary:
	var action := Action.NONE
	if state == State.SELECTED:
		if key in [TouchCode.Key.OK, NumberPad.Key.ACCEPT]:
			state = State.EDITING
			action = Action.BEGIN
		elif key == TouchCode.Key.BACK:
			state = State.INACTIVE
			action = Action.EXIT
	elif state == State.EDITING:
		if key in [TouchCode.Key.OK, NumberPad.Key.ACCEPT]:
			state = State.SELECTED
			action = Action.COMMIT
		elif key == TouchCode.Key.BACK:
			state = State.SELECTED
			action = Action.CANCEL
	return {"state": state, "action": action}
