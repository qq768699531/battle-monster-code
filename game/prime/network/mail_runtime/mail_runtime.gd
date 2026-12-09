extends RefCounted
## 邮箱页面状态与事务请求；存档结算由 entry 的邮箱事务处理。
## 切页等待旧窗口收起；领取后的列表回包会让收件箱完整收起并重开。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const NumericInput = preload("res://engine/input/numeric_input.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const Transaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const MarketRuntime = preload("res://game/prime/network/market_runtime/market_runtime.gd")
const LabeledField = preload("res://engine/ui/labeled_field/labeled_field.gd")
const MailTransactionRuntime = preload("res://game/prime/network/mail_transaction_runtime/mail_transaction_runtime.gd")

enum Page { HOME, RECIPIENT, AMOUNT, MONSTERS, INBOX, CONFIRM_SEND, CONFIRM_CLAIM, CONFIRM_DELETE, FORM, CONFIRM_BALL }
const VISIBLE_ROWS := 5
enum ModalAction { NONE, CLAIM, DELETE }
const FIELD_KEY_BASE := 200
const BALL_KEY_BASE := 210
const BALLS_PER_ROW := 6
const EQUIPMENT_KEY := 220

var page := Page.HOME
var selected := 0
var cursor := 0
var input := ""
var recipient := ""
var kind := 0
var gift := {}
var present_day := ""
var entries: Array = []
var monster_indices: Array[int] = []
var monster_index := -1
var gift_cost := ""
var quarantined := 0
var form_focus := 0
var form_state := NumericInput.State.INACTIVE
var form_editing: bool:
	get: return form_state == NumericInput.State.EDITING
var _form_edit_base: Variant
var number_state := NumericInput.State.INACTIVE
var number_submit_selected := false
var _number_edit_base := ""
var price := 0
var amount := 0
var ball_slots: Array = []
var equipment_open := false
var modal_action := ModalAction.NONE
var modal_confirmed := false
var _claim_refresh_pending := false


func open() -> void:
	page = Page.HOME
	selected = 0
	input = ""
	entries.clear()
	quarantined = 0
	modal_action = ModalAction.NONE
	modal_confirmed = false
	_claim_refresh_pending = false
	form_state = NumericInput.State.INACTIVE
	number_state = NumericInput.State.INACTIVE
	number_submit_selected = false


func run(context: RefCounted) -> void:
	if modal_action != ModalAction.NONE and context.modal_state == -4:
		var action := modal_action
		modal_action = ModalAction.NONE
		if modal_confirmed and selected < entries.size():
			var message: Dictionary = entries[selected]
			var request_action := "mail-delete"
			if action == ModalAction.CLAIM:
				request_action = "mail-claim"
			_send(context, request_action,
				{"mail_id": message.id, "gift": message.gift,
					"price": int(message.get("price", 0))})
		modal_confirmed = false


func _change_page(context: RefCounted, next: Page) -> void:
	if page == next:
		return
	context.network_runtime.switch_after_close(context, _commit_page.bind(context, next))


func _commit_page(context: RefCounted, next: Page) -> void:
	page = next
	form_state = NumericInput.State.INACTIVE
	number_state = NumericInput.State.INACTIVE
	number_submit_selected = false
	if page == Page.FORM:
		_sync_form_state()
	elif page in [Page.RECIPIENT, Page.AMOUNT]:
		number_state = NumericInput.State.SELECTED
		cursor = 0
	context.window_state = 1
	context._clear_input()


func number_pad_active() -> bool:
	return (page in [Page.RECIPIENT, Page.AMOUNT] and number_state == NumericInput.State.EDITING) or \
		(page == Page.FORM and form_editing and _form_number_focus())


func _form_number_focus() -> bool:
	return _form_content_type() in [LabeledField.ContentType.RECIPIENT_ID, LabeledField.ContentType.MONEY]


func _form_content_type() -> int:
	if form_focus == 0:
		return LabeledField.ContentType.RECIPIENT_ID
	if form_focus == 1 and kind == 0:
		return LabeledField.ContentType.MONSTER_SELECTION
	if form_focus == 1 and kind == 2:
		return LabeledField.ContentType.ITEM_SELECTION
	var money_focus := 1
	if kind == 0:
		money_focus = 2
	if form_focus == money_focus:
		return LabeledField.ContentType.MONEY
	return LabeledField.ContentType.DISPLAY


func _send(context: RefCounted, action: String, parameters: Dictionary = {}) -> void:
	context.network_request_pending = true
	var effect := {"kind": "local-service-request", "action": action,
		"slot": context.save_slot_selected}
	effect.merge(parameters)
	context._pending_effects.append(effect)
	context._clear_input()


func complete(context: RefCounted, operation: String, status: int, payload: Dictionary) -> void:
	if status not in [200, 201]:
		if operation == "mail-list":
			_claim_refresh_pending = false
		context.set_warning(1, str(payload.get("message", "邮箱连接失败。")))
		return
	match operation:
		"mail-present":
			if not payload.get("available") is bool or not payload.get("day") is String or \
					not Transaction.valid_gift(payload.get("gift")) or \
					payload.gift.kind not in ["money", "item"]:
				context.set_warning(1, "每日礼物响应无效。")
				return
			if not payload.available:
				context.set_warning(1, "今天的礼物已经赠送。")
				return
			gift = Story.normalize_integer_types(payload.gift)
			present_day = payload.day
			_change_page(context, Page.FORM)
			form_focus = 0
			recipient = ""
			cursor = 0
		"mail-list":
			var reopen_after_claim := _claim_refresh_pending
			_claim_refresh_pending = false
			if not payload.get("messages") is Array or \
					not Transaction._integer(payload.get("quarantined", 0), 0, 2147483647):
				context.set_warning(1, "邮件列表响应无效。")
				return
			var messages: Array = Story.normalize_integer_types(payload.messages)
			for message: Variant in messages:
				if not message is Dictionary or not MarketTransaction._hex(message.get("id"), 16) \
						or not message.get("from") is String or not IslandId.is_valid(message.from) \
						or not Transaction.valid_gift(message.get("gift")) \
						or not Transaction._integer(message.get("price", 0), 0, Transaction.MAX_PRICE) \
						or (int(message.get("price", 0)) > 0 and message.gift.kind != "monster"):
					context.set_warning(1, "邮件列表包含无效附件。")
					return
				if message.gift.kind == "monster" and \
						(not Story.valid_monster(message.gift.monster) or \
						not message.gift.monster.get("level") is int or message.gift.monster.level <= 0):
					context.set_warning(1, "邮件列表包含无效精灵。")
					return
			entries = messages.duplicate(true)
			quarantined = int(payload.get("quarantined", 0))
			selected = clampi(selected, 0, maxi(entries.size() - 1, 0))
			if reopen_after_claim:
				# 领取后仍在收件箱；强制走通用窗口收起，再由提交回调重开。
				context.network_runtime.switch_after_close(context,
					_commit_page.bind(context, Page.INBOX))
			else:
				_change_page(context, Page.INBOX)
		"mail-send":
			_change_page(context, Page.HOME)
			selected = kind
			context.set_warning(1, "赠送成功。")
		"mail-claim":
			_claim_refresh_pending = true
			_send(context, "mail-list")
		"mail-delete":
			_send(context, "mail-list")


func _begin_recipient(context: RefCounted) -> void:
	_change_page(context, Page.RECIPIENT)
	input = ""
	cursor = 0


func dispatch(context: RefCounted, key: int) -> bool:
	if page == Page.HOME:
		if key == TouchCode.Key.BACK:
			return false
		if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			var step := 1
			if key == TouchCode.Pad.UP:
				step = -1
			selected = posmod(selected + step, 4)
		elif key == TouchCode.Key.OK:
			kind = selected
			gift = {}
			present_day = ""
			gift_cost = ""
			if kind == 3:
				selected = 0
				context.network_runtime.switch_after_close(context, _send.bind(context, "mail-list"))
			elif kind == 2:
				context.network_runtime.switch_after_close(context, _send.bind(context, "mail-present"))
			else:
				_change_page(context, Page.FORM)
				form_focus = 0
				recipient = ""
				price = 0
				amount = 0
				monster_index = -1
				cursor = 0
		return true
	if page == Page.FORM:
		_dispatch_form(context, key)
		return true
	if page in [Page.RECIPIENT, Page.AMOUNT]:
		_dispatch_number(context, key)
		return true
	if key == TouchCode.Key.BACK:
		if page == Page.CONFIRM_BALL:
			gift = {}
			monster_index = -1
			_change_page(context, Page.MONSTERS)
		elif page == Page.MONSTERS and kind == 0:
			_change_page(context, Page.FORM)
			form_focus = 1
		else:
			_change_page(context, Page.HOME)
			selected = kind
		return true
	if page in [Page.INBOX, Page.MONSTERS]:
		_dispatch_list(context, key)
		return true
	if key == TouchCode.Key.OK:
		match page:
			Page.CONFIRM_BALL:
				_change_page(context, Page.FORM)
				form_focus = 1
			Page.CONFIRM_SEND:
				_send_confirmed(context)
	return true


func _send_confirmed(context: RefCounted) -> void:
	var parameters := {"recipient_id": recipient, "gift": gift}
	if kind == 0:
		parameters["index"] = monster_index
		parameters["price"] = price
	if kind == 2:
		parameters["present_day"] = present_day
	_send(context, "mail-send", parameters)


func _dispatch_list(context: RefCounted, key: int) -> void:
	var count := monster_indices.size()
	if page == Page.INBOX:
		count = entries.size()
	if page == Page.MONSTERS and key == EQUIPMENT_KEY:
		equipment_open = not equipment_open
	elif page == Page.MONSTERS and key >= BALL_KEY_BASE and key < BALL_KEY_BASE + BALLS_PER_ROW:
		var target := int(selected / BALLS_PER_ROW) * BALLS_PER_ROW + key - BALL_KEY_BASE
		selected = target
		if target < count:
			_select_monster(context)
	elif (count > 0 or page == Page.MONSTERS) and key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN, TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		var step := 1
		if key in [TouchCode.Pad.UP, TouchCode.Pad.LEFT]:
			step = -1
		if page == Page.MONSTERS and key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			step *= BALLS_PER_ROW
		var navigable := count
		if page == Page.MONSTERS:
			navigable = ceili(float(maxi(count, 1)) / BALLS_PER_ROW) * BALLS_PER_ROW
		selected = posmod(selected + step, navigable)
	elif selected < count and key == TouchCode.Key.OK:
		if page == Page.INBOX:
			if int(entries[selected].get("price", 0)) > \
					Story.money_of(context.market_read_progress.call()):
				context.set_warning(1, "金币不足，无法领取此邮件。")
			else:
				_open_modal(context, ModalAction.CLAIM)
		else:
			_select_monster(context)
	elif count > 0 and page == Page.INBOX and key == UI.PanelKey.MIDDLE:
		_open_modal(context, ModalAction.DELETE)


func _open_modal(context: RefCounted, action: ModalAction) -> void:
	modal_action = action
	modal_confirmed = false
	var modal_selection := 1
	if action == ModalAction.CLAIM:
		modal_selection = 0
	context.modal_selection = modal_selection
	context.modal_state = 1
	context._clear_input()


func dispatch_modal(context: RefCounted, key: int) -> void:
	if context.modal_state != 4:
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		context.modal_selection = 1 - int(context.modal_selection)
	elif key in [TouchCode.Key.OK, TouchCode.Key.BACK]:
		modal_confirmed = key == TouchCode.Key.OK and context.modal_selection == 0
		context.modal_state = -1
	context._clear_input()


func _open_monsters(context: RefCounted) -> void:
	var result := MarketRuntime.build_ball_slots(context.market_read_progress.call())
	if not result.ok:
		context.set_warning(1, result.error)
		return
	ball_slots = result.slots
	monster_indices.clear()
	for slot: Dictionary in ball_slots:
		monster_indices.append(slot.index)
	selected = 0
	equipment_open = false
	_change_page(context, Page.MONSTERS)


func _select_monster(context: RefCounted) -> void:
	var progress: Dictionary = context.market_read_progress.call()
	var high_grade := int(ball_slots[selected].grade) > MailTransactionRuntime.FREE_GIFT_GRADE_MAX
	if high_grade:
		var count := 0
		for item_id: Variant in progress.inventory:
			if str(item_id).is_valid_int() and int(item_id) == MailTransactionRuntime.HIGH_GRADE_GIFT_ITEM:
				count += int(progress.inventory[item_id])
		if count < 1:
			context.set_warning(1, "赠送高品级精灵需要道具 7022。")
			return
	monster_index = monster_indices[selected]
	gift = {"kind": "monster", "monster": progress.monsters[monster_index].duplicate(true)}
	gift_cost = ""
	var next_page := Page.FORM
	if high_grade:
		gift_cost = "消耗道具 7022 ×1"
		next_page = Page.CONFIRM_BALL
	_change_page(context, next_page)
	form_focus = 1


func _dispatch_form(context: RefCounted, key: int) -> void:
	if key >= FIELD_KEY_BASE and key < FIELD_KEY_BASE + 4:
		var target := key - FIELD_KEY_BASE
		if kind in [1, 2] and target == 2:
			return
		if form_editing:
			if target == form_focus:
				return
			_cancel_form_edit()
			form_focus = target
			_sync_form_state()
			return
		if target == form_focus and _form_number_focus():
			_begin_form_edit()
			return
		form_focus = target
		_sync_form_state()
		if _form_content_type() == LabeledField.ContentType.MONSTER_SELECTION:
			_open_monsters(context)
		elif form_focus == 3:
			_submit_form(context)
		return
	if form_editing:
		_dispatch_form_number(context, key)
		return
	if key in [TouchCode.Pad.UP, NumberPad.Key.UP, TouchCode.Pad.DOWN, NumberPad.Key.DOWN]:
		var step := 1
		if key in [TouchCode.Pad.UP, NumberPad.Key.UP]:
			step = -1
		form_focus = posmod(form_focus + step, 4)
		if kind in [1, 2] and form_focus == 2:
			form_focus = 3
			if key in [TouchCode.Pad.UP, NumberPad.Key.UP]:
				form_focus = 1
		_sync_form_state()
		return
	if key == TouchCode.Key.BACK:
		_change_page(context, Page.HOME)
		selected = kind
	elif key == TouchCode.Key.OK:
		if _form_number_focus():
			_begin_form_edit()
		elif _form_content_type() == LabeledField.ContentType.MONSTER_SELECTION:
			_open_monsters(context)
		elif form_focus == 3:
			_submit_form(context)


func _begin_form_edit() -> void:
	var transition := NumericInput.transition(form_state, TouchCode.Key.OK)
	if transition.action != NumericInput.Action.BEGIN:
		return
	form_state = transition.state
	if form_focus == 0:
		_form_edit_base = recipient
	elif kind == 0:
		_form_edit_base = price
	else:
		_form_edit_base = amount


func _cancel_form_edit() -> void:
	if form_focus == 0:
		recipient = _form_edit_base
	elif kind == 0:
		price = _form_edit_base
	else:
		amount = _form_edit_base
	form_state = NumericInput.transition(form_state, TouchCode.Key.BACK).state


func _sync_form_state() -> void:
	form_state = NumericInput.State.INACTIVE
	if _form_number_focus():
		form_state = NumericInput.State.SELECTED


func _dispatch_form_number(context: RefCounted, key: int) -> void:
	var transition := NumericInput.transition(form_state, key)
	if transition.action == NumericInput.Action.COMMIT:
		form_state = transition.state
		form_focus += 1
		if kind in [1, 2] and form_focus == 2:
			form_focus = 3
		_sync_form_state()
		return
	if transition.action == NumericInput.Action.CANCEL:
		_cancel_form_edit()
		return
	if key in [NumberPad.Key.UP, NumberPad.Key.DOWN, NumberPad.Key.LEFT, NumberPad.Key.RIGHT]:
		cursor = NumberPad.move_digit(cursor, key)
		return
	if key == NumberPad.Key.DIGIT:
		key = UI.NUMBER_PAD_DIGIT_0 + NumberPad.DIGITS[cursor]
	if key == NumberPad.Key.DELETE:
		if form_focus == 0:
			recipient = recipient.left(-1)
		elif kind == 0:
			price = int(price / 10)
		else:
			amount = int(amount / 10)
		return
	if key >= UI.NUMBER_PAD_DIGIT_0 and key <= UI.NUMBER_PAD_DIGIT_0 + 9:
		var digit := key - UI.NUMBER_PAD_DIGIT_0
		cursor = NumberPad.DIGITS.find(digit)
		_append_form_digit(context, digit)


func _append_form_digit(context: RefCounted, digit: int) -> void:
	if _form_content_type() == LabeledField.ContentType.RECIPIENT_ID:
		if recipient.length() < 11:
			recipient += str(digit)
	elif kind == 0:
		price = mini(price * 10 + digit, Transaction.MAX_PRICE)
	else:
		amount = mini(amount * 10 + digit, Story.money_of(context.market_read_progress.call()))


func _submit_form(context: RefCounted) -> void:
	if not IslandId.is_valid(recipient):
		context.set_warning(1, "请输入有效的 11 位编号。")
	elif kind == 1:
		if amount < 1:
			context.set_warning(1, "请输入赠送金币数量。")
		elif amount > Story.money_of(context.market_read_progress.call()):
			context.set_warning(1, "金币不足，无法赠送。")
		else:
			gift = {"kind": "money", "amount": amount}
			_send(context, "mail-send", {"recipient_id": recipient, "gift": gift})
	elif kind == 2:
		_send(context, "mail-send", {"recipient_id": recipient, "gift": gift,
			"present_day": present_day})
	elif monster_index < 0 or gift.is_empty():
		context.set_warning(1, "请选择赠送的精灵球。")
	else:
		_send(context, "mail-send", {"recipient_id": recipient, "gift": gift,
			"index": monster_index, "price": price})


func _dispatch_number(context: RefCounted, key: int) -> void:
	if number_submit_selected:
		if key == TouchCode.Key.OK:
			_submit_number(context)
		elif key in [FIELD_KEY_BASE, TouchCode.Key.BACK, TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			number_submit_selected = false
		return
	if key == FIELD_KEY_BASE:
		key = TouchCode.Key.OK
	var transition := NumericInput.transition(number_state, key)
	match transition.action:
		NumericInput.Action.BEGIN:
			_number_edit_base = input
		NumericInput.Action.COMMIT:
			number_submit_selected = true
		NumericInput.Action.CANCEL:
			input = _number_edit_base
		NumericInput.Action.EXIT:
			_change_page(context, Page.HOME)
			selected = kind
	if transition.action != NumericInput.Action.NONE:
		number_state = transition.state
		return
	if number_state != NumericInput.State.EDITING:
		return
	if key in [NumberPad.Key.UP, NumberPad.Key.DOWN, NumberPad.Key.LEFT, NumberPad.Key.RIGHT]:
		cursor = NumberPad.move_digit(cursor, key)
		return
	if key == NumberPad.Key.DIGIT:
		key = UI.NUMBER_PAD_DIGIT_0 + NumberPad.DIGITS[cursor]
	if key == NumberPad.Key.DELETE:
		input = input.left(-1)
		return
	if key >= UI.NUMBER_PAD_DIGIT_0 and key <= UI.NUMBER_PAD_DIGIT_0 + 9:
		cursor = NumberPad.DIGITS.find(key - UI.NUMBER_PAD_DIGIT_0)
		var max_length := 9
		if page == Page.RECIPIENT:
			max_length = 11
		if input.length() < max_length:
			input += str(key - UI.NUMBER_PAD_DIGIT_0)
		return

func _submit_number(context: RefCounted) -> void:
	if page == Page.RECIPIENT:
		if not IslandId.is_valid(input):
			context.set_warning(1, "请输入有效的 11 位编号。")
			return
		recipient = input
		if kind == 1:
			_change_page(context, Page.AMOUNT)
			input = ""
		elif kind == 2:
			_change_page(context, Page.CONFIRM_SEND)
		else:
			var progress: Dictionary = context.market_read_progress.call()
			if not progress.get("monsters") is Array:
				context.set_warning(1, "无法读取精灵球袋。")
				return
			_selectable_monsters(progress)
			selected = 0
			_change_page(context, Page.MONSTERS)
	else:
		if not input.is_valid_int() or int(input) < 1:
			context.set_warning(1, "请输入赠送金币数量。")
			return
		gift = {"kind": "money", "amount": int(input)}
		_change_page(context, Page.CONFIRM_SEND)


func _selectable_monsters(progress: Dictionary) -> void:
	monster_indices.clear()
	var party := SaveData.party_order(progress)
	for index in range(progress.monsters.size()):
		if index not in party:
			monster_indices.append(index)


func paint(context: RefCounted, paint: Dictionary) -> void:
	var first := 0
	var visible_entries: Array = []
	if page == Page.INBOX:
		var count := entries.size()
		first = clampi(selected - VISIBLE_ROWS + 1, 0, maxi(count - VISIBLE_ROWS, 0))
		for index in range(first, mini(first + VISIBLE_ROWS, count)):
			visible_entries.append(entries[index])
	var prompt := ""
	match page:
		Page.RECIPIENT: prompt = "收件人编号"
		Page.AMOUNT: prompt = "赠送金币"
		Page.MONSTERS:
			prompt = "选择赠送的精灵"
			if monster_indices.is_empty():
				prompt = "没有可赠送的精灵"
		Page.INBOX:
			prompt = "收件箱（中键删除）"
			if entries.is_empty():
				prompt = "没有礼物"
		Page.CONFIRM_SEND: prompt = "确认赠送 %s\n给 %s？" % [_gift_text(gift), recipient]
		Page.CONFIRM_BALL: prompt = "赠送高品级精灵\n将消耗道具 7022 ×1，确定？"
	var values := {"mail_page": page, "mail_input": input, "mail_cursor": cursor,
		"mail_number_editing": number_state == NumericInput.State.EDITING,
		"mail_number_submit_selected": number_submit_selected,
		"mail_prompt": prompt, "mail_first": first,
		"mail_entries": visible_entries, "mail_total": entries.size(), "mail_quarantined": quarantined,
		"mail_modal_action": modal_action}
	var modal_text := "确认删除邮件？"
	if modal_action == ModalAction.CLAIM and selected < entries.size():
		var claim_price := int(entries[selected].get("price", 0))
		if claim_price == 0:
			modal_text = "要接受吗？"
		else:
			modal_text = "付款 %d G，确认领取？" % claim_price
	var cost := ""
	if page in [Page.FORM, Page.CONFIRM_SEND]:
		cost = gift_cost
	values.merge({"mail_modal_text": modal_text, "mail_selected": selected, "mail_cost": cost,
		"mail_kind": kind, "mail_form_focus": form_focus, "mail_form_editing": form_editing,
		"mail_recipient": recipient, "mail_price": price,
		"mail_amount": amount})
	var balance := 0
	if page == Page.FORM and kind == 1:
		balance = Story.money_of(context.market_read_progress.call())
	values.merge({"mail_balance": balance, "mail_ball_slots": ball_slots, "mail_gift": gift,
		"mail_monster_index": monster_index})
	var progress: Variant = {}
	if page == Page.MONSTERS:
		progress = context.market_read_progress.call()
	values.merge({"mail_progress": progress, "mail_equipment_open": equipment_open})
	paint.merge(values)


static func _gift_text(value: Dictionary) -> String:
	match value.get("kind"):
		"money": return "金币 %s" % value.amount
		"item": return "道具 %s ×%s" % [value.id, value.quantity]
		"monster": return "精灵 %s Lv.%s" % [value.monster.species, value.monster.level]
	return "未知附件"
