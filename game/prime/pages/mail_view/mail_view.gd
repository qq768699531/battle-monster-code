extends Node2D
## 邮箱主页（四入口）。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const SCENE_PATH := "res://game/prime/pages/mail_view/mail_view.tscn"
const MailRuntime = preload("res://game/prime/network/mail_runtime/mail_runtime.gd")
const IdPad = preload("res://engine/ui/number_pad/number_pad.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const PartyPresentation = preload("res://game/menu/party/party_presentation.gd")
const BALL_FRAME = preload("res://engine/ui/window_frame/slot_filled.tres")
## Item_datBasic 的金币伪物品（类型 26）使用图标字节 -92，即帧 164。
const MONEY_GIFT_ICON := 164

var last_error := ""
var _catalog: Object
## 原生邮箱首页依次使用消息 325–328。
const BUTTON_IDS: Array[int] = [
	Msg.Id.MAIL_GIFT_BALL, Msg.Id.MAIL_GIFT_MONEY, Msg.Id.MAIL_GIFT_ITEM, Msg.Id.MAIL_RECEIVE,
]
var _title_delta_y := 0
var _form_title_delta_y := 0
var _money_title_delta_y := 0
var _gift_title_delta_y := 0
var _inbox_title_delta_y := 0
var _names: Dictionary = {}
var _item_names: Dictionary = {}
var _gameplay_catalog: GameplayData
var _missing_gift_item := -1
@onready var ball_picker: Control = $BallPicker
@onready var _ball_details: Control = $FormBounds/BallDetails
@onready var _gift_details: Control = $GiftBounds/ItemDetails
@onready var _gift_icon: Control = $GiftBounds/ItemDetails/Icon
@onready var _gift_name: Control = $GiftBounds/ItemDetails/Name


func _ready() -> void:
	$TouchKeys.set_interactive(false)
	$FormBounds/BallBox.set_content(_ball_details)
	$GiftBounds/ItemBox.set_content(_gift_details)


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
	if not $Bounds/Accept.configure_option(catalog, 0) or \
			not $Bounds/Back.configure_option(catalog, 1) or \
			not $Bounds/Extra.configure_option(catalog, 2) or \
			not $FormBounds/Back.configure_option(catalog, 1) or \
			not $MoneyBounds/Back.configure_option(catalog, 1) or \
			not $GiftBounds/Back.configure_option(catalog, 1) or \
			not $InboxBounds/Accept.configure_option(catalog, 0) or \
			not $InboxBounds/Back.configure_option(catalog, 1) or \
			not $InboxBounds/Extra.configure_option(catalog, 2):
		last_error = "Mail footer sprites are unavailable."
		push_error(last_error)
		return false
	if not $BallPicker.configure(catalog):
		last_error = $BallPicker.last_error
		return false
	for row: Control in $InboxBounds/Rows.get_children():
		row.configure(catalog, _gameplay_catalog, _item_names, _names)
	return true


static func geometry() -> Dictionary:
	return UI.scene_geometry(SCENE_PATH)


func layout_geometry() -> Dictionary:
	var geometry := UI.page_geometry(self)
	geometry["extra"] = UI.control_rect($Bounds/Extra, geometry.panel)
	var inbox_panel := UI.control_rect($InboxBounds)
	geometry["inbox_rows"] = UI.menu_geometry($InboxBounds, $InboxBounds/Rows, []).buttons
	geometry["inbox_footers"] = [UI.control_rect($InboxBounds/Accept, inbox_panel),
		UI.control_rect($InboxBounds/Back, inbox_panel)]
	geometry["inbox_extra"] = UI.control_rect($InboxBounds/Extra, inbox_panel)
	geometry["inbox_scrollbar"] = UI.control_rect($InboxBounds/Scrollbar, inbox_panel)
	var form_panel := UI.control_rect($FormBounds)
	geometry["form"] = [
		UI.control_rect($FormBounds/RecipientBox, form_panel),
		UI.control_rect($FormBounds/BallBox, form_panel),
		UI.control_rect($FormBounds/PriceBox, form_panel),
		UI.control_rect($FormBounds/SendButton, form_panel),
	]
	geometry["form_back"] = UI.control_rect($FormBounds/Back, form_panel)
	var money_panel := UI.control_rect($MoneyBounds)
	geometry["money_form"] = [
		UI.control_rect($MoneyBounds/RecipientBox, money_panel),
		UI.control_rect($MoneyBounds/AmountBox, money_panel),
		UI.control_rect($MoneyBounds/BalanceBox, money_panel),
		UI.control_rect($MoneyBounds/SendButton, money_panel),
	]
	geometry["money_form_back"] = UI.control_rect($MoneyBounds/Back, money_panel)
	var gift_panel := UI.control_rect($GiftBounds)
	geometry["gift_form"] = [
		UI.control_rect($GiftBounds/RecipientBox, gift_panel),
		UI.control_rect($GiftBounds/ItemBox, gift_panel),
		Rect2i(),
		UI.control_rect($GiftBounds/SendButton, gift_panel),
	]
	geometry["gift_form_back"] = UI.control_rect($GiftBounds/Back, gift_panel)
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
	var state := int(paint.get("window_state", 0))
	if state != 4:
		return []
	if page == MailRuntime.Page.FORM:
		var regions: Array[Dictionary] = []
		var kind := int(paint.get("mail_kind", 0))
		var fields: Array = layout.money_form if kind == 1 else layout.gift_form if kind == 2 else layout.form
		for index in range(fields.size()):
			if kind == 0 or index != 2:
				regions.append(UI._region(MailRuntime.FIELD_KEY_BASE + index, fields[index]))
		if _form_number_focus(paint):
			var rects := TouchNumberPad.digit_rects()
			for index in range(rects.size()):
				regions.append(UI._region(UI.NUMBER_PAD_DIGIT_0 + TouchNumberPad.DIGITS[index], rects[index]))
			for key: int in layout.touch_keys:
				regions.append(UI._region(key, layout.touch_keys[key]))
		else:
			var back: Rect2i = layout.money_form_back if kind == 1 else \
				layout.gift_form_back if kind == 2 else layout.form_back
			regions.append(UI._region(TouchCode.Key.BACK, back))
		return regions
	if page == MailRuntime.Page.MONSTERS:
		var regions: Array[Dictionary] = []
		var picker: Dictionary = layout.ball_picker
		for index in range(MailRuntime.BALLS_PER_ROW):
			regions.append(UI._region(MailRuntime.BALL_KEY_BASE + index, picker.slots[index]))
		regions.append(UI._region(MailRuntime.EQUIPMENT_KEY, picker.toggle))
		regions.append(UI._region(TouchCode.Key.OK, picker.footers[0]))
		regions.append(UI._region(TouchCode.Key.BACK, picker.footers[1]))
		return regions
	if page in [MailRuntime.Page.RECIPIENT, MailRuntime.Page.AMOUNT]:
		var regions: Array[Dictionary] = []
		var rects: Array[Rect2i] = IdPad.cell_rects()
		for index in rects.size():
			regions.append(UI._region(UI.NUMBER_PAD_KEYS[index], Rect2i(
				rects[index].position + layout.panel.position + Vector2i(8, 25), rects[index].size)))
		regions.append(UI._region(TouchCode.Key.BACK, layout.footers[1]))
		return regions
	if page == MailRuntime.Page.HOME:
		return UI.menu_regions(layout, int(paint.get("network_mail_selected", 0)), state)
	var regions: Array[Dictionary] = []
	if page == MailRuntime.Page.INBOX:
		var entries: Array = paint.get("mail_entries", [])
		var selected := int(paint.get("mail_selected", 0))
		var first := int(paint.get("mail_first", 0))
		for index in entries.size():
			var row := first + index
			var region := UI._region(TouchCode.Key.OK if row == selected else \
				(TouchCode.Pad.UP if row < selected else TouchCode.Pad.DOWN), layout.inbox_rows[index])
			region.repeats = maxi(1, absi(row - selected))
			regions.append(region)
		if not entries.is_empty():
			regions.append(UI._region(UI.PanelKey.MIDDLE, layout.inbox_extra))
			regions.append(UI._region(TouchCode.Key.OK, layout.inbox_footers[0]))
			regions.append_array(Common.scroll_regions(layout.inbox_scrollbar))
		regions.append(UI._region(TouchCode.Key.BACK, layout.inbox_footers[1]))
		return regions
	regions.append(UI._region(TouchCode.Key.OK, layout.footers[0]))
	regions.append(UI._region(TouchCode.Key.BACK, layout.footers[1]))
	return regions


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_mail_open", false) and \
		not paint.get("network_detail", false) and state != -4
	if not visible:
		return
	var bounds: Control = $Bounds
	var normal := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
	var rect := UI.box4_window_rect(normal, state)
	var delta := rect.position - normal.position
	$Frame.phase = state
	modulate.a = UI.phase_alpha(state)
	$Bounds/Title.text = _text(Msg.Id.MAIL_GIFT_BALL) if \
		int(paint.get("mail_page", MailRuntime.Page.HOME)) in \
		[MailRuntime.Page.FORM, MailRuntime.Page.MONSTERS, MailRuntime.Page.CONFIRM_BALL] \
		else _text(Msg.Id.MAIL_TITLE)
	_title_delta_y = UI.follow_window_title($Bounds/Title, delta.y, _title_delta_y)
	var page := int(paint.get("mail_page", MailRuntime.Page.HOME))
	var inbox := page == MailRuntime.Page.INBOX
	var picker_open := page == MailRuntime.Page.MONSTERS
	var form_page := page == MailRuntime.Page.FORM
	var money_form := form_page and int(paint.get("mail_kind", 0)) == 1
	var gift_form := form_page and int(paint.get("mail_kind", 0)) == 2
	var form := state in UI.BODY_PHASES and form_page
	var number_focus := form and _form_number_focus(paint)
	$Frame.visible = not picker_open and not form_page
	$Frame.window_size = Vector2i(228, 226 if inbox else 208)
	$Bounds.visible = not picker_open and not form_page and not inbox
	$InboxBounds.visible = inbox
	$FormFrame.visible = form_page
	$FormBounds.visible = form_page and not money_form and not gift_form
	$MoneyBounds.visible = money_form
	$GiftBounds.visible = gift_form
	$FormFrame.window_size = Vector2i(209, 141 if money_form else 149 if gift_form else 180)
	$FormFrame.phase = state
	$FormBounds/Title.text = _text(Msg.Id.MAIL_GIFT_BALL)
	var form_bounds: Control = $FormBounds
	var form_normal := Rect2i(Vector2i(form_bounds.position), Vector2i(form_bounds.size))
	var form_delta := UI.box4_window_rect(form_normal, state).position - form_normal.position
	_form_title_delta_y = UI.follow_window_title($FormBounds/Title, form_delta.y, _form_title_delta_y)
	for node: Control in [$FormBounds/Backdrop, $FormBounds/RecipientBox,
			$FormBounds/BallBox, _ball_details, $FormBounds/PriceBox, $FormBounds/SendButton]:
		node.visible = form
	$FormBounds/Back.visible = state == 4 and not number_focus
	$MoneyBounds/Title.text = _text(Msg.Id.MAIL_GIFT_MONEY)
	var money_bounds: Control = $MoneyBounds
	var money_normal := Rect2i(Vector2i(money_bounds.position), Vector2i(money_bounds.size))
	var money_delta := UI.box4_window_rect(money_normal, state).position - money_normal.position
	_money_title_delta_y = UI.follow_window_title($MoneyBounds/Title, money_delta.y, _money_title_delta_y)
	for node: Control in [$MoneyBounds/Backdrop, $MoneyBounds/RecipientBox,
			$MoneyBounds/AmountBox, $MoneyBounds/BalanceBox, $MoneyBounds/SendButton]:
		node.visible = form
	$MoneyBounds/Back.visible = state == 4 and not number_focus
	$GiftBounds/Title.text = _text(Msg.Id.MAIL_GIFT_ITEM)
	var gift_bounds: Control = $GiftBounds
	var gift_normal := Rect2i(Vector2i(gift_bounds.position), Vector2i(gift_bounds.size))
	var gift_delta := UI.box4_window_rect(gift_normal, state).position - gift_normal.position
	_gift_title_delta_y = UI.follow_window_title($GiftBounds/Title, gift_delta.y, _gift_title_delta_y)
	for node: Control in [$GiftBounds/Backdrop, $GiftBounds/RecipientBox,
			$GiftBounds/ItemBox, _gift_details, $GiftBounds/SendButton]:
		node.visible = form
	$GiftBounds/Back.visible = state == 4 and not number_focus
	$InboxBounds/Title.text = _text(Msg.Id.MAIL_INBOX_TITLE)
	var inbox_bounds: Control = $InboxBounds
	var inbox_normal := Rect2i(Vector2i(inbox_bounds.position), Vector2i(inbox_bounds.size))
	var inbox_delta := UI.box4_window_rect(inbox_normal, state).position - inbox_normal.position
	_inbox_title_delta_y = UI.follow_window_title($InboxBounds/Title, inbox_delta.y, _inbox_title_delta_y)
	var inbox_body := inbox and state in UI.BODY_PHASES
	var inbox_entries: Array = paint.get("mail_entries", [])
	$InboxBounds/Backdrop.visible = inbox_body
	$InboxBounds/Rows.visible = inbox_body
	$InboxBounds/Empty.visible = inbox_body and inbox_entries.is_empty()
	$InboxBounds/Empty.text = str(paint.get("mail_prompt", ""))
	var quarantined := int(paint.get("mail_quarantined", 0))
	$InboxBounds/Quarantine.visible = inbox_body and inbox_entries.is_empty() and quarantined > 0
	$InboxBounds/Quarantine.text = "旧邮件已隔离 %d 封" % quarantined
	$InboxBounds/Scrollbar.visible = inbox_body
	$InboxBounds/Scrollbar.set_page(int(paint.get("mail_first", 0)),
		maxi(1, int(paint.get("mail_total", 0)) - MailRuntime.VISIBLE_ROWS + 1))
	$InboxBounds/Accept.visible = state == 4 and not inbox_entries.is_empty()
	$InboxBounds/Extra.visible = state == 4 and not inbox_entries.is_empty()
	$InboxBounds/Back.visible = state == 4
	for index in range(MailRuntime.VISIBLE_ROWS):
		var entry_row: Control = $InboxBounds/Rows.get_child(index)
		entry_row.visible = index < inbox_entries.size()
		if entry_row.visible:
			entry_row.present_message(inbox_entries[index],
				int(paint.get("mail_first", 0)) + index == int(paint.get("mail_selected", 0)))
	$BallPicker.visible = picker_open
	if picker_open:
		$BallPicker.present(paint.get("mail_progress", {}), paint.get("mail_ball_slots", []),
			int(paint.get("mail_selected", 0)), bool(paint.get("mail_equipment_open", false)),
			state, _text(Msg.Id.MAIL_PICK_BALL_TITLE))
	$TouchNumberPad.visible = number_focus
	$TouchNumberPad.set_cursor(int(paint.get("mail_cursor", 0)), $TouchNumberPad.visible)
	$TouchKeys.present(TouchControls.Mask.OK | TouchControls.Mask.BACK if \
		$TouchNumberPad.visible else TouchControls.Style.NONE, 0)
	if form:
		if money_form:
			_present_money_form(paint)
		elif gift_form:
			_present_gift_form(paint)
		else:
			_present_form(paint)
	var input_open := page in [MailRuntime.Page.RECIPIENT, MailRuntime.Page.AMOUNT]
	$Bounds/Buttons.visible = state in UI.BODY_PHASES and page == MailRuntime.Page.HOME
	var selected := int(paint.get("mail_selected", 0))
	for index in range(4):
		var button = $Bounds/Buttons.get_child(index)
		button.caption = _text(BUTTON_IDS[index])
		button.selected = index == selected
	$Bounds/IdPad.visible = state in UI.BODY_PHASES and input_open
	if input_open:
		$Bounds/IdPad.set_cursor(int(paint.get("mail_cursor", 0)))
	$Bounds/Prompt.visible = state in UI.BODY_PHASES and page not in \
		[MailRuntime.Page.HOME, MailRuntime.Page.FORM, MailRuntime.Page.MONSTERS] and not input_open
	var prompt_lines := str(paint.get("mail_prompt", "")).split("\n", false, 1)
	$Bounds/Prompt.text = prompt_lines[0] if not prompt_lines.is_empty() else ""
	$Bounds/Detail.visible = $Bounds/Prompt.visible and prompt_lines.size() > 1
	$Bounds/Detail.text = prompt_lines[1] if prompt_lines.size() > 1 else ""
	$Bounds/Cost.text = str(paint.get("mail_cost", ""))
	$Bounds/Cost.visible = $Bounds/Prompt.visible and not $Bounds/Cost.text.is_empty()
	$Bounds/InputText.visible = state in UI.BODY_PHASES and input_open
	$Bounds/InputText.text = "%s: %s" % [paint.get("mail_prompt", ""), paint.get("mail_input", "")]
	$Bounds/Accept.visible = state == 4 and not input_open and not form
	$Bounds/Back.visible = state == 4
	$Bounds/Extra.visible = false


func _present_form(paint: Dictionary) -> void:
	var focus := int(paint.get("mail_form_focus", 0))
	$FormBounds/RecipientBox.present(str(paint.get("mail_recipient", "")), focus == 0)
	$FormBounds/BallBox.present("", focus == 1)
	$FormBounds/PriceBox.present(_money_text(int(paint.get("mail_price", 0))), focus == 2)
	$FormBounds/SendButton.button_pressed = focus == 3
	var gift: Dictionary = paint.get("mail_gift", {})
	var monster: Dictionary = gift.get("monster", {}).duplicate(true)
	var icon: Texture2D = null
	var grade: Variant = null
	var equipped := false
	if not monster.is_empty():
		Story.migrate_legacy_monster(monster)
		for slot: Dictionary in paint.get("mail_ball_slots", []):
			if int(slot.index) == int(paint.get("mail_monster_index", -1)):
				icon = _catalog.item_icon(int(slot.icon_id))
				var grade_index := int(slot.grade)
				if grade_index in range(SlotGrade.BALL_GRADE_RGB.size()):
					grade = SlotGrade.BALL_GRADE_RGB[grade_index]
				equipped = bool(slot.equipped)
				break
	_ball_details.present(monster, icon, grade, equipped)


func _present_money_form(paint: Dictionary) -> void:
	var focus := int(paint.get("mail_form_focus", 0))
	$MoneyBounds/RecipientBox.present(str(paint.get("mail_recipient", "")), focus == 0)
	$MoneyBounds/AmountBox.present(_money_text(int(paint.get("mail_amount", 0))), focus == 1)
	$MoneyBounds/BalanceBox.present(_money_text(int(paint.get("mail_balance", 0)), false), false)
	$MoneyBounds/SendButton.button_pressed = focus == 3


func _present_gift_form(paint: Dictionary) -> void:
	var focus := int(paint.get("mail_form_focus", 0))
	$GiftBounds/RecipientBox.present(str(paint.get("mail_recipient", "")), focus == 0)
	$GiftBounds/ItemBox.present("", focus == 1)
	$GiftBounds/SendButton.button_pressed = focus == 3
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
	_gift_name.text = PartyPresentation.item_name(Menu.item_row(item), _item_names)


func _money_text(value: int, spaced := true) -> String:
	return "%d%s[color=#FFFF00]G[/color]" % [value, " " if spaced else ""]
