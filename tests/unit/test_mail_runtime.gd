extends "res://tests/unit/gut_case.gd"

const Prime = preload("res://tests/unit/prime_presented_context.gd")
const MailView = preload("res://game/prime/pages/mail_view/mail_view.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Mail = preload("res://game/prime/network/mail_runtime/mail_runtime.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const PRIME_VIEW_PATH := "res://game/prime/startup/prime_view/prime_view.tscn"
const Field = preload("res://engine/ui/labeled_field/labeled_field.gd")
const FieldScene = preload("res://engine/ui/labeled_field/labeled_field.tscn")
const PartyScript = preload("res://game/menu/party/party.gd")
const PartySummary = preload("res://game/menu/party/party_summary/party_summary.gd")
const PartySummaryScene = preload("res://game/menu/party/party_summary/party_summary.tscn")
const AtlasNumber = preload("res://engine/ui/atlas_number/atlas_number.gd")
const MailGiftRow = preload("res://game/prime/pages/mail_view/mail_gift_row.gd")
const MailGiftRowScene = preload("res://game/prime/pages/mail_view/mail_gift_row.tscn")

var progress: Dictionary


func _progress() -> Dictionary:
	return progress


func _context() -> RefCounted:
	var context := Prime.new()
	context.scene = Prime.NETWORK
	context.window_state = 4
	context._notices[Prime.NETWORK] = {}
	context.network_menu_open = true
	context.network_runtime.network_mail_open = true
	context.market_read_progress = _progress
	progress = Story.initial_progress(0, 2)
	return context


func _finish_mail_close(context: RefCounted) -> void:
	if context.network_runtime._after_window_close.is_valid():
		context.advance_phases(0.25)
		var result: Dictionary = context.tick(0.0)
		context._pending_effects.append_array(result.effects)


func _dispatch(mail: RefCounted, context: RefCounted, key: int) -> void:
	mail.dispatch(context, key)
	if context.network_runtime._after_window_close.is_valid():
		_finish_mail_close(context)
		context.advance_phases(0.25)


func _digits(mail: RefCounted, context: RefCounted, value: String) -> void:
	if not mail.form_editing:
		_dispatch(mail, context, TouchCode.Key.OK)
	for digit in value:
		_dispatch(mail, context, UI.NUMBER_PAD_DIGIT_0 + int(digit))
	_dispatch(mail, context, TouchCode.Key.OK)


func test_invalid_success_response_does_not_send_mail() -> void:
	var context: RefCounted = _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.page = Mail.Page.FORM
	context.network_request_pending = true
	assert_eq(context.network_runtime.complete_network_request(
		context, "mail-present", 200, {}), ERR_INVALID_DATA)
	assert_push_error("每日礼物响应无效")
	assert_true(context.network_request_pending)
	assert_eq(mail.page, Mail.Page.FORM)
	assert_eq(context.warning_kind, 0)


func test_authentication_failure_preserves_pending_mail_request() -> void:
	var context: RefCounted = _context()
	context.network_request_pending = true
	assert_eq(context.network_runtime.complete_network_request(context, "mail-list", 401, {}),
		ERR_CANT_CONNECT)
	assert_push_error("邮箱请求失败")
	assert_true(context.network_request_pending)
	assert_eq(context.warning_kind, 0)


func test_money_send_builds_confirmed_transaction() -> void:
	var context := _context()
	progress.parameter.moneyBalance = 500
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.selected = 1
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.FORM)
	_digits(mail, context, "01212345678")
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 1)
	_digits(mail, context, "123")
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 3)
	assert_eq(context._pending_effects.back().action, "mail-send")
	assert_eq(context._pending_effects.back().gift, {"kind": "money", "amount": 123})
	assert_eq(context._pending_effects.back().recipient_id, "01212345678")


func test_clicking_another_field_cancels_the_unconfirmed_draft() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.selected = 1
	_dispatch(mail, context, TouchCode.Key.OK)
	_dispatch(mail, context, TouchCode.Key.OK)
	_dispatch(mail, context, UI.NUMBER_PAD_DIGIT_0 + 1)
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 3)
	assert_eq(mail.recipient, "", "离开编辑时还原未确认内容")
	assert_eq(mail.form_focus, 3, "点击只移动焦点，不提交")
	assert_eq(mail.number_input.state, mail.NumericInput.State.INACTIVE, "提交按钮选中时数值字段不选中")
	assert_true(context._pending_effects.is_empty())


func test_native_mail_money_does_not_exceed_balance() -> void:
	for sample in [["149", 149], ["150", 150], ["151", 150]]:
		var context := _context()
		progress.parameter.moneyBalance = 150
		var mail: RefCounted = context.network_runtime.mail_runtime
		mail.selected = 1
		_dispatch(mail, context, TouchCode.Key.OK)
		_dispatch(mail, context, TouchCode.Pad.DOWN)
		_digits(mail, context, sample[0])
		assert_eq(mail.amount, sample[1])
		assert_eq(progress.parameter.moneyBalance, 150)


func test_money_form_caps_amount_and_skips_balance_focus() -> void:
	var context := _context()
	progress.parameter.moneyBalance = 245
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.selected = 1
	_dispatch(mail, context, TouchCode.Key.OK)
	_dispatch(mail, context, TouchCode.Pad.DOWN)
	_digits(mail, context, "9999")
	assert_eq(mail.amount, 245)
	_dispatch(mail, context, TouchCode.Pad.UP)
	_dispatch(mail, context, TouchCode.Key.OK)
	_dispatch(mail, context, NumberPad.Key.DELETE)
	assert_eq(mail.amount, 24)
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_eq(mail.form_focus, 3)
	_dispatch(mail, context, TouchCode.Pad.UP)
	assert_eq(mail.form_focus, 1)
	var page: Node2D = load(MailView.SCENE_PATH).instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	context.advance_phases(0.2)
	var paint: Dictionary = context._paint(0.0)
	page.present(paint)
	await get_tree().process_frame
	var layout: Dictionary = page.layout_geometry()
	assert_eq(layout.money_form[0], Rect2i(107, 79, 185, 26))
	assert_eq(layout.money_form[1], Rect2i(107, 110, 185, 26))
	assert_eq(layout.money_form[2], Rect2i(107, 141, 130, 22))
	assert_eq(layout.money_form[3], Rect2i(242, 141, 49, 22))
	assert_eq(Rect2i(page._mail_money_recipient_box.get_global_rect()), layout.money_form[0],
		"输入框与触摸命中区一致")
	assert_eq(Rect2i(page._mail_money_send_button.get_global_rect()), layout.money_form[3],
		"发送按钮与触摸命中区一致")
	assert_eq(paint.mail_balance, 245)
	assert_eq(UiWindows.top(0).window_size, Vector2i(209, 141))


func test_mail_window_bodies_clip_without_clipping_footers() -> void:
	var context := _context()
	var page: Node2D = load(MailView.SCENE_PATH).instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	var cases := [
		[Mail.Page.HOME, 0, page._home_clip, page.get_node("Frame")],
		[Mail.Page.INBOX, 0, page._inbox_clip, page.get_node("Frame")],
		[Mail.Page.FORM, 0, page._form_clip, page.get_node("FormFrame")],
		[Mail.Page.FORM, 1, page._money_clip, page.get_node("FormFrame")],
		[Mail.Page.FORM, 2, page._gift_clip, page.get_node("FormFrame")],
	]
	for test_case: Array in cases:
		var paint: Dictionary = context._paint(0.0)
		paint.mail_page = test_case[0]
		paint.mail_kind = test_case[1]
		var body_clip: Control = test_case[2]
		var clip: Control = body_clip.get_parent().get_parent()
		var body: Control = body_clip.get_child(0)
		var original_size := body.size
		for state in [UI.WINDOW_PHASE.BAR_FADED, UI.WINDOW_PHASE.CLOSING_BODY]:
			paint.window_state = state
			page.present(paint)
			var frame: Control = test_case[3]
			frame.advance_transition(0.075)
			assert_almost_eq(frame.phase_fraction(), 0.5, 0.01)
			assert_true(frame.is_ancestor_of(clip))
			assert_true(clip.clip_contents)
			assert_almost_eq(clip.get_global_rect().end.y,
				frame.window_rect().end.y + frame.get_node("Bounds/Body").offset_bottom, 0.01)
			assert_eq(body.size, original_size)
			assert_true(frame.get_node("Bounds/FooterRight").get_parent() == frame.get_node("Bounds"))
			frame.advance_transition(1.0)
		paint.window_state = UI.WINDOW_PHASE.STABLE
		page.present(paint)
		assert_true(body_clip.is_visible_in_tree())
		assert_eq(page.presentation_window(), test_case[3])
		var hidden_frame := "Frame"
		if test_case[3] == page.get_node("Frame"):
			hidden_frame = "FormFrame"
		assert_false(page.get_node(hidden_frame).visible)

	var paint: Dictionary = context._paint(0.0)
	paint.window_state = UI.WINDOW_PHASE.STABLE
	paint.mail_page = Mail.Page.FORM
	paint.mail_kind = 1
	paint.mail_form_focus = 3
	page.present(paint)
	assert_eq(page.presentation_window().get_node("Bounds/Title").text,
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MAIL_GIFT_MONEY))
	assert_true(page.presentation_window().get_node("Bounds/FooterRight").visible)
	paint.mail_form_focus = 1
	paint.mail_form_editing = true
	page.present(paint)
	assert_false(page.presentation_window().get_node("Bounds/FooterRight").visible)


func test_labeled_field_mounts_arbitrary_right_content() -> void:
	var field := FieldScene.instantiate()
	add_child_autofree(field)
	field.caption = "道具"
	field.content_type = Field.ContentType.ITEM_SELECTION
	var content := Control.new()
	field.set_content(content)
	field.present("", true)
	assert_true(field.is_ancestor_of(content))
	assert_eq(content.position, Vector2.ZERO)
	assert_eq(field.content_type, Field.ContentType.ITEM_SELECTION)
	field.set_content(null)
	assert_null(content.get_parent())
	content.free()


func test_money_form_touch_digit_clear_and_send() -> void:
	var context := _context()
	progress.parameter.moneyBalance = 500
	var mail: RefCounted = context.network_runtime.mail_runtime
	var view = load(PRIME_VIEW_PATH).instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	context.use_view(view)
	view.region_pressed.connect(func(key: int, _repeats: int) -> void: context._dispatch_key(key))
	mail.selected = 1
	context._dispatch_key(TouchCode.Key.OK)
	_finish_mail_close(context)
	context.advance_phases(0.2)
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(200, 90))
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(17, 77))
	assert_eq(mail.recipient, "1")
	_click(Vector2(375, 130))
	assert_eq(mail.recipient, "")
	_digits(mail, context, "01212345678")
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(200, 120))
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(17, 77))
	assert_eq(mail.amount, 1)
	context._dispatch_key(NumberPad.Key.ACCEPT)
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(265, 150))
	assert_eq(context._pending_effects.back().gift, {"kind": "money", "amount": 1})


func test_money_form_rejects_empty_amount_or_changed_balance() -> void:
	var context := _context()
	progress.parameter.moneyBalance = 50
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.selected = 1
	_dispatch(mail, context, TouchCode.Key.OK)
	_digits(mail, context, "01212345678")
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 3)
	assert_true(context._pending_effects.is_empty())
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 1)
	_digits(mail, context, "50")
	progress.parameter.moneyBalance = 25
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 3)
	assert_true(context._pending_effects.is_empty())


func test_claim_refreshes_inbox_after_response() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.selected = 3
	_dispatch(mail, context, TouchCode.Key.OK)
	context._pending_effects.clear()
	context.network_runtime.complete_network_request(context, "mail-list", 200,
		{"messages": [{"id": "cccccccccccccccc", "from": "01112345678",
			"gift": {"kind": "money", "amount": 42}}]})
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.INBOX)
	context.advance_phases(0.2)
	_dispatch(mail, context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	context._dispatch_key(TouchCode.Key.OK)
	context.advance_phases(0.2)
	var result: Dictionary = context.tick(0)
	assert_eq(result.effects.back().action, "mail-claim")
	assert_eq(result.effects.back().mail_id, "cccccccccccccccc")
	context.network_runtime.complete_network_request(context, "mail-claim", 200, {})
	assert_true(context.network_request_pending, "领取完成后刷新邮件列表")
	assert_false(context.network_runtime.transition_pending())
	assert_eq(context._pending_effects.back().action, "mail-list")
	context.network_runtime.complete_network_request(context, "mail-list", 200, {"messages": []})
	assert_eq(context.window_state, UI.WINDOW_PHASE.CLOSING_BODY, "刷新列表后先收起收件箱")
	assert_true(context.network_runtime.transition_pending())
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.INBOX)
	assert_eq(context.window_state, 1, "窗口收完后从相位 1 重开收件箱")


func test_number_pad_has_touch_regions_and_home_is_painted() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	_dispatch(mail, context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	var paint: Dictionary = context._paint(0.0)
	assert_true(paint.network_mail_open)
	assert_false(context.number_pad_active(), "选中字段还未进入编辑")
	context._dispatch_key(UI.NUMBER_PAD_DIGIT_0 + 1)
	assert_eq(mail.recipient, "", "未进入编辑时数字不生效")
	context._dispatch_key(TouchCode.Key.OK)
	paint = context._paint(0.0)
	assert_true(context.number_pad_active())
	assert_eq(mail.page, Mail.Page.FORM)
	assert_gte(MailView.regions(paint).size(), 15)
	context._dispatch_key(context.device_keycode_to_native(KEY_RIGHT))
	assert_eq(mail.cursor, 1)
	context._dispatch_key(NumberPad.Key.DIGIT)
	assert_eq(mail.recipient, "2")
	context._dispatch_key(NumberPad.Key.ACCEPT)
	assert_eq(mail.form_focus, 1, "完成输入后焦点前进")
	var page: Node2D = load(MailView.SCENE_PATH).instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	page.present(paint)
	assert_true(page.visible)
	var layout: Dictionary = page.layout_geometry()
	assert_eq(layout.form[0], Rect2i(107, 60, 185, 26))
	assert_eq(layout.form[1], Rect2i(107, 91, 185, 34))
	assert_eq(layout.form[2], Rect2i(107, 130, 185, 26))


func test_ball_form_selects_directly_and_limits_requested_payment() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	progress.monsters = [{"species": 1, "level": 5, "nativeArguments": [1, 5, 0, -1, 0]}]
	_dispatch(mail, context, TouchCode.Key.OK)
	_digits(mail, context, "01212345678")
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 1)
	assert_eq(mail.page, Mail.Page.MONSTERS)
	assert_eq(mail.ball_slots.size(), 1)
	_dispatch(mail, context, Mail.BALL_KEY_BASE)
	assert_eq(mail.page, Mail.Page.FORM)
	assert_eq(mail.gift.monster.species, 1)
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 2)
	_digits(mail, context, "99999")
	assert_eq(mail.price, 20000)
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 3)
	assert_eq(context._pending_effects.back().price, 20000)
	assert_eq(context._pending_effects.back().recipient_id, "01212345678")


func test_monster_summary_numbers_stay_inside_the_stat_column() -> void:
	var summary: Control = PartySummaryScene.instantiate()
	add_child_autofree(summary)
	summary.configure(AssetCatalog, AssetCatalog.text_messages("common/item_mon.dat"))
	summary.present({"species": 1, "level": 5, "brainCurrent": 0, "brainLimit": 99},
		null, null)
	for width in [134, 120]:
		summary.size.x = width
		await get_tree().process_frame
		await get_tree().process_frame
		for control: Control in summary.find_children("*", "Control", true, false):
			if control.get_script() == AtlasNumber:
				var column := control.get_parent() as Control
				assert_true(column.get_global_rect().encloses(control.get_global_rect()),
					"赠送表单／附件行的数值必须留在属性列内，不能继承数字预设的默认宽度")


func test_ball_picker_reuses_party_and_maps_filtered_members() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	progress.monsters = []
	for level in range(5, 13):
		progress.monsters.append(
			{"species": 1, "level": level, "nativeArguments": [1, level, 0, -1, 0], "nickname": 0})
	progress.partyOrder = [0]
	_dispatch(mail, context, TouchCode.Key.OK)
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 1)
	context.advance_phases(0.2)
	var page: Node2D = load(MailView.SCENE_PATH).instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	page.present(context._paint(0.0))
	assert_eq(page.ball_picker.party_page.get_script(), PartyScript)
	assert_eq(page.ball_picker._party_display_members(), [1, 2, 3, 4, 5, 6, 7])
	assert_eq(page.ball_picker.story_progress.monsters[1].level, 6)
	assert_eq(UiWindows.top(0).window_size, Vector2i(228, 214))
	context._dispatch_key(context.device_keycode_to_native(KEY_0))
	page.present(context._paint(0.0))
	assert_true(page.ball_picker.party_equipment_display_open)
	context._dispatch_key(TouchCode.Pad.DOWN)
	assert_eq(mail.selected, 6)
	page.present(context._paint(0.0))
	assert_eq(page.ball_picker.selected_party_member_index, 6)
	context._dispatch_key(Mail.BALL_KEY_BASE + 1)
	assert_eq(mail.selected, 7)
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.MONSTERS)
	context._dispatch_key(Mail.BALL_KEY_BASE)
	assert_eq(mail.monster_index, 7)
	assert_eq(mail.gift.monster.level, 12)


func test_ball_picker_empty_slot_cannot_be_confirmed() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	progress.monsters = []
	var page: Node2D = load(MailView.SCENE_PATH).instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	_dispatch(mail, context, TouchCode.Key.OK)
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 1)
	context.advance_phases(0.2)
	page.present(context._paint(0.0))
	context._dispatch_key(Mail.BALL_KEY_BASE + 2)
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.MONSTERS)
	assert_eq(mail.selected, 2)
	page.present(context._paint(0.0))
	assert_eq(page.ball_picker.selected_party_member_index, 2)
	context._dispatch_key(TouchCode.Key.BACK)
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.FORM)


func test_touch_digit_and_ball_are_activated_once() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	progress.monsters = [{"species": 1, "level": 5, "nativeArguments": [1, 5, 0, -1, 0]}]
	var view = load(PRIME_VIEW_PATH).instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	context.use_view(view)
	view.region_pressed.connect(func(key: int, _repeats: int) -> void: context._dispatch_key(key))
	_dispatch(mail, context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(200, 70))
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(17, 77))
	assert_eq(mail.recipient, "1")
	context._dispatch_key(NumberPad.Key.ACCEPT)
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(200, 114))
	assert_eq(mail.page, Mail.Page.FORM)
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.MONSTERS)
	context.advance_phases(0.2)
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(200, 218))
	assert_true(mail.equipment_open)
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(113, 55))
	assert_eq(mail.page, Mail.Page.MONSTERS)
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.FORM)
	assert_eq(mail.monster_index, 0)
	view.present(context._paint(0.0))


func test_mail_windows_open_in_phases_and_ignore_input_until_stable() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	progress.monsters = [{"species": 1, "level": 5, "nativeArguments": [1, 5, 0, -1, 0]}]
	var view = load(PRIME_VIEW_PATH).instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	context.use_view(view)
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.HOME)
	assert_eq(context.window_state, -1, "先收起邮箱主窗")
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.FORM)
	assert_eq(context.window_state, 1)
	var paint: Dictionary = context._paint(0.0)
	view.present(paint)
	assert_true(MailView.regions(paint).is_empty())
	var window: Control = UiWindows.top(0)
	assert_not_null(window)
	if window != null:
		assert_eq(window.window_size, Vector2i(209, 180))
		assert_eq(window.phase, 1)
	context._dispatch_key(UI.NUMBER_PAD_DIGIT_0 + 1)
	assert_eq(mail.recipient, "")
	context.advance_phases(0.05)
	assert_eq(context.window_state, 2)
	view.present(context._paint(0.0))
	window = UiWindows.top(0)
	assert_not_null(window)
	if window != null:
		assert_eq(window.window_size, Vector2i(209, 180))
		assert_eq(window.phase, 2)
	context.advance_phases(0.15)
	assert_eq(context.window_state, 4)
	context._dispatch_key(TouchCode.Key.OK)
	context._dispatch_key(UI.NUMBER_PAD_DIGIT_0 + 1)
	assert_eq(mail.recipient, "1")
	context._dispatch_key(TouchCode.Key.OK)
	context._dispatch_key(Mail.FIELD_KEY_BASE + 1)
	assert_eq(mail.page, Mail.Page.FORM)
	assert_eq(context.window_state, -1)
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.MONSTERS)
	assert_eq(context.window_state, 1)
	context._dispatch_key(Mail.BALL_KEY_BASE)
	assert_eq(mail.page, Mail.Page.MONSTERS)
	context.advance_phases(0.2)
	context._dispatch_key(Mail.BALL_KEY_BASE)
	assert_eq(mail.page, Mail.Page.MONSTERS)
	assert_eq(context.window_state, -1)
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.FORM)
	assert_eq(context.window_state, 1)
	context.advance_phases(0.2)
	context._dispatch_key(TouchCode.Key.BACK)
	assert_eq(mail.page, Mail.Page.FORM)
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.HOME)
	assert_eq(context.window_state, 1)


func test_mail_list_response_opens_inbox_with_transition() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.selected = 3
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.HOME)
	assert_eq(context.window_state, -1)
	assert_false(context.network_request_pending)
	_finish_mail_close(context)
	assert_true(context.network_request_pending)
	context.network_runtime.complete_network_request(context, "mail-list", 200,
		{"messages": [{"id": "cccccccccccccccc", "from": "01112345678",
			"gift": {"kind": "money", "amount": 42}}]})
	assert_eq(mail.page, Mail.Page.INBOX)
	assert_eq(context.window_state, 1)
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.INBOX)
	context.advance_phases(0.2)
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.INBOX)
	assert_eq(mail.modal_action, Mail.ModalAction.CLAIM)
	assert_eq(context.modal_state, 1)


func _click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		get_tree().root.push_input(event, true)


func test_paid_claim_requires_balance_and_shows_payment() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.page = Mail.Page.INBOX
	mail.entries = [{"id": "cccccccccccccccc", "from": "01112345678",
		"gift": {"kind": "monster", "monster": {"species": 1, "level": 5}},
		"price": 50}]
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.INBOX)
	context.warning_kind = 0
	context.warning_state = 0
	progress.parameter.moneyBalance = 50
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.INBOX)
	assert_eq(mail.modal_action, Mail.ModalAction.CLAIM)
	var paint := {}
	mail.paint(context, paint)
	assert_true("付款 50 G" in paint.mail_modal_text)
	context.advance_phases(0.2)
	context._dispatch_key(TouchCode.Key.OK)
	context.advance_phases(0.2)
	var result: Dictionary = context.tick(0)
	assert_eq(result.effects.back().price, 50)


func test_high_grade_selection_requires_item_and_confirmation() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var species := -1
	for definition: MonsterDefinition in catalog.monsters:
		if definition.attribute_entry > 3:
			species = definition.id
			break
	assert_gte(species, 0)
	if species < 0:
		return
	progress.monsters = [{"species": species, "level": 5,
		"nativeArguments": [species, 5, 0, -1, 0]}]
	_dispatch(mail, context, TouchCode.Key.OK)
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 1)
	_dispatch(mail, context, Mail.BALL_KEY_BASE)
	assert_eq(mail.page, Mail.Page.MONSTERS)
	progress.inventory["7022"] = 1
	_dispatch(mail, context, Mail.BALL_KEY_BASE)
	assert_eq(mail.page, Mail.Page.CONFIRM_BALL)
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.FORM)


func test_daily_gift_uses_server_preview_for_send() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.selected = 2
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_eq(context._pending_effects.back().action, "mail-present")
	context._pending_effects.clear()
	context.network_runtime.complete_network_request(context, "mail-present", 200,
		{"day": "2026-203", "available": true, "gift": {"kind": "item", "id": 1003, "quantity": 10}})
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.FORM)
	assert_eq(context.window_state, 1)
	context.advance_phases(0.2)
	var page: Node2D = load(MailView.SCENE_PATH).instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	page.present(context._paint(0.0))
	assert_false(page._gift_name.text.is_empty())
	assert_eq(UiWindows.top(0).window_size, Vector2i(209, 149))
	var layout: Dictionary = page.layout_geometry()
	assert_eq(layout.gift_form[0], Rect2i(107, 75, 185, 26))
	assert_eq(layout.gift_form[1], Rect2i(107, 106, 185, 34))
	assert_eq(layout.gift_form[3], Rect2i(242, 145, 49, 22))
	_digits(mail, context, "01212345678")
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 1)
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_eq(mail.page, Mail.Page.FORM)
	assert_eq(mail.gift, {"kind": "item", "id": 1003, "quantity": 10})
	_dispatch(mail, context, TouchCode.Pad.DOWN)
	assert_eq(mail.form_focus, 3)
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_eq(context._pending_effects.back().present_day, "2026-203")
	assert_eq(context._pending_effects.back().gift, {"kind": "item", "id": 1003, "quantity": 10})


func test_daily_money_gift_preserves_preview_and_can_return() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.selected = 2
	_dispatch(mail, context, TouchCode.Key.OK)
	context._pending_effects.clear()
	context.network_runtime.complete_network_request(context, "mail-present", 200,
		{"day": "2026-204", "available": true, "gift": {"kind": "money", "amount": 2000}})
	_finish_mail_close(context)
	context.advance_phases(0.2)
	var page: Node2D = load(MailView.SCENE_PATH).instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	page.present(context._paint(0.0))
	assert_eq(page._gift_name.text, AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MONEY_LABEL))
	_digits(mail, context, "01212345678")
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 3)
	assert_eq(context._pending_effects.back().gift, {"kind": "money", "amount": 2000})
	assert_eq(context._pending_effects.back().present_day, "2026-204")
	mail.form_focus = 1
	_dispatch(mail, context, TouchCode.Key.BACK)
	assert_eq(mail.page, Mail.Page.HOME)


func test_daily_gift_touch_item_does_not_open_inventory() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	var view = load(PRIME_VIEW_PATH).instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	context.use_view(view)
	view.region_pressed.connect(func(key: int, _repeats: int) -> void: context._dispatch_key(key))
	mail.selected = 2
	context._dispatch_key(TouchCode.Key.OK)
	_finish_mail_close(context)
	context.network_runtime.complete_network_request(context, "mail-present", 200,
		{"day": "2026-203", "available": true, "gift": {"kind": "item", "id": 1003, "quantity": 10}})
	_finish_mail_close(context)
	context.advance_phases(0.2)
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(200, 85))
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(17, 77))
	assert_eq(mail.recipient, "1")
	context._dispatch_key(TouchCode.Key.BACK)
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(200, 120))
	assert_eq(mail.page, Mail.Page.FORM)
	assert_eq(mail.form_focus, 1)
	context._dispatch_key(Mail.FIELD_KEY_BASE)
	_digits(mail, context, "01212345678")
	view.present(context._paint(0.0))
	await get_tree().process_frame
	_click(Vector2(270, 155))
	assert_eq(context._pending_effects.back().gift, {"kind": "item", "id": 1003, "quantity": 10})


func test_native_mail_footer_styles_and_hit_regions() -> void:
	var context := _context()
	var page: Node2D = load(MailView.SCENE_PATH).instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	var paint: Dictionary = context._paint(0.0)
	paint.window_state = UI.WINDOW_PHASE.STABLE
	paint.mail_entries = []
	for id in [Mail.Page.HOME, Mail.Page.INBOX]:
		paint.mail_page = id
		_check_mail_keys(page, paint, true, true)
	paint.mail_page = Mail.Page.FORM
	for kind in [0, 1, 2]:
		paint.mail_kind = kind
		for focus in [0, 1, 2, 3]:
			if kind != 0 and focus == 2:
				continue
			paint.mail_form_focus = focus
			var numeric: bool = focus == 0 or (kind == 0 and focus == 2) or (kind == 1 and focus == 1)
			paint.mail_form_editing = false
			_check_mail_keys(page, paint, not numeric, not numeric)
			if numeric:
				paint.mail_form_editing = true
				_check_mail_keys(page, paint, false, false)
	paint.mail_page = Mail.Page.MONSTERS
	paint.mail_kind = 0
	_check_mail_keys(page, paint, false, false)


func _check_mail_keys(page: Node2D, paint: Dictionary, ok: bool, back: bool) -> void:
	page.present(paint)
	var window: Control = page.presentation_window()
	var hits := MailView.regions(paint)
	var outside: Dictionary = MailView.geometry().touch_keys
	for key in [TouchCode.Key.OK, TouchCode.Key.BACK]:
		var left: bool = key == TouchCode.Key.OK
		var slot: int = window.FooterSlot.LEFT if left else window.FooterSlot.RIGHT
		var expected := ok if left else back
		var label := str([paint.mail_page, paint.get("mail_kind"), paint.get("mail_form_focus"), key])
		assert_eq(window.footer_available(slot), expected, label)
		var button := "Confirm" if left else "Clear"
		assert_eq(page.get_node("TouchKeys/InteractionLayer/" + button).is_visible_in_tree(), not expected, label)
		var buttons := hits.filter(func(hit: Dictionary): return hit.key == key)
		var rect: Rect2i = window.footer_rect(slot) if expected else outside[key]
		assert_true(buttons.any(func(hit: Dictionary):
			return Rect2i(hit.x, hit.y, hit.width, hit.height) == rect), label)
		var inactive: Rect2i = outside[key] if expected else window.footer_rect(slot)
		assert_false(buttons.any(func(hit: Dictionary):
			return Rect2i(hit.x, hit.y, hit.width, hit.height) == inactive), label)


func test_form_back_region_is_hidden_during_number_input() -> void:
	for kind in range(3):
		for focus in [0, 1, 2, 3]:
			if kind != 0 and focus == 2:
				continue
			var numeric: bool = focus == 0 or (kind == 0 and focus == 2) or (kind == 1 and focus == 1)
			var paint := {"mail_page": Mail.Page.FORM, "mail_kind": kind,
				"mail_form_focus": focus, "mail_form_editing": numeric, "window_state": 4}
			var layout: Dictionary = MailView.geometry()
			var back: Rect2i = layout.form_back
			if kind == 1:
				back = layout.money_form_back
			elif kind == 2:
				back = layout.gift_form_back
			assert_eq(_has_back_region(MailView.regions(paint), back), not numeric)


func _has_back_region(regions: Array, back: Rect2i) -> bool:
	var found := false
	for region: Dictionary in regions:
		if region.key == TouchCode.Key.BACK and \
				Rect2i(region.x, region.y, region.width, region.height) == back:
			found = true
	return found


func test_warning_close_does_not_restart_on_repeated_input() -> void:
	var context := _context()
	context.set_warning(1, "赠送成功。")
	context.tick(0.2)
	assert_eq(context.warning_state, 4)
	context._dispatch_key(TouchCode.Key.OK)
	context.tick(0.06)
	assert_eq(context.warning_state, -2)
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(context.warning_state, -2)
	context.tick(0.1)
	context.tick(0.0)
	assert_eq(context.warning_state, 0)


func test_send_success_warning_closes_once() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	progress.parameter.moneyBalance = 100
	mail.selected = 1
	context._dispatch_key(TouchCode.Key.OK)
	_finish_mail_close(context)
	context.advance_phases(0.2)
	_digits(mail, context, "01212345678")
	_dispatch(mail, context, Mail.FIELD_KEY_BASE + 1)
	_digits(mail, context, "25")
	context._dispatch_key(Mail.FIELD_KEY_BASE + 3)
	assert_eq(context._pending_effects.back().action, "mail-send")
	context.network_runtime.complete_network_request(context, "mail-send", 201, {})
	_finish_mail_close(context)
	assert_eq(mail.page, Mail.Page.HOME)
	context.tick(0.2)
	assert_eq(context.warning_state, 4)
	context._dispatch_key(TouchCode.Key.OK)
	var phases: Array[int] = []
	for _step in 3:
		var result: Dictionary = context.tick(0.051)
		phases.append(int(result.paint.warning_state))
	assert_eq(phases, [-2, -3, -4])
	context.tick(0.0)
	assert_eq(context.warning_kind, 0)


func test_delete_requires_confirmation_and_targets_selected_mail() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.page = Mail.Page.INBOX
	mail.entries = [{"id": "cccccccccccccccc", "from": "01112345678",
		"gift": {"kind": "money", "amount": 42}}]
	_dispatch(mail, context, UI.PanelKey.MIDDLE)
	assert_eq(mail.page, Mail.Page.INBOX)
	assert_eq(mail.modal_action, Mail.ModalAction.DELETE)
	assert_true(context._pending_effects.is_empty())
	context.advance_phases(0.2)
	context._dispatch_key(TouchCode.Pad.LEFT)
	context._dispatch_key(TouchCode.Key.OK)
	context.advance_phases(0.2)
	var result: Dictionary = context.tick(0)
	assert_eq(result.effects.back().action, "mail-delete")
	assert_eq(result.effects.back().mail_id, "cccccccccccccccc")


func test_inbox_rows_present_all_gift_types_and_sender() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var item_names: Dictionary = AssetCatalog.text_messages("common/item_basic.dat").duplicate()
	item_names.merge(AssetCatalog.text_messages("common/item_skill.dat"))
	var row := MailGiftRowScene.instantiate()
	add_child_autofree(row)
	row.configure(AssetCatalog, catalog, item_names, AssetCatalog.text_messages("common/item_mon.dat"))
	assert_eq(MailGiftRow.display_sender("01212345678"), "012-XXXX-5678")
	row.present_message({"from": "01212345678", "gift": {"kind": "money", "amount": 50}}, true)
	assert_true("50" in row._item_text.text)
	assert_false(row._monster.visible)
	row.present_message({"from": "01212345678", "gift": {"kind": "item", "id": 1003, "quantity": 10}}, false)
	assert_false(row._item_text.text.is_empty())
	assert_false(row._monster.visible)
	row.present_message({"from": "01212345678", "gift": {"kind": "monster",
		"monster": {"species": 1, "level": 5, "nativeArguments": [1, 5, 0, -1, 0]}}}, false)
	assert_true(row._monster.visible)


func test_mailbox_monster_row_aligns_left_group_and_centers_stats() -> void:
	var rows := VBoxContainer.new()
	rows.size = Vector2(189.0, 34.0)
	add_child_autofree(rows)
	var inbox_row: MailGiftRow = MailGiftRowScene.instantiate()
	rows.add_child(inbox_row)
	await get_tree().process_frame
	await get_tree().process_frame
	var summary: PartySummary = inbox_row._monster as PartySummary
	var row_position: Vector2 = inbox_row.get_global_rect().position
	assert_eq(summary.get_global_rect(),
		Rect2(row_position + Vector2(1.0, 0.0), Vector2(120.0, 34.0)),
		"精灵摘要由独立满行高容器布局")
	assert_eq([
		summary._icon.get_global_rect().position,
		summary._nickname.get_global_rect().position,
		summary._name.get_global_rect().position,
	], [
		row_position + Vector2(2.0, 2.0),
		row_position + Vector2(33.0, 5.0),
		row_position + Vector2(33.0, 19.0),
	], "邮箱实例左侧图标和名称使用实排后的行内坐标")
	var stats_center_y: float = summary._stats.get_global_rect().get_center().y
	var stats_content_center_y: float = (summary._level.get_global_rect().position.y +
		summary._brain.get_global_rect().end.y) / 2.0
	assert_almost_eq(stats_content_center_y, stats_center_y, 0.01,
		"邮箱实例的属性内容在属性列中垂直居中")


func test_mail_recipient_display_groups_edits_and_keeps_canonical_id() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.page = Mail.Page.RECIPIENT
	mail.kind = 1
	mail.number_input.focus(true)
	_dispatch(mail, context, TouchCode.Key.OK)
	for digit in "01212345678":
		_dispatch(mail, context, UI.NUMBER_PAD_DIGIT_0 + int(digit))
	var page: Node2D = load(MailView.SCENE_PATH).instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	page.present(context._paint(0.0))
	var full_input := str(page._mail_home_input_text.get("text"))
	_dispatch(mail, context, NumberPad.Key.DELETE)
	page.present(context._paint(0.0))
	var partial_input := str(page._mail_home_input_text.get("text"))
	_dispatch(mail, context, NumberPad.Key.DIGIT)
	_dispatch(mail, context, TouchCode.Key.OK)
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_eq(mail.recipient, "01212345678", "删除与数字键盘光标操作只编辑原始数字")
	mail.page = Mail.Page.FORM
	page.present(context._paint(0.0))
	var recipient_field: Field = page._mail_money_recipient_box as Field
	var form_recipient := str(recipient_field._value.get("text"))
	mail.page = Mail.Page.CONFIRM_SEND
	mail.gift = {"kind": "money", "amount": 50}
	var confirmation := str(context._paint(0.0).mail_prompt)
	assert_eq([full_input, partial_input, form_recipient], [
		"收件人编号: 012-1234-5678",
		"收件人编号: 012-123-4567",
		"012-1234-5678",
	], "完整输入、删除后的部分输入及表单显示均按手机号分组")
	assert_true("012-1234-5678" in confirmation, "确认提示也只格式化显示")


func test_inbox_five_rows_scroll_and_confirmation_overlays_list() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.page = Mail.Page.INBOX
	for index in 6:
		mail.entries.append({"id": "%016x" % (index + 1), "from": "01212345678",
			"gift": {"kind": "money", "amount": index + 1}})
	mail.selected = 5
	var view = load(PRIME_VIEW_PATH).instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	context.use_view(view)
	var paint: Dictionary = context._paint(0.0)
	view.present(paint)
	assert_eq(paint.mail_first, 1)
	assert_eq(paint.mail_entries.size(), 5)
	var layout: Dictionary = MailView.geometry()
	assert_eq(layout.inbox_rows[0], Rect2i(99, 33, 189, 34))
	assert_eq(layout.inbox_rows[4], Rect2i(99, 177, 189, 34))
	context._dispatch_key(TouchCode.Key.OK)
	paint = context._paint(0.0)
	view.present(paint)
	assert_eq(paint.mail_page, Mail.Page.INBOX)
	assert_eq(paint.mail_entries.size(), 5)
	assert_eq(paint.mail_modal_action, Mail.ModalAction.CLAIM)
	assert_eq(paint.mail_modal_text, "要接受吗？")


func test_empty_inbox_and_cancelled_confirmation() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.page = Mail.Page.INBOX
	var paint: Dictionary = context._paint(0.0)
	assert_eq(paint.mail_prompt, "没有礼物")
	assert_eq(MailView.regions(paint).map(func(hit: Dictionary): return hit.key),
		[TouchCode.Key.OK, TouchCode.Key.BACK])
	_dispatch(mail, context, TouchCode.Key.OK)
	assert_true(context.tick(0).effects.is_empty(), "空收件箱确认不发领取请求")
	assert_eq(mail.page, Mail.Page.INBOX)
	mail.entries.append({"id": "cccccccccccccccc", "from": "01212345678",
		"gift": {"kind": "money", "amount": 10}})
	_dispatch(mail, context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	context._dispatch_key(TouchCode.Key.BACK)
	context.advance_phases(0.2)
	assert_true(context.tick(0).effects.is_empty())
	assert_eq(mail.page, Mail.Page.INBOX)


func test_inbox_row_touch_selects_then_opens_confirmation() -> void:
	var context := _context()
	var mail: RefCounted = context.network_runtime.mail_runtime
	mail.page = Mail.Page.INBOX
	for index in 2:
		mail.entries.append({"id": "%016x" % (index + 1), "from": "01212345678",
			"gift": {"kind": "money", "amount": index + 1}})
	var view = load(PRIME_VIEW_PATH).instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	context.use_view(view)
	view.region_pressed.connect(func(key: int, _repeats: int) -> void: context._dispatch_key(key))
	view.present(context._paint(0.0))
	await get_tree().process_frame
	view.present(context._paint(0.0))
	_click(Vector2(150, 86))
	assert_eq(mail.selected, 1)
	view.present(context._paint(0.0))
	_click(Vector2(150, 86))
	assert_eq(mail.modal_action, Mail.ModalAction.CLAIM)
