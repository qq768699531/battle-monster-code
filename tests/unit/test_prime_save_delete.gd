extends "res://tests/unit/gut_case.gd"

## 存档页删除提示收框：提示开过一次之后必须能关掉，页面按键要恢复。
## 回归的是「共用的 `modal_state` 被先跑的页抢先归零」——收框相位 −4 一旦被吃掉，
## `slot_substate` 就停在 1／2，存档页把每个键都当成提示框的键，永远回不到槽位选择。

const Prime = preload("res://tests/unit/prime_presented_context.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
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


func _occupied_slot() -> Prime:
	var context := Prime.new()
	context.scene = C.SAVE_SELECT
	context.save_slots = [true, false]
	var progress: Array[Dictionary] = [Story.initial_progress(0, 2), {}]
	context.view.slot_progress = progress
	context.window_state = UI.WINDOW_PHASE.STABLE
	return context


## P001 · Game_New_mRun:11–18，空槽启动在事件脚本接管前建立初始位置。
func test_new_slot_starts_at_native_origin() -> void:
	var context := _occupied_slot()
	_press(context, TouchCode.Pad.DOWN)
	var effects := _press(context, TouchCode.Key.OK)
	assert_true(effects.has({"kind": "save-slot-selected", "slot": 1, "occupied": false, "target": 12}))
	var progress := Story.initial_progress(1)
	assert_eq([progress.mapId, progress.player.x, progress.player.y, progress.quest], [0, 8, 8, 0])


func test_continue_after_a_visit_uses_the_ordinary_entry() -> void:
	var context := _occupied_slot()
	context.view.slot_progress[0]["islandVisit"] = {"island_id": "01987654321", "service_id": "a".repeat(32)}
	var effects := _press(context, TouchCode.Key.OK)
	assert_true(effects.has({"kind": "save-slot-selected", "slot": 0, "occupied": true, "target": 13}))


func test_delete_prompt_closes_and_the_page_takes_keys_again() -> void:
	var context := _occupied_slot()

	_press(context, UI.PanelKey.MIDDLE)
	_frames(context, 10)
	_press(context, TouchCode.Pad.LEFT)
	var effects := _press(context, TouchCode.Key.OK)
	assert_true(effects.is_empty(), "确认框关闭前不能写盘或覆盖成成功提示")
	assert_false(context.deletion_pending, "关闭期间只记录答案，尚未发出删除")
	effects.append_array(_frames(context, 10))
	assert_eq(effects.size(), 1, "播放器关闭完成后才发出删除请求")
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


func test_declined_delete_keeps_its_close_animation_and_does_not_write() -> void:
	for key in [TouchCode.Key.OK, TouchCode.Key.BACK]:
		var context := _occupied_slot()
		_press(context, UI.PanelKey.MIDDLE)
		_frames(context, 10)
		var effects := _press(context, key)
		effects.append_array(_frames(context, 2))
		var phase := int(context.modal_state)
		context._dispatch_key(TouchCode.Key.OK)
		context._dispatch_key(TouchCode.Pad.DOWN)
		assert_eq(int(context.modal_state), phase, "关闭期间不重播或重新接受删除")
		effects.append_array(_frames(context, 10))
		assert_true(effects.is_empty(), "否/BACK 不删除槽位")
		assert_eq([context.modal_state, context.slot_substate, context.save_slot_selected],
			[0, 0, 0], "收完才恢复槽位输入")
