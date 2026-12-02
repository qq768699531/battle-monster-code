extends "res://tests/unit/gut_case.gd"

## 存档页删除提示收框：提示开过一次之后必须能关掉，页面按键要恢复。
## 回归的是「共用的 `modal_state` 被先跑的页抢先归零」——收框相位 −4 一旦被吃掉，
## `slot_substate` 就停在 1／2，存档页把每个键都当成提示框的键，永远回不到槽位选择。

const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")


func _frames(context: RefCounted, count: int) -> Array:
	var effects: Array = []
	for _i in range(count):
		var result: Dictionary = context.tick(0.02)
		effects.append_array(result.get("effects", []))
	return effects


## 一次按键：按下当帧推一帧，松开再推一帧（按键队列当帧消费，松开不能漏）。
func _press(context: RefCounted, key: int) -> Array:
	context.key_down(key)
	var effects := _frames(context, 1)
	context.key_up()
	effects.append_array(_frames(context, 1))
	return effects


func test_delete_prompt_closes_and_the_page_takes_keys_again() -> void:
	var context: RefCounted = Prime.new()
	context.scene = C.SAVE_SELECT
	var slots: Array[bool] = [true, false]
	context.save_slots = slots
	context.window_state = 4

	_press(context, UI.PanelKey.DELETE)
	_frames(context, 10)
	_press(context, TouchCode.Pad.LEFT)
	var effects := _press(context, TouchCode.Key.OK)
	context.complete_slot_delete(OK)
	_frames(context, 10)
	assert_eq([int(context.modal_state), int(context.slot_substate)], [4, 2],
		"确认删除后开「删除成功」提示，且槽位已空")

	_press(context, TouchCode.Key.OK)
	_frames(context, 12)
	assert_eq([int(context.modal_state), int(context.slot_substate)], [0, 0],
		"确定后提示框收干净，存档页子状态一起复位")

	_press(context, TouchCode.Pad.DOWN)
	assert_eq(int(context.save_slot_selected), 1, "页面重新响应方向键")
	_press(context, TouchCode.Key.BACK)
	assert_eq(int(context.window_state), -1, "BACK 关窗而不是重开提示框")
	assert_eq(effects.size(), 1, "删除只发一次写盘请求")
