extends "res://tests/unit/gut_case.gd"

const Context = preload("res://tests/unit/prime_presented_context.gd")
const Prime = preload("res://tests/unit/prime_presented_context.gd")
const StartupView = preload("res://game/prime/startup/startup_view/startup_view.tscn")
const DialogMessage = preload("res://game/prime/network/dialog_message/dialog_message.tscn")
const ConfirmBox = preload("res://engine/ui/confirm_box/confirm_box.gd")
const PixelBorder = preload("res://engine/ui/pixel_border/pixel_border.gd")
const PixelBorderScript = preload("res://engine/ui/pixel_border/pixel_border.gd")

func test_window_phases_follow_scene_animation() -> void:
	var context: RefCounted = Context.new()
	context.scene = context.SETTINGS
	context.window_state = 1
	context.advance_phases(0.06)
	assert_eq(context.window_state, 2)
	context.advance_phases(0.10)
	assert_eq(context.window_state, 4)
	context.window_state = -1
	context.advance_phases(0.16)
	assert_eq(context.window_state, -4)


func test_new_request_survives_old_sample_and_hidden_window_restarts() -> void:
	var context := Context.new()
	context.scene = context.SETTINGS
	context.window_state = 1
	context.apply_presentation({"window": Vector2i(4, 4)})
	assert_eq(context.window_state, 1, "旧画面不能覆盖尚未呈现的新请求")
	context.advance_phases(0.06)
	context.view.hide()
	context.view.show()
	context.window_state = 1
	context.advance_phases(0.0)
	assert_eq(context.window_state, 1, "取消入场后重开仍从首关键帧开始")
	context.advance_phases(0.16)
	assert_eq(context.window_state, 4)


func test_save_slot_labels_draw_above_both_cards() -> void:
	var context := Context.new()
	context.scene = context.SAVE_SELECT
	context.window_state = 4
	context.present_view()
	var slots: Node2D = context.view._slots
	var names: Array[Node2D] = []
	for index in range(2):
		var card: Node2D = slots._slot_details[index]
		var slot: Node2D = slots._slot_names[index]
		var panel: Control = card.get_node("Bounce/Panel")
		names.append(slot)
		assert_eq(slot.get_parent(), panel.get_parent(), "标签和卡片共用弹跳容器")
		assert_gt(slot.get_index(), panel.get_index(), "槽位标签必须画在卡片底板上方")
		for icon: TextureRect in slot.get_children().filter(func(child: Node) -> bool: return child.visible):
			assert_not_null(icon.texture.atlas, "槽位文字与编号使用已加载的图集")
			assert_true(icon.is_visible_in_tree())
			assert_true((slots._slot_frames[index].get_parent() as Control).get_global_rect().encloses(icon.get_global_rect()),
				"槽位图标应完整位于正文裁剪区")
	context.save_slot_selected = 1
	context.present_view()
	assert_eq([names[0].modulate.a, names[1].modulate.a], [0.5, 1.0])


func test_modal_requests_are_consumed_once_and_redraw_cannot_replay_them() -> void:
	var context: RefCounted = Context.new()
	context.scene = context.SAVE_SELECT
	context.slot_substate = 1
	context.modal_state = 1
	var opening: Dictionary = context._paint(0.0)
	context.present_view()
	assert_true(context.take_dialog_requests(opening).is_empty())
	context.advance_phases(0.2)
	context.modal_state = -1
	context.present_view()
	var dialog: Node2D = context.view._dialogs.modal
	var closing: Vector2i = dialog.presentation_phase()
	assert_eq(closing.y, -1)
	for redraw: int in range(3):
		context.view.present(opening)
	assert_eq(dialog.presentation_phase(), closing, "重画旧内容不能重开正在关闭的弹窗")


func test_warning_closes_and_restores_the_underlying_modal() -> void:
	var context: RefCounted = Context.new()
	context.scene = context.SAVE_SELECT
	context.slot_substate = 1
	context.modal_state = 1
	context.advance_phases(0.2)
	assert_eq(context.modal_state, 4)
	context.set_warning(1, "warning")
	context.tick(0.0)
	assert_eq(context.modal_state, -1, "警告出现前先完整收起模态框")
	assert_eq(context.warning_kind, 0)
	context.advance_phases(0.2)
	assert_eq(context.modal_state, 0)
	context.tick(0.0)
	context.advance_phases(0.2)
	assert_eq(context.warning_state, 4)
	context._dispatch_key(TouchCode.Key.BACK)
	context.advance_phases(0.2)
	context.tick(0.0)
	context.advance_phases(0.2)
	assert_eq(context.modal_state, 4, "警告收起后恢复原模态框")
	assert_eq(context.slot_substate, 1, "保留模态业务状态")


func test_warning_requests_are_shown_in_order() -> void:
	var context: RefCounted = Context.new()
	context.scene = context.SETTINGS
	context.set_warning(1, "第一条")
	context.advance_phases(0.2)
	context.set_warning(1, "第二条")
	assert_eq(context.warning_text, "第一条")
	context.tick(0.0)
	assert_eq(context.warning_state, -1)
	context.advance_phases(0.2)
	context.tick(0.0)
	assert_eq(context.warning_text, "第二条")
	context.advance_phases(0.2)
	assert_eq(context.warning_state, 4)


func test_notice_confirm_close_cannot_be_restarted_by_keys() -> void:
	for scene in [Context.PRESENT, Context.ZONE]:
		var context: RefCounted = Context.new()
		context.scene = scene
		context._notices[scene] = context.view.notice_resource(scene)
		context.window_state = 4
		context._dispatch_key(TouchCode.Key.OK)
		context.advance_phases(0.2)
		context._dispatch_key(TouchCode.Key.BACK)
		context.advance_phases(0.06)
		var phase := int(context.modal_state)
		for key in [TouchCode.Key.BACK, TouchCode.Key.OK, TouchCode.Pad.RIGHT]:
			context._dispatch_key(key)
		assert_eq(int(context.modal_state), phase, "提示确认收框中不重新请求 −1")
		context.advance_phases(0.2)
		context.tick(0.0)
		assert_eq(int(context.modal_state), 0)
		assert_eq(context.scene, scene, "确认框关闭不提前退出页面")
		context._dispatch_key(TouchCode.Key.BACK)
		context.advance_phases(0.2)
		context.tick(0.0)
		assert_eq(context.scene, Context.TITLE, "页面收完才返回标题")


func test_warning_close_keeps_input_until_the_player_finishes() -> void:
	var context: RefCounted = Context.new()
	context.scene = Context.SETTINGS
	context.window_state = 4
	context.set_warning(1, "警告")
	context.advance_phases(0.2)
	context._dispatch_key(TouchCode.Key.BACK)
	context.advance_phases(0.06)
	var phase := int(context.warning_state)
	context._dispatch_key(TouchCode.Key.OK)
	context._dispatch_key(TouchCode.Pad.DOWN)
	assert_eq(int(context.warning_state), phase)
	assert_eq(context.settings_selected, 0, "警告关闭期间不透传到页面")
	context.advance_phases(0.2)
	context.tick(0.0)
	assert_eq([context.warning_kind, context.warning_state], [0, 0])


func test_prime_dialog_uses_shared_confirmation_and_matching_hit_regions() -> void:
	var dialog: Node2D = DialogMessage.instantiate()
	add_child_autofree(dialog)
	var layout: Dictionary = dialog.measure(["取消出售？"], 200)
	dialog.open_message(layout, 1, false, 1)
	dialog.advance_transition(0.2)
	var box: ConfirmBox = dialog._box
	assert_eq(box.form(), ConfirmBox.Footer.YES_NO)
	assert_eq(box.selection(), 1)
	assert_eq(box._yes.mouse_filter, Control.MOUSE_FILTER_IGNORE, "输入由 Prime 命中区统一派发")
	assert_eq(dialog.presentation_phase().x, 4)
	var regions: Array[Rect2i] = dialog.button_rects(layout, false)
	assert_eq(regions[0], Rect2i(box._yes.get_global_rect()))
	assert_eq(regions[1], Rect2i(box._no.get_global_rect()))
	dialog.present_selection(0)
	assert_eq(box.selection(), 0)


func test_prime_new_dialog_keeps_old_text_until_close() -> void:
	var dialog: Node2D = DialogMessage.instantiate()
	add_child_autofree(dialog)
	var first: Dictionary = dialog.measure(["第一条"], 160)
	var second: Dictionary = dialog.measure(["第二条"], 160)
	dialog.open_message(first, 1, false, 0)
	dialog.advance_transition(1.0)
	dialog.open_message(second, 4, true, 0)
	assert_eq(dialog._box.body_text(), "第一条")
	assert_true(dialog._box.is_transitioning())
	dialog.present_selection(0)
	dialog.advance_transition(1.0)
	assert_eq(dialog._box.body_text(), "第二条")
	assert_true(dialog._box.is_transitioning())
	dialog.advance_transition(1.0)
	assert_eq(dialog.presentation_phase().x, 4)


func test_network_error_uses_shared_window_clock_and_button_region() -> void:
	var context := Context.new()
	context.scene = context.NETWORK
	context._notices[context.NETWORK] = context.view.notice_resource(context.NETWORK)
	context.window_state = 1
	context.network_runtime.network_detail = true
	context.network_runtime.network_result = {
		"entry_error": true, "payload": {"message": "[color=#ff0000]连接失败[/color]"}}
	context.advance_phases(0.16)
	assert_eq(context.window_state, 4, "入口错误由确认框播放器推进到稳态")
	var request: Node = context.view._request
	var box: ConfirmBox = request._box
	assert_eq(box.form(), ConfirmBox.Footer.OK)
	assert_eq(box.body_text(), "[color=#ff0000]连接失败[/color]")
	var region: Dictionary = context.view.regions[0]
	assert_eq(Rect2i(region.x, region.y, region.width, region.height), Rect2i(box._confirm.get_global_rect()))
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.0)
	context.advance_phases(0.16)
	assert_eq(context.window_state, -4, "入口错误确认也先由共用播放器收完")
	context.tick(0.0)
	context.advance_phases(0.16)
	assert_false(request.visible, "错误清除后不遗留确认框")
	assert_true(context.network_runtime.network_result.is_empty())
	assert_eq(context.window_state, 4, "确认错误后网络入口窗口正常重新展开")


func test_welcome_requires_strictly_more_than_scene_duration() -> void:
	var context := Prime.new()
	context.start()
	context.tick(0.0)
	assert_eq(context.scene, Prime.NOT_MEM)
	var paint: Dictionary = context.tick(3.0).paint
	assert_almost_eq(paint.startup_progress, 1.0, 0.0001)
	assert_false(paint.startup_ready, "恰好三秒仍显示进度条")
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.0)
	assert_eq(context.scene, Prime.NOT_MEM, "恰好三秒时确认键无效")
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.001)
	assert_eq(context.scene, Prime.NOT_MEM, "超过三秒后先显示重置致谢")
	assert_eq(context.startup_runtime.notice, context.StartupRuntime.Notice.SUPPORT)
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.0)
	assert_eq(context.scene, Prime.NET_DSP, "确认重置致谢后才开始存储检查")


func test_welcome_accepts_a_tick_crossing_the_boundary() -> void:
	var context := Prime.new()
	context.start()
	context.tick(0.0)
	context.tick(2.99)
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.02)
	assert_eq(context.startup_runtime.notice, context.StartupRuntime.Notice.SUPPORT)
	assert_eq(context.scene, Prime.NOT_MEM)


func test_welcome_support_notice_requires_separate_confirmation() -> void:
	var context := Prime.new()
	context.start()
	context.tick(0.0)
	context.tick(3.001)
	context.key_repeat(TouchCode.Key.OK, 2)
	var result: Dictionary = context.tick(0.0)
	assert_eq(context.scene, Prime.NOT_MEM, "同一批按键不能跳过第二个提示")
	assert_eq(result.paint.startup_notice, context.StartupRuntime.Notice.SUPPORT)
	var startup: Node2D = context.view._pages[1]
	assert_eq(startup.startup_layout(result.paint).lines, ["由Vorga进行重置", "为您奉献"])
	assert_eq(startup._text(startup._title_id(result.paint.scene)), "谢谢支持")
	assert_eq(startup.regions(result.paint).size(), 1)
	context.key_repeat(TouchCode.Key.OK, 1)
	result = context.tick(0.0)
	assert_eq(context.scene, Prime.NET_DSP)
	assert_eq(result.effects.filter(func(effect: Dictionary) -> bool:
		return effect.kind == "startup-storage-check").size(), 1)
	context.start()
	assert_eq(context.startup_runtime.notice, context.StartupRuntime.Notice.WELCOME)


func test_welcome_view_uses_scene_progress_and_ready_event() -> void:
	var context := Prime.new()
	var view = StartupView.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	context.start()
	context.tick(0.0)
	var paint: Dictionary = context.tick(1.5).paint
	assert_almost_eq(paint.startup_progress, 0.5, 0.001)
	view.present(paint)
	var frames: Array[Control] = []
	for child: Node in view.find_children("*", "Control", true, false):
		if child.get_script() == PixelBorderScript:
			var border_colors: PackedColorArray = child.get("border_colors")
			if not border_colors.is_empty():
				frames.append(child as Control)
	assert_eq(frames.size(), 1, "启动框沿用已有三层描边，不重复新增框")
	assert_eq(frames[0].get("border_colors"), PackedColorArray([
		Color.BLACK, Color.BLACK, Color(0.8117647, 0.8, 0.8, 1),
	]), "保留启动框的黑黑灰，不强制变为蓝色")
	assert_eq(frames[0].get("bg_color"), Color("#0E1B2F"))
	view.advance_welcome(1.5)
	assert_true(view.regions(paint).is_empty())
	paint = context.tick(1.501).paint
	view.advance_welcome(1.501)
	view.loading = true
	view.load_ratio = 0.5
	view.present()
	assert_true(view.regions(paint).is_empty(), "欢迎动画结束仍须等待全部资源成功")
	view.loading = false
	view.present(paint)
	assert_eq(view.regions(paint).size(), 1)
