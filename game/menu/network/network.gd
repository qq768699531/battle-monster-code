extends Control

const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")

var host: Control
var _offers: Array[Dictionary]
var _confirm_armed := false
## 正在付款确认的那一格（原生 `Game_Cash_init` 把 `purchase_parameter_bits` 记下来）。
var _paying: Dictionary = {}
## 模拟支付只在本次收窗正常结束时发货，中断后清除待发商品。
var _pending_grant: Dictionary = {}


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		_pending_grant = {}
	elif what == NOTIFICATION_APPLICATION_PAUSED or \
			(what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		if not _pending_grant.is_empty():
			_pending_grant = {}
			host.notice = ""
			$Confirm.hide()
			$Confirm.stop_transition()


func _ready() -> void:
	hide()
	host = get_parent()
	_offers = host.Menu.native_network_offers()
	$Confirm.chosen.connect(_on_payment_choice)
	$Confirm.confirmed.connect(_close_payment)
	$Confirm.transition_finished.connect(_finish_payment)
	$OfferGrid.focused.connect(_on_offer_focused)
	$OfferGrid.activated.connect(_on_offer_activated)


## 付款确认窗开着时按键全归它（原生 `Menu_Network_mKeyPressed` 的组 2 直接转 `Game_Cash_mKeyPressed`）。
func handle_key(key: String) -> bool:
	if $Confirm.visible:
		match key:
			"ArrowLeft", "ArrowRight":
				$Confirm.move_selection(-1)
			"Enter", "Space":
				$Confirm.accept()
			"Escape", "Backspace":
				$Confirm.cancel()
		return true
	if not host.network_navigation_open:
		if key in ["ArrowDown", "Enter", "Space"]:
			host.network_navigation_open = true
			host.notice = ""
			host._render_content()
			return true
		return key == "ArrowUp"
	if key in ["Escape", "Backspace"]:
		host.network_navigation_open = false
		host.notice = ""
		host._render_content()
	elif key in ["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"]:
		_move({"ArrowUp": -6, "ArrowDown": 6, "ArrowLeft": -1, "ArrowRight": 1}[key])
	elif key in ["Enter", "Space"]:
		_confirm()
	return true


func _move(step: int) -> void:
	host.network_navigation_open = true
	host.notice = ""
	$OfferGrid.move_step(step)


func _on_offer_focused(index: int) -> void:
	_confirm_armed = host.network_navigation_open and host.selected_network_index == index
	host.network_navigation_open = true
	host.selected_network_index = index
	host.notice = ""
	host._render_content()


func _on_offer_activated(_index: int) -> void:
	if _confirm_armed:
		_confirm()


## 确认这一格：原生 `Menu_Network_mKeyPressed` 组 1 的 −5 —— 已拥有绿色权益时警告 135；
## 其他商品先核 `Item_stdIsAdd`，再 `Game_Cash_init(cash_tag, focus)` 开付款确认窗（标题 567，
## 正文现金档 568、其余 570，光标初值 1 = 「否」）。
func _confirm() -> void:
	if $Confirm.visible:
		return
	if host.selected_network_index >= _offers.size():
		host._render_content()
		return
	var offer: Dictionary = _offers[host.selected_network_index]
	var preview: Dictionary = host.Menu.buy_network_offer(host.story_runtime.progress.duplicate(true), offer)
	if preview.is_empty():
		return
	if not preview.get("ok", false):
		var owned_green: bool = int(offer.id) == ItemKind.id_of(ItemKind.Kind.CASH_ITEM,
			ItemEffect.AUTO_EXPERIENCE_INDEX) and \
			host.story_runtime.progress.get("parameter", {}).get(StoryRuntime.AUTO_EXPERIENCE_BONUS_KEY, false) == true
		if owned_green:
			$Confirm.present_message(host._menu_text(Msg.Id.WARNING_CANNOT_BUY))
			$Confirm.show()
			$Confirm.open_window()
		else:
			host.notice = host._menu_text(Msg.Id.NET_CANNOT_BUY)
			host._render_content()
		return
	_paying = offer
	var message_id := Msg.Id.NET_CONFIRM_PAY_AGAIN
	if int(offer.cash_tag) <= 3:
		message_id = Msg.Id.NET_CONFIRM_BUY
	var body: String = host._menu_text(message_id)
	$Confirm.present_select(host._menu_text(Msg.Id.NET_CONFIRM_TITLE) + "\n" + body, 1)
	$Confirm.show()
	$Confirm.open_window()


## 付款窗的结果：选「是」 → 收窗，收完才入包并开「购买完毕」；选「否」 → 关窗回货架。
## 两扇窗是同一个 `confirm_box`，要看到中间的开合动画，就得等上一次收窗的
## `transition_finished` 再 `open_window()`（否则只是同一帧里换正文）。
func _on_payment_choice(accepted: bool) -> void:
	if _paying.is_empty() or $Confirm.is_transitioning():
		return
	if not accepted:
		_close_payment()
		return
	_pending_grant = _paying
	_paying = {}
	$Confirm.close_window()


func _finish_payment(opened: bool) -> void:
	if opened or _pending_grant.is_empty():
		return
	var offer := _pending_grant
	_pending_grant = {}
	if not is_inside_tree() or $Confirm.visible:
		return
	var bought: Error = host.buy_network_offer(offer)
	if bought == ERR_BUG or bought == ERR_SKIP:
		return
	var message_id := Msg.Id.NET_CANNOT_BUY
	if bought == OK:
		message_id = Msg.Id.NET_PURCHASED
	$Confirm.present_message(host._menu_text(message_id))
	$Confirm.show()
	$Confirm.open_window()


func _close_payment() -> void:
	_paying = {}
	$Confirm.close_window()


func _capacity() -> int:
	# 上限就是货架上的条目数：多出来的格子越界，画 X 框（原生 `Menu_winDrawIcon16` 的越界格）。
	return _offers.size()


func _render_network() -> void:
	$OfferGrid.focus_enabled = host.network_navigation_open
	$OfferGrid.bind(_offers, _capacity(), _describe_offer)
	$OfferGrid.set_cursor(host.selected_network_index)
	$Count.present("%d/%d" % [_offers.size(), _offers.size()])
	var offer: Dictionary = {}
	if host.selected_network_index < _offers.size():
		offer = _offers[host.selected_network_index]
	var price: Variant = 0
	if not offer.is_empty():
		price = offer.cash_price
	$Price.present(price)
	var item_id := -1
	if host.network_navigation_open:
		item_id = int(offer.get("id", -1))
	$Description.present_id(item_id, int(offer.get("quantity", 1)), 5)


func _describe_offer(entry: Variant, _index: int) -> Dictionary:
	var offer: Dictionary = entry
	var icon_id: int = host._item_icon_id(int(offer["id"]))
	var record: ItemDefinition = null
	if host.gameplay_catalog != null:
		record = host.gameplay_catalog.item(int(offer["id"]))
	var grade: Variant = null
	if record != null and record.type == ItemKind.Kind.SKILL_BOOK:
		grade = SlotGrade.of(int(record.grade_index), false)
	var icon: Variant = null
	if icon_id >= 0:
		icon = host._assets.item_icon(icon_id)
	return {
		"icon": icon,
		"quantity": int(offer.get("quantity", 0)),
		"grade": grade,
	}
