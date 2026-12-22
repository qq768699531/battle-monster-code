extends Node2D
## 邮箱主页（四入口）。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const SCENE_PATH := "res://game/prime/pages/mail_view/mail_view.tscn"
const MailRuntime = preload("res://game/prime/network/mail_runtime/mail_runtime.gd")
const IdPad = preload("res://engine/ui/number_pad/number_pad.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const PartyPresentation = preload("res://game/menu/party/party_presentation.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const BALL_FRAME = preload("res://engine/ui/window_frame/slot_filled.tres")
## Item_datBasic 的金币伪物品（类型 26）使用图标字节 -92，即帧 164。
const MONEY_GIFT_ICON := 164

var last_error := ""
var _catalog: Object
## 原生邮箱首页依次使用消息 325–328。
const BUTTON_IDS: Array[int] = [
	Msg.Id.MAIL_GIFT_BALL, Msg.Id.MAIL_GIFT_MONEY, Msg.Id.MAIL_GIFT_ITEM, Msg.Id.MAIL_RECEIVE,
]
var _names: Dictionary = {}
var _item_names: Dictionary = {}
var _gameplay_catalog: GameplayData
var _missing_gift_item := -1
var _layout: Dictionary = {}
@onready var ball_picker: Control = $BallPicker
@onready var _home_bounds: Control = $Bounds
@onready var _inbox_bounds: Control = $InboxBounds
@onready var _form_bounds: Control = $FormBounds
@onready var _money_bounds: Control = $MoneyBounds
@onready var _gift_bounds: Control = $GiftBounds
@onready var _home_clip: Control = $Bounds/BodyClip
@onready var _inbox_clip: Control = $InboxBounds/BodyClip
@onready var _form_clip: Control = $FormBounds/BodyClip
@onready var _money_clip: Control = $MoneyBounds/BodyClip
@onready var _gift_clip: Control = $GiftBounds/BodyClip
@onready var _ball_details: Control = $FormBounds/BodyClip/Body/BallDetails
@onready var _gift_details: Control = $GiftBounds/BodyClip/Body/ItemDetails
@onready var _gift_icon: Control = $GiftBounds/BodyClip/Body/ItemDetails/Icon
@onready var _gift_name: Control = $GiftBounds/BodyClip/Body/ItemDetails/Name

@onready var _mail_home_buttons: Control = $Bounds/BodyClip/Body/Buttons
@onready var _mail_home_cost: Control = $Bounds/BodyClip/Body/Cost
@onready var _mail_home_detail: Control = $Bounds/BodyClip/Body/Detail
@onready var _mail_home_id_pad: Control = $Bounds/BodyClip/Body/IdPad
@onready var _mail_home_input_text: Control = $Bounds/BodyClip/Body/InputText
@onready var _mail_home_prompt: Control = $Bounds/BodyClip/Body/Prompt
@onready var _mail_form_backdrop: Control = $FormBounds/BodyClip/Body/Backdrop
@onready var _mail_form_ball_box: Control = $FormBounds/BodyClip/Body/BallBox
@onready var _mail_form_price_box: Control = $FormBounds/BodyClip/Body/PriceBox
@onready var _mail_form_recipient_box: Control = $FormBounds/BodyClip/Body/RecipientBox
@onready var _mail_form_send_button: Control = $FormBounds/BodyClip/Body/SendButton
@onready var _mail_gift_backdrop: Control = $GiftBounds/BodyClip/Body/Backdrop
@onready var _mail_gift_item_box: Control = $GiftBounds/BodyClip/Body/ItemBox
@onready var _mail_gift_recipient_box: Control = $GiftBounds/BodyClip/Body/RecipientBox
@onready var _mail_gift_send_button: Control = $GiftBounds/BodyClip/Body/SendButton
@onready var _mail_inbox_backdrop: Control = $InboxBounds/BodyClip/Body/Backdrop
@onready var _mail_inbox_empty: Control = $InboxBounds/BodyClip/Body/Empty
@onready var _mail_inbox_quarantine: Control = $InboxBounds/BodyClip/Body/Quarantine
@onready var _mail_inbox_rows: Control = $InboxBounds/BodyClip/Body/Rows
@onready var _mail_inbox_scrollbar: Control = $InboxBounds/BodyClip/Body/Scrollbar
@onready var _mail_money_amount_box: Control = $MoneyBounds/BodyClip/Body/AmountBox
@onready var _mail_money_backdrop: Control = $MoneyBounds/BodyClip/Body/Backdrop
@onready var _mail_money_balance_box: Control = $MoneyBounds/BodyClip/Body/BalanceBox
@onready var _mail_money_recipient_box: Control = $MoneyBounds/BodyClip/Body/RecipientBox
@onready var _mail_money_send_button: Control = $MoneyBounds/BodyClip/Body/SendButton


func _ready() -> void:
	_layout = geometry()
	$TouchKeys.set_interactive(false)
	$BallPicker.show_accept = false
	$BallPicker.show_back = false
	$FormBounds/BodyClip/Body/BallBox.set_content(_ball_details)
	$GiftBounds/BodyClip/Body/ItemBox.set_content(_gift_details)
	for pair: Array in [[$Frame, _home_bounds, _home_clip], [$Frame, _inbox_bounds, _inbox_clip],
			[$FormFrame, _form_bounds, _form_clip], [$FormFrame, _money_bounds, _money_clip],
			[$FormFrame, _gift_bounds, _gift_clip]]:
		var frame: Control = pair[0]
		frame.set_content(pair[1])
		frame.set_body_content(pair[2])
		(pair[2] as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	_names = catalog.text_messages("common/item_mon.dat")
	for source in ["common/item_basic.dat", "common/item_skill.dat"]:
		_item_names.merge(catalog.text_messages(source))
	_gameplay_catalog = catalog.load_gameplay_catalog()
	if _gameplay_catalog == null:
		last_error = "Mail item catalog is unavailable."
		push_error(last_error)
		return false
	_ball_details.configure(catalog, _names)
	if not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.MIDDLE, Footer.Glyph.DELETE) or \
			not $FormFrame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not $FormFrame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Mail footer sprites are unavailable."
		push_error(last_error)
		return false
	if not $BallPicker.configure(catalog):
		last_error = $BallPicker.last_error
		return false
	for row: Control in _mail_inbox_rows.get_children():
		row.configure(catalog, _gameplay_catalog, _item_names, _names)
	return true


static func geometry() -> Dictionary:
	return UI.scene_geometry(SCENE_PATH)


func layout_geometry() -> Dictionary:
	if not _layout.is_empty():
		var current := _layout.duplicate(true)
		current.buttons = UI.menu_geometry(_home_bounds, _mail_home_buttons, []).buttons
		current.inbox_rows = UI.menu_geometry(_inbox_bounds, _mail_inbox_rows, []).buttons
		return current
	var geometry := UI.menu_geometry($Bounds, $Bounds/BodyClip/Body/Buttons, [])
	geometry["footers"] = [$Frame.footer_rect(WindowTransition.FooterSlot.LEFT),
		$Frame.footer_rect(WindowTransition.FooterSlot.RIGHT)]
	geometry["extra"] = $Frame.footer_rect(WindowTransition.FooterSlot.MIDDLE)
	var inbox_panel := UI.control_rect($InboxBounds)
	geometry["inbox_rows"] = UI.menu_geometry($InboxBounds, $InboxBounds/BodyClip/Body/Rows, []).buttons
	$Frame.window_size = Vector2i(228, 226)
	geometry["inbox_footers"] = [$Frame.footer_rect(WindowTransition.FooterSlot.LEFT),
		$Frame.footer_rect(WindowTransition.FooterSlot.RIGHT)]
	geometry["inbox_extra"] = $Frame.footer_rect(WindowTransition.FooterSlot.MIDDLE)
	$Frame.window_size = Vector2i(228, 208)
	geometry["inbox_scrollbar"] = UI.control_rect($InboxBounds/BodyClip/Body/Scrollbar, inbox_panel)
	var form_panel := UI.control_rect($FormBounds)
	geometry["form"] = [
		UI.control_rect($FormBounds/BodyClip/Body/RecipientBox, form_panel),
		UI.control_rect($FormBounds/BodyClip/Body/BallBox, form_panel),
		UI.control_rect($FormBounds/BodyClip/Body/PriceBox, form_panel),
		UI.control_rect($FormBounds/BodyClip/Body/SendButton, form_panel),
	]
	geometry["form_ok"] = $FormFrame.footer_rect(WindowTransition.FooterSlot.LEFT)
	geometry["form_back"] = $FormFrame.footer_rect(WindowTransition.FooterSlot.RIGHT)
	var money_panel := UI.control_rect($MoneyBounds)
	geometry["money_form"] = [
		UI.control_rect($MoneyBounds/BodyClip/Body/RecipientBox, money_panel),
		UI.control_rect($MoneyBounds/BodyClip/Body/AmountBox, money_panel),
		UI.control_rect($MoneyBounds/BodyClip/Body/BalanceBox, money_panel),
		UI.control_rect($MoneyBounds/BodyClip/Body/SendButton, money_panel),
	]
	$FormFrame.window_size = Vector2i(209, 141)
	geometry["money_form_ok"] = $FormFrame.footer_rect(WindowTransition.FooterSlot.LEFT)
	geometry["money_form_back"] = $FormFrame.footer_rect(WindowTransition.FooterSlot.RIGHT)
	var gift_panel := UI.control_rect($GiftBounds)
	geometry["gift_form"] = [
		UI.control_rect($GiftBounds/BodyClip/Body/RecipientBox, gift_panel),
		UI.control_rect($GiftBounds/BodyClip/Body/ItemBox, gift_panel),
		Rect2i(),
		UI.control_rect($GiftBounds/BodyClip/Body/SendButton, gift_panel),
	]
	$FormFrame.window_size = Vector2i(209, 149)
	geometry["gift_form_ok"] = $FormFrame.footer_rect(WindowTransition.FooterSlot.LEFT)
	geometry["gift_form_back"] = $FormFrame.footer_rect(WindowTransition.FooterSlot.RIGHT)
	$FormFrame.window_size = Vector2i(209, 180)
	geometry["touch_keys"] = $TouchKeys.key_rects()
	geometry["ball_picker"] = $BallPicker.layout_geometry()
	return geometry


static func _form_number_focus(paint: Dictionary) -> bool:
	var kind := int(paint.get("mail_kind", 0))
	var focus := int(paint.get("mail_form_focus", 0))
	return focus == 0 or (kind == 0 and focus == 2) or (kind == 1 and focus == 1)


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var layout: Dictionary = paint.get("network_mail_geometry", geometry())
	var page := int(paint.get("mail_page", MailRuntime.Page.HOME))
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	if state != UI.WINDOW_PHASE.STABLE:
		return []
	var regions: Array[Dictionary] = []
	if page == MailRuntime.Page.FORM:
		var kind := int(paint.get("mail_kind", 0))
		var fields: Array = layout.form
		if kind == 1:
			fields = layout.money_form
		elif kind == 2:
			fields = layout.gift_form
		for index in range(fields.size()):
			if kind == 0 or index != 2:
				regions.append(UI._region(MailRuntime.FIELD_KEY_BASE + index, fields[index]))
		if bool(paint.get("mail_form_editing", false)) and _form_number_focus(paint):
			var rects := TouchNumberPad.digit_rects()
			for index in range(rects.size()):
				regions.append(UI._region(UI.NUMBER_PAD_DIGIT_0 + TouchNumberPad.DIGITS[index], rects[index]))
		if _form_number_focus(paint):
			for key: int in layout.touch_keys:
				regions.append(UI._region(key, layout.touch_keys[key]))
		else:
			var prefix: String = ["form", "money_form", "gift_form"][kind]
			regions.append(UI._region(TouchCode.Key.OK, layout[prefix + "_ok"]))
			regions.append(UI._region(TouchCode.Key.BACK, layout[prefix + "_back"]))
		return regions
	if page == MailRuntime.Page.MONSTERS:
		var picker: Dictionary = layout.ball_picker
		for index in range(MailRuntime.BALLS_PER_ROW):
			regions.append(UI._region(MailRuntime.BALL_KEY_BASE + index, picker.slots[index]))
		regions.append(UI._region(MailRuntime.EQUIPMENT_KEY, picker.toggle))
		for key: int in layout.touch_keys:
			regions.append(UI._region(key, layout.touch_keys[key]))
		return regions
	if page in [MailRuntime.Page.RECIPIENT, MailRuntime.Page.AMOUNT]:
		if paint.get("mail_number_editing", false):
			var rects: Array[Rect2i] = IdPad.cell_rects()
			for index in rects.size():
				regions.append(UI._region(UI.NUMBER_PAD_KEYS[index], Rect2i(
					rects[index].position + layout.panel.position + Vector2i(8, 25), rects[index].size)))
		else:
			regions.append(UI._region(MailRuntime.FIELD_KEY_BASE, layout.panel))
			regions.append(UI._region(TouchCode.Key.OK, layout.footers[0]))
		regions.append(UI._region(TouchCode.Key.BACK, layout.footers[1]))
		return regions
	if page == MailRuntime.Page.HOME:
		return UI.menu_regions(layout, int(paint.get("network_mail_selected", 0)), state)
	if page == MailRuntime.Page.INBOX:
		var entries: Array = paint.get("mail_entries", [])
		var selected := int(paint.get("mail_selected", 0))
		var first := int(paint.get("mail_first", 0))
		for index in entries.size():
			var row := first + index
			var region := UI._region(UI.selection_key(row, selected), layout.inbox_rows[index])
			region.repeats = maxi(1, absi(row - selected))
			regions.append(region)
		if not entries.is_empty():
			regions.append(UI._region(UI.PanelKey.MIDDLE, layout.inbox_extra))
			regions.append_array(Common.scroll_regions(layout.inbox_scrollbar))
		regions.append(UI._region(TouchCode.Key.OK, layout.inbox_footers[0]))
		regions.append(UI._region(TouchCode.Key.BACK, layout.inbox_footers[1]))
		return regions
	regions.append(UI._region(TouchCode.Key.OK, layout.footers[0]))
	regions.append(UI._region(TouchCode.Key.BACK, layout.footers[1]))
	return regions


func presentation_window() -> Control:
	if $BallPicker.visible:
		return $BallPicker.presentation_window()
	if $FormFrame.visible:
		return $FormFrame
	return $Frame


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_mail_open", false) and \
		not paint.get("network_detail", false) and state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	if not visible:
		return
	var page := int(paint.get("mail_page", MailRuntime.Page.HOME))
	var inbox := page == MailRuntime.Page.INBOX
	var picker_open := page == MailRuntime.Page.MONSTERS
	var form_page := page == MailRuntime.Page.FORM
	var money_form := form_page and int(paint.get("mail_kind", 0)) == 1
	var gift_form := form_page and int(paint.get("mail_kind", 0)) == 2
	var frame_height := 208
	if inbox:
		frame_height = 226
	$Frame.window_size = Vector2i(228, frame_height)
	var form_height := 180
	if money_form:
		form_height = 141
	elif gift_form:
		form_height = 149
	$FormFrame.window_size = Vector2i(209, form_height)
	if picker_open:
		$Frame.hide()
		$FormFrame.hide()
	elif form_page:
		$Frame.hide()
		$BallPicker.hide()
		$FormFrame.show()
	else:
		$FormFrame.hide()
		$BallPicker.hide()
		$Frame.show()
	modulate.a = 1.0
	if not picker_open:
		var frame: Control = $Frame
		if form_page:
			frame = $FormFrame
		modulate.a = frame.present_player_phase(state, false, self)
	for clip: Control in [_home_clip, _inbox_clip, _form_clip, _money_clip, _gift_clip]:
		clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame_title := Msg.Id.MAIL_TITLE
	if inbox:
		frame_title = Msg.Id.MAIL_INBOX_TITLE
	elif page == MailRuntime.Page.CONFIRM_BALL:
		frame_title = Msg.Id.MAIL_GIFT_BALL
	$Frame.set_title(_text(frame_title))
	var form_title := Msg.Id.MAIL_GIFT_BALL
	if money_form:
		form_title = Msg.Id.MAIL_GIFT_MONEY
	elif gift_form:
		form_title = Msg.Id.MAIL_GIFT_ITEM
	$FormFrame.set_title(_text(form_title))
	var form := form_page
	# EFC_mainTouchSTYLE:353–366，数字栏 0x20022、选球 0xA3 均用窗外按键。
	var number_focus := form and _form_number_focus(paint)
	_home_clip.visible = not picker_open and not form_page and not inbox
	_inbox_clip.visible = inbox
	_form_clip.visible = form_page and not money_form and not gift_form
	_money_clip.visible = money_form
	_gift_clip.visible = gift_form
	for node: Control in [_mail_form_backdrop, _mail_form_recipient_box,
			_mail_form_ball_box, _ball_details, _mail_form_price_box, _mail_form_send_button]:
		node.visible = form
	for node: Control in [_mail_money_backdrop, _mail_money_recipient_box,
			_mail_money_amount_box, _mail_money_balance_box, _mail_money_send_button]:
		node.visible = form
	for node: Control in [_mail_gift_backdrop, _mail_gift_recipient_box,
			_mail_gift_item_box, _gift_details, _mail_gift_send_button]:
		node.visible = form
	$FormFrame.set_footer_visible(WindowTransition.FooterSlot.LEFT, not number_focus)
	$FormFrame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, not number_focus)
	var inbox_body := inbox
	var inbox_entries: Array = paint.get("mail_entries", [])
	_mail_inbox_backdrop.visible = inbox_body
	_mail_inbox_rows.visible = inbox_body
	_mail_inbox_empty.visible = inbox_body and inbox_entries.is_empty()
	_mail_inbox_empty.text = str(paint.get("mail_prompt", ""))
	var quarantined := int(paint.get("mail_quarantined", 0))
	_mail_inbox_quarantine.visible = inbox_body and inbox_entries.is_empty() and quarantined > 0
	_mail_inbox_quarantine.text = "旧邮件已隔离 %d 封" % quarantined
	_mail_inbox_scrollbar.visible = inbox_body
	_mail_inbox_scrollbar.set_page(int(paint.get("mail_first", 0)),
		maxi(1, int(paint.get("mail_total", 0)) - MailRuntime.VISIBLE_ROWS + 1))
	for index in range(MailRuntime.VISIBLE_ROWS):
		var entry_row: Control = _mail_inbox_rows.get_child(index)
		entry_row.visible = index < inbox_entries.size()
		if entry_row.visible:
			entry_row.present_message(inbox_entries[index],
				int(paint.get("mail_first", 0)) + index == int(paint.get("mail_selected", 0)))
	$BallPicker.visible = picker_open
	if picker_open:
		$BallPicker.present_player(paint.get("mail_progress", {}), paint.get("mail_ball_slots", []),
			int(paint.get("mail_selected", 0)), bool(paint.get("mail_equipment_open", false)),
			state, _text(Msg.Id.MAIL_PICK_BALL_TITLE))
	$TouchNumberPad.visible = number_focus and state == UI.WINDOW_PHASE.STABLE and \
		bool(paint.get("mail_form_editing", false))
	$TouchNumberPad.set_cursor(int(paint.get("mail_cursor", 0)), $TouchNumberPad.visible,
		int(paint.get("number_pad_pressed_digit", -1)), bool(paint.get("number_pad_digit_held", false)))
	var touch_mask: int = TouchControls.Style.NONE
	if state == UI.WINDOW_PHASE.STABLE and (number_focus or picker_open):
		touch_mask = TouchControls.Mask.OK | TouchControls.Mask.BACK
	$TouchKeys.present(touch_mask, 0)
	if form:
		if money_form:
			_present_money_form(paint)
		elif gift_form:
			_present_gift_form(paint)
		else:
			_present_form(paint)
	var input_open := page in [MailRuntime.Page.RECIPIENT, MailRuntime.Page.AMOUNT]
	_mail_home_buttons.visible = page == MailRuntime.Page.HOME
	var selected := int(paint.get("mail_selected", 0))
	for index in range(4):
		var button = _mail_home_buttons.get_child(index)
		button.caption = _text(BUTTON_IDS[index])
		button.selected = index == selected
	_mail_home_id_pad.visible = input_open
	if input_open:
		var legacy_cursor := -1
		var legacy_pressed := -1
		if paint.get("mail_number_editing", false):
			legacy_cursor = int(paint.get("mail_cursor", 0))
			if legacy_cursor == 9:
				legacy_cursor = 10
			var pressed_digit := int(paint.get("number_pad_pressed_digit", -1))
			if pressed_digit == 0:
				legacy_pressed = 10
			elif pressed_digit > 0:
				legacy_pressed = pressed_digit - 1
			elif paint.get("number_pad_digit_held", false):
				legacy_pressed = legacy_cursor
		_mail_home_id_pad.set_cursor(legacy_cursor, legacy_pressed)
	_mail_home_prompt.visible = page not in \
		[MailRuntime.Page.HOME, MailRuntime.Page.FORM, MailRuntime.Page.MONSTERS] and not input_open
	var prompt_lines := str(paint.get("mail_prompt", "")).split("\n", false, 1)
	var prompt_text := ""
	if not prompt_lines.is_empty():
		prompt_text = prompt_lines[0]
	_mail_home_prompt.text = prompt_text
	_mail_home_detail.visible = _mail_home_prompt.visible and prompt_lines.size() > 1
	var detail_text := ""
	if prompt_lines.size() > 1:
		detail_text = prompt_lines[1]
	_mail_home_detail.text = detail_text
	_mail_home_cost.text = str(paint.get("mail_cost", ""))
	_mail_home_cost.visible = _mail_home_prompt.visible and not _mail_home_cost.text.is_empty()
	_mail_home_input_text.visible = input_open
	var display_input := str(paint.get("mail_input", ""))
	if page == MailRuntime.Page.RECIPIENT:
		display_input = IslandId.input_text(display_input)
	_mail_home_input_text.text = "%s: %s" % [paint.get("mail_prompt", ""), display_input]
	_mail_home_input_text.color = Color.WHITE
	if input_open and not paint.get("mail_number_submit_selected", false):
		_mail_home_input_text.color = Color("#06cae9")
		if paint.get("mail_number_editing", false):
			_mail_home_input_text.color = Color("#ff9200")
	var left_footer_visible: bool = not form and (not input_open or not paint.get("mail_number_editing", false))
	$Frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, left_footer_visible)
	$Frame.set_footer_selected(WindowTransition.FooterSlot.LEFT,
		input_open and bool(paint.get("mail_number_submit_selected", false)))
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.MIDDLE, inbox and not inbox_entries.is_empty())


func _recipient_text(paint: Dictionary) -> String:
	return IslandId.input_text(str(paint.get("mail_recipient", "")))


func _present_form(paint: Dictionary) -> void:
	var focus := int(paint.get("mail_form_focus", 0))
	_mail_form_recipient_box.present(_recipient_text(paint), focus == 0,
		focus == 0 and bool(paint.get("mail_form_editing", false)))
	_mail_form_ball_box.present("", focus == 1)
	_mail_form_price_box.present(_money_text(int(paint.get("mail_price", 0))), focus == 2,
		focus == 2 and bool(paint.get("mail_form_editing", false)))
	_mail_form_send_button.button_pressed = focus == 3
	var gift: Dictionary = paint.get("mail_gift", {})
	var monster: Dictionary = gift.get("monster", {}).duplicate(true)
	var icon: Texture2D = null
	var grade: Variant = null
	var equipped := false
	if not monster.is_empty():
		Story.migrate_legacy_monster(monster)
		for slot: Dictionary in paint.get("mail_ball_slots", []):
			if int(slot.index) != int(paint.get("mail_monster_index", -1)):
				continue
			icon = _catalog.item_icon(int(slot.icon_id))
			var grade_index := int(slot.grade)
			if grade_index in range(SlotGrade.BALL_GRADE_RGB.size()):
				grade = SlotGrade.BALL_GRADE_RGB[grade_index]
			equipped = bool(slot.equipped)
			break
	_ball_details.present(monster, icon, grade, equipped)


func _present_money_form(paint: Dictionary) -> void:
	var focus := int(paint.get("mail_form_focus", 0))
	_mail_money_recipient_box.present(_recipient_text(paint), focus == 0,
		focus == 0 and bool(paint.get("mail_form_editing", false)))
	_mail_money_amount_box.present(_money_text(int(paint.get("mail_amount", 0))), focus == 1,
		focus == 1 and bool(paint.get("mail_form_editing", false)))
	_mail_money_balance_box.present(_money_text(int(paint.get("mail_balance", 0)), false), false)
	_mail_money_send_button.button_pressed = focus == 3


func _present_gift_form(paint: Dictionary) -> void:
	var focus := int(paint.get("mail_form_focus", 0))
	_mail_gift_recipient_box.present(_recipient_text(paint), focus == 0,
		focus == 0 and bool(paint.get("mail_form_editing", false)))
	_mail_gift_item_box.present("", focus == 1)
	_mail_gift_send_button.button_pressed = focus == 3
	var gift: Dictionary = paint.get("mail_gift", {})
	if gift.get("kind") == "money":
		_gift_icon.present_cell(_catalog.item_icon(MONEY_GIFT_ICON), BALL_FRAME, false,
			null, int(gift.amount))
		_gift_name.text = _text(Msg.Id.MONEY_LABEL)
		return
	var item_id := int(gift.get("id", -1))
	var item: ItemDefinition = _gameplay_catalog.item(item_id)
	if item == null:
		if _missing_gift_item != item_id:
			_missing_gift_item = item_id
			push_error("Mail gift item %d is unavailable." % item_id)
		_gift_icon.present_cell(null, BALL_FRAME, false)
		_gift_name.text = "道具 %d（资料不可用）" % item_id
		return
	var grade: Variant = SlotGrade.of(item.grade_index, false)
	_gift_icon.present_cell(_catalog.item_icon(item.icon), BALL_FRAME, false, grade,
		int(gift.get("quantity", 0)))
	_gift_name.text = PartyPresentation.item_name(ItemInventoryRules.item_row(item), _item_names)


func _money_text(value: int, spaced := true) -> String:
	var separator := ""
	if spaced:
		separator = " "
	return "%d%s[color=#FFFF00]G[/color]" % [value, separator]
