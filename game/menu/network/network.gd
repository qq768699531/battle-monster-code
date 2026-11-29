extends Control

const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const ItemKind = preload("res://game/menu/item/item_kind/item_kind.gd")

var host: Control
var _offers: Array[Dictionary]
var _confirm_armed := false
## 正在付款确认的那一格（原生 `Game_Cash_init` 把 `purchase_parameter_bits` 记下来）。
var _paying: Dictionary = {}


func _ready() -> void:
	hide()
	host = get_parent()
	_offers = host.Menu.native_network_offers()
	$Confirm.chosen.connect(_on_payment_choice)
	$Confirm.confirmed.connect(_close_payment)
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
	host.selected_network_index = posmod(host.selected_network_index + step,
		maxi(1, _offers.size()))
	host.notice = ""
	host._render_content()


func _on_offer_focused(index: int) -> void:
	_confirm_armed = host.network_navigation_open and host.selected_network_index == index
	host.network_navigation_open = true
	host.selected_network_index = index
	host.notice = ""
	host._render_content()


func _on_offer_activated(_index: int) -> void:
	if _confirm_armed:
		_confirm()


## 确认这一格：原生 `Menu_Network_mKeyPressed` 组 1 的 −5 —— 先核 `Item_stdIsAdd`（放不下就只推
## 「现在无法购买」），再 `Game_Cash_init(cash_tag, focus)` 开付款确认窗（标题 567「确认支付」，
## 正文现金档 568、其余 570，光标初值 1 = 「否」）。
func _confirm() -> void:
	if host.selected_network_index >= _offers.size():
		host._render_content()
		return
	var offer: Dictionary = _offers[host.selected_network_index]
	if not host.Menu.can_buy_network_offer(host.story_progress, offer):
		host.notice = host._menu_text(Msg.Id.NET_CANNOT_BUY)
		host._render_content()
		return
	if $Confirm.is_transitioning():
		# 上一单的收窗动画还没播完：先落回稳态，否则那次 transition_finished 会把刚开的新窗
		# 顺手隐藏（表现为付款窗一闪而过、购买完毕窗瞬间消失）。
		$Confirm.stop_transition()
	_paying = offer
	var body: String = host._menu_text(Msg.Id.NET_CONFIRM_BUY if int(offer.cash_tag) <= 3 \
		else Msg.Id.NET_CONFIRM_PAY_AGAIN)
	$Confirm.present_select(host._menu_text(Msg.Id.NET_CONFIRM_TITLE) + "\n" + body, 1)
	$Confirm.show()
	$Confirm.open_window()


## 付款窗的结果：选「是」 → 收窗、入包，收窗动画播完后再开「购买完毕」；选「否」 → 关窗回货架。
## 两扇窗是同一个 `confirm_box`，要看到中间的开合动画，就得等上一次收窗的
## `transition_finished` 再 `open_window()`（否则只是同一帧里换正文）。
func _on_payment_choice(accepted: bool) -> void:
	if _paying.is_empty() or $Confirm.is_transitioning():
		return
	if not accepted:
		_close_payment()
		return
	var offer: Dictionary = _paying
	_paying = {}
	var bought: bool = host.buy_network_offer(offer)
	$Confirm.close_window()
	await $Confirm.transition_finished
	if not is_inside_tree() or $Confirm.visible:
		return
	$Confirm.present_message(host._menu_text(Msg.Id.NET_PURCHASED if bought \
		else Msg.Id.NET_CANNOT_BUY))
	$Confirm.show()
	$Confirm.open_window()


func _close_payment() -> void:
	_paying = {}
	$Confirm.close_window()


func _capacity() -> int:
	return ceili(_offers.size() / 18.0) * 18


func _render_network() -> void:
	$OfferGrid.focus_enabled = host.network_navigation_open
	$OfferGrid.bind(_offers, _capacity(), _describe_offer)
	$OfferGrid.set_cursor(host.selected_network_index)
	$Count.present("%d/%d" % [_offers.size(), _offers.size()])
	var offer: Dictionary = _offers[host.selected_network_index] \
		if host.selected_network_index < _offers.size() else {}
	$Price.present(offer.cash_price if not offer.is_empty() else 0)
	$Description.present(host, offer if host.network_navigation_open else {}, 5)


func _describe_offer(entry: Variant, _index: int) -> Dictionary:
	var offer: Dictionary = entry
	var icon_id: int = host._item_icon_id(int(offer["id"]))
	var record: ItemDefinition = host.gameplay_catalog.item(int(offer["id"])) \
		if host.gameplay_catalog != null else null
	var grade: Variant = null
	if record != null and record.type == ItemKind.Kind.SKILL_BOOK:
		grade = SlotGrade.of(int(record.grade_index), false)
	return {
		"icon": host._assets.item_icon(icon_id) if icon_id >= 0 else null,
		"quantity": int(offer.get("quantity", 0)),
		"grade": grade,
	}
