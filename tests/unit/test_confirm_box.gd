extends "res://tests/unit/gut_case.gd"

const BoxScene = preload("res://engine/ui/confirm_box/confirm_box.tscn")
const Box = preload("res://engine/ui/confirm_box/confirm_box.gd")
const PromptScene = preload("res://game/field/runtime/box2_prompt/box2_prompt.tscn")
const Prompt = preload("res://game/field/runtime/box2_prompt/box2_prompt.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")


class InnField extends FieldRuntime:
	func _refresh() -> void:
		pass


var _box


func before_each() -> void:
	super()
	_box = BoxScene.instantiate()
	add_child_autofree(_box)


## 原生 `Menu_win_Box2_DrawSelect`：窗高 `13 × 折行数 + 33 + 11`，点线在正文末行下 5 px，
## 两颗 44×16 键在点线下 5 px；确定页换成一颗居中键。
func test_select_layout_matches_the_native_box2() -> void:
	_box.present_select("要逃跑吗?")
	var yes: Button = _box.get_node("WindowFrame/Bounds/Content/Layout/ConfirmBody/Yes")
	var no: Button = _box.get_node("WindowFrame/Bounds/Content/Layout/ConfirmBody/No")
	var confirm: Button = _box.get_node("WindowFrame/Bounds/Content/Layout/ConfirmBody/Confirm")
	assert_eq(_box.window_size, Vector2i(160, 13 + 33 + 11), "单行 160 窗高 57")
	assert_eq([_box.get_node("WindowFrame/Bounds/Content/Layout/ConfirmBody/Divider").offset_top, yes.offset_top], [29.0, 34.0],
		"点线与按键按 ConfirmLayout 的 5 px 间隔摆")
	assert_eq([yes.visible, no.visible, confirm.visible], [true, true, false],
		"选择页是「是／否」，没有确定键")


## 正文保持完整窗框的布局尺寸，窗口只裁切可见区域。
func test_select_geometry_comes_from_the_script() -> void:
	_box.present_select("前往飞艇吗?", 0)
	await get_tree().process_frame
	var content: Control = _box.get_node("WindowFrame/Bounds/Content")
	var body: Control = content.get_node("Layout/ConfirmBody")
	var lines: Control = body.get_node("Lines")
	assert_eq([content.size, lines.offset_left, lines.offset_right,
		body.get_node("Yes").position.x, body.get_node("No").position.x],
		[Vector2(154, 51), 8.0, -8.0, 18.0, 98.0],
		"窗宽、正文留白与是/否位置都由脚本给")
	assert_eq(body.size, Vector2(160, 57), "正文按完整窗框布局")
	assert_eq(body.get_parent(), content.get_node("Layout"), "正文挂载到窗口内容布局区")


func test_open_and_close_clip_content_above_box2_bottom_border() -> void:
	_box.present_select("要逃跑吗?", 1)
	var frame: Control = _box.get_node("WindowFrame/Bounds")
	var content: Control = _box.get_node("WindowFrame/Bounds/Content")
	var player: AnimationPlayer = _box.get_node("WindowFrame/AnimationPlayer")
	_box.open_window()
	await get_tree().process_frame
	player.advance(0.05)
	assert_true(content.clip_contents)
	assert_eq(content.get_node("Layout/ConfirmBody").size, Vector2(160, 57),
		"开合时正文保持完整布局尺寸")
	assert_eq(content.mouse_filter, Control.MOUSE_FILTER_IGNORE, "裁剪容器不阻挡触控")
	assert_eq(content.get_global_rect(), frame.get_global_rect().grow(-3.0), "展开时裁剪到三层边框内侧")
	_box.set_chrome_alpha(0.5)
	assert_almost_eq(frame.modulate.a, 0.5, 0.001, "内容跟随窗口透明度")
	_box.modulate.a = 0.5
	assert_almost_eq(frame.modulate.a, 0.5, 0.001, "父节点淡出不改变局部透明度")
	_box.modulate.a = 1.0
	player.advance(0.1)
	_box.window.hide()
	assert_false(content.is_visible_in_tree(), "隐藏窗框时隐藏正文")
	_box.window.show()
	assert_true(content.is_visible_in_tree(), "恢复窗框时恢复正文")
	_box.close_window()
	player.advance(0.1)
	assert_eq(content.get_global_rect(), frame.get_global_rect().grow(-3.0), "收起时使用同一个裁剪边界")


func test_mounted_confirmation_buttons_receive_pointer_input() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var box: Control = BoxScene.instantiate()
	viewport.add_child(box)
	box.present_select("要逃跑吗?", 1)
	var overlay := Control.new()
	overlay.size = Vector2(160, 57)
	box.add_child(overlay)
	box.set_content(overlay)
	box.open_window()
	var player: AnimationPlayer = box.get_node("WindowFrame/AnimationPlayer")
	player.advance(0.15)
	await get_tree().process_frame
	var yes: Button = box.get_node("WindowFrame/Bounds/Content/Layout/ConfirmBody/Yes")
	var answers: Array[bool] = []
	box.chosen.connect(func(accepted: bool) -> void: answers.append(accepted))
	var point: Vector2 = yes.get_global_rect().get_center()
	for attempt: int in range(2):
		for pressed: bool in [true, false]:
			var event := InputEventMouseButton.new()
			event.position = point
			event.global_position = point
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = pressed
			viewport.push_input(event, true)
		assert_eq(box.selection(), 0)
	assert_eq(answers, [true] as Array[bool])


## Box2 的正文按钮由 DrawMessage、DrawOk、DrawSelect 分别设置，
## Menu_win_Box4_DrawWindow:76 才调用通用 DrawKeyInfo。
func test_box2_forms_only_accept_their_own_actions() -> void:
	for form in [Box.Footer.NONE, Box.Footer.OK, Box.Footer.YES_NO]:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(400, 240)
		add_child_autofree(viewport)
		var dialog := BoxScene.instantiate()
		viewport.add_child(dialog)
		watch_signals(dialog)
		dialog.present_dialog("继续？", form)
		dialog.open_window()
		dialog.window.advance_transition(1.0)
		assert_eq(dialog.form(), form)
		assert_eq(dialog.window.phase, Box.WindowTransition.BoxPhase.STABLE)
		for slot in [Box.WindowTransition.FooterSlot.LEFT, Box.WindowTransition.FooterSlot.RIGHT]:
			assert_false(dialog.window.footer_available(slot))
		var areas: Array[Rect2i] = dialog.choice_rects(Rect2i(dialog.window.window_rect()))
		match form:
			Box.Footer.NONE:
				assert_eq(areas.size(), 0)
				dialog.accept()
				dialog.cancel()
				assert_signal_not_emitted(dialog, "chosen")
				assert_signal_not_emitted(dialog, "confirmed")
			Box.Footer.OK:
				assert_eq(areas.size(), 1)
				_tap_point(viewport, Vector2(areas[0].get_center()))
				assert_signal_emit_count(dialog, "confirmed", 1)
				assert_signal_not_emitted(dialog, "chosen")
			Box.Footer.YES_NO:
				assert_eq(areas.size(), 2)
				_tap_point(viewport, Vector2(areas[0].get_center()))
				assert_eq(dialog.selection(), 0)
				assert_signal_not_emitted(dialog, "chosen")
				_tap_point(viewport, Vector2(areas[0].get_center()))
				assert_signal_emitted_with_parameters(dialog, "chosen", [true])
				_tap_point(viewport, Vector2(areas[1].get_center()))
				_tap_point(viewport, Vector2(areas[1].get_center()))
				assert_signal_emitted_with_parameters(dialog, "chosen", [false])
				assert_signal_emit_count(dialog, "chosen", 2)
				assert_signal_not_emitted(dialog, "confirmed")
		dialog.close_window()
		dialog.window.advance_transition(1.0)


func test_status_matches_native_message_geometry_and_has_no_actions() -> void:
	var answers: Array = []
	_box.confirmed.connect(func() -> void: answers.append(true))
	_box.chosen.connect(func(_accepted: bool) -> void: answers.append(true))
	_box.present_status("连接中... -__")
	assert_eq(_box.window_size, Vector2i(160, 31), "DrawMessage 单行窗高 13 + 18")
	_box.accept()
	_box.cancel()
	assert_true(answers.is_empty(), "等待窗不能由确认／取消提前结束")
	_box.present_status("第一行\n第二行")
	assert_eq(_box.window_size, Vector2i(160, 44), "多行仍按 DrawMessage 定高")

## 通用对话框正文支持原生颜色码：带 `#C5` 的行走 Rich（逐字带色），控制码不进正文。
func test_body_accepts_native_color_codes() -> void:
	_box.present_message("#C5任务标题")
	var row: Control = _box.get_node("WindowFrame/Bounds/Content/Layout/ConfirmBody/Lines").get_node("Line0")
	assert_true(row.get_node("Line/Normal/Rich").visible, "带颜色的行走 native_label")
	assert_false(row.get_node("Line/Normal/Plain").visible, "Plain 标签关闭")
	var line: Dictionary = row.get_node("Line/Normal/Rich").get("_line")
	assert_eq(String(line.glyphs[0].character), "任", "控制码不占字位")
	assert_eq(line.glyphs[0].color, Color8(0xFF, 0xFF, 0x00), "首字是调色板 5 的黄")


## 收窗动画播完要真正隐藏：否则下一次 `open_window()` 会和上一单残留的 `transition_finished`
## 抢同一个窗口，表现为付款窗一闪而过、购买完毕窗瞬间消失（NET 连续购买那次）。
func test_close_hides_the_window() -> void:
	_box.present_select("要购买吗?", 1)
	_box.show()
	_box.open_window()
	_box.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	_box.close_window()
	_box.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	assert_false(_box.visible, "关窗动画播完后隐藏")


func test_new_message_waits_for_close_and_reopens() -> void:
	var transitions: Array[bool] = []
	var confirmations: Array[bool] = []
	_box.transition_finished.connect(func(opened: bool) -> void: transitions.append(opened))
	_box.confirmed.connect(func() -> void: confirmations.append(true))
	_box.present_select("第一条", 0)
	_box.open_window()
	_box.window.advance_transition(1.0)
	_box.present_message("第二条")
	assert_eq(_box.body_text(), "第一条", "收窗结束之前保留原正文")
	assert_true(_box.is_transitioning(), "切换先播放收窗")
	_box.accept()
	assert_true(confirmations.is_empty(), "收窗中不能确认下一条")
	_box.window.advance_transition(1.0)
	assert_eq(transitions, [true, false], "下一条开窗之前先回报完整收窗")
	assert_eq(_box.body_text(), "第二条")
	assert_true(_box.is_transitioning(), "新正文从开窗动画开始")
	_box.accept()
	assert_true(confirmations.is_empty(), "开窗中不能确认")
	_box.window.advance_transition(1.0)
	_box.accept()
	assert_eq(confirmations, [true])


func test_pending_replacement_can_be_cancelled_by_close() -> void:
	_box.present_message("第一条")
	_box.open_window()
	_box.window.advance_transition(1.0)
	_box.present_message("第二条")
	_box.close_window()
	_box.window.advance_transition(1.0)
	assert_false(_box.visible)
	assert_eq(_box.body_text(), "第一条", "退出时不能重新打开待显示的内容")


func test_requests_during_open_and_close_are_serialized() -> void:
	_box.present_message("第一条")
	_box.open_window()
	_box.present_message("第二条")
	_box.present_message("第三条")
	assert_eq(_box.body_text(), "第一条")
	_box.window.advance_transition(1.0)
	assert_eq(_box.body_text(), "第一条", "开窗完成后先收拢")
	assert_true(_box.is_transitioning())
	_box.window.advance_transition(1.0)
	assert_eq(_box.body_text(), "第二条")
	_box.window.advance_transition(1.0)
	assert_eq(_box.body_text(), "第二条", "第二条展开完成后才收拢")
	_box.window.advance_transition(1.0)
	assert_eq(_box.body_text(), "第三条")
	_box.window.advance_transition(1.0)
	assert_false(_box.is_transitioning())


func test_neutral_replacement_does_not_change_the_closing_dialog() -> void:
	_box.present_select("第一条", 0)
	_box.open_window()
	_box.window.advance_transition(1.0)
	_box.present_neutral("第二条")
	assert_false(_box._neutral)
	assert_eq(_box.selection(), 0)
	_box.window.advance_transition(1.0)
	assert_eq(_box.body_text(), "第二条")
	assert_true(_box._neutral)


func test_status_indicator_updates_only_the_current_message() -> void:
	_box.present_status("正在连接", "-__")
	_box.open_window()
	_box.window.advance_transition(1.0)
	_box.set_status_indicator("_-_")
	assert_eq(_box.body_text(), "正在连接 _-_")
	assert_false(_box.is_transitioning())


func test_stopped_visible_dialog_still_closes_before_replacement() -> void:
	_box.present_message("第一条")
	_box.open_window()
	_box.stop_transition()
	_box.present_message("第二条")
	assert_eq(_box.body_text(), "第一条")
	assert_true(_box.is_transitioning())
	_box.window.advance_transition(1.0)
	assert_eq(_box.body_text(), "第二条")


func test_hidden_dialog_cancels_pending_replacement() -> void:
	_box.present_message("第一条")
	_box.open_window()
	_box.window.advance_transition(1.0)
	_box.present_message("第二条")
	_box.hide()
	_box.window.advance_transition(1.0)
	assert_false(_box.visible)
	assert_eq(_box.body_text(), "第一条")
	_box.show()
	_box.present_message("第三条")
	assert_eq(_box.body_text(), "第三条")


## 单行选择窗与纯消息窗高度都是奇数，条形仍按 240 像素画面独立居中。
func test_confirmation_opening_bar_stays_on_whole_pixels() -> void:
	_box.present_select("要逃跑吗?")
	_box.open_window()
	_assert_opening_bar(_box.window)


func _assert_opening_bar(window: Control) -> void:
	var bar := Rect2(120, 112, 160, 16)
	assert_eq(window.window_rect(), bar)
	window.advance_transition(0.025)
	assert_eq(window.window_rect(), bar, "首相位中途保持同一条形")


func test_message_prompt_closes_before_showing_next_message() -> void:
	var prompt: Control = PromptScene.instantiate()
	add_child_autofree(prompt)
	var transitions: Array[bool] = []
	prompt.transition_finished.connect(func(opened: bool) -> void: transitions.append(opened))
	prompt.present("正在保存", Prompt.Footer.NONE)
	prompt.open_window()
	_assert_opening_bar(prompt.window)
	prompt.window.advance_transition(1.0)
	prompt.present("保存完成", Prompt.Footer.OK)
	assert_eq(prompt.body_text(), "正在保存")
	assert_true(prompt.is_transitioning())
	prompt.window.advance_transition(1.0)
	assert_eq(transitions, [true, false])
	assert_eq(prompt.body_text(), "保存完成")
	assert_true(prompt.is_transitioning())
	prompt.window.advance_transition(1.0)


func test_prompt_fitted_width_is_scoped_to_the_queued_message() -> void:
	var prompt: Control = PromptScene.instantiate()
	add_child_autofree(prompt)
	prompt.present("A", Prompt.Footer.NONE)
	prompt.open_window()
	prompt.window.advance_transition(1.0)
	assert_eq(prompt.window.window_size, Vector2i(160, 31))
	assert_false(prompt.confirm_visible())
	prompt.present_fitted("A".repeat(160), Prompt.Footer.OK)
	prompt.present("B", Prompt.Footer.NONE)
	assert_eq(prompt.window.window_size, Vector2i(160, 31))
	prompt.window.advance_transition(1.0)
	assert_eq(prompt.window.window_size.x, Box.ConfirmLayout.FIT_MAX_WIDTH)
	assert_true(prompt.confirm_visible())
	prompt.window.advance_transition(1.0)
	prompt.window.advance_transition(1.0)
	assert_eq(prompt.window.window_size, Vector2i(160, 31))
	assert_false(prompt.confirm_visible())
	assert_eq(prompt.width, 160)


func test_inn_result_is_a_second_animated_dialog() -> void:
	var field: Node = FieldScene.instantiate()
	field.set_script(InnField)
	add_child_autofree(field)
	field._assets = AssetCatalog
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	assert_true(field._open_inn())
	var inn: Control = field.inn_view
	inn.window.advance_transition(1.0)
	var first: String = inn.body_text()
	inn.handle_key("Enter")
	assert_eq(inn.body_text(), first, "旅店确认后先收起第一个框")
	assert_true(inn.is_transitioning())
	inn.handle_key("Enter")
	assert_eq(field.inn_view, inn, "收窗期间不能退出旅店")
	inn.window.advance_transition(1.0)
	assert_eq(inn.form(), Box.Footer.OK)
	assert_ne(inn.body_text(), first)
	assert_true(inn.is_transitioning(), "结果框从开窗动画开始")
	inn.window.advance_transition(1.0)
	inn.handle_key("Enter")
	inn.window.advance_transition(1.0)
	assert_null(field.inn_view)
	field.story.dispose()
	field.story = null
