extends Node2D
## 提示窗展示层，同时是「网络连接」页的窗口框：网络页的页面命中区也在这里汇总。
##
## 网络页里按钮、市场／未知岛／邮箱／战场区域／存档槽都是各自的子页，只有本节点知道自己那一帧
## 的页脚（Accept／Back）落在哪里，所以 `regions()` 把子页的实时矩形塞进 paint 后交给
## `NetworkView.network_regions()`，再把 footer 命中区换成当前真正可见的页脚。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const NetworkView = preload("res://game/prime/network/network_view/network_view.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
var _catalog: Object
## 三个提示页的标题与小标题（原生 `JC_fxt2Return(219..221)` 与 `(222..224)`）。
const NOTICE_TITLES := {C.NETWORK: Msg.Id.NOTICE_TITLE_NETWORK,
	C.PRESENT: Msg.Id.NOTICE_TITLE_PRESENT, C.ZONE: Msg.Id.NOTICE_TITLE_ZONE}
const NOTICE_HEADINGS := {C.NETWORK: Msg.Id.NOTICE_HEADING_NETWORK,
	C.PRESENT: Msg.Id.NOTICE_HEADING_PRESENT, C.ZONE: Msg.Id.NOTICE_HEADING_ZONE}
var last_error := ""
## 网络页的同伴页：市场／未知岛／邮箱／战场区域／存档槽，由宿主 `configure()` 一次性绑定。
var _slots: Node
var _battle_zone: Node
var _market: Node
var _island: Node
var _mail: Node
var _request: Node
@onready var _content: Control = $Content
@onready var _body: Node2D = $Content/Body
@onready var _network: Node2D = $Content/Network
@onready var _frame_rect := UI.box4_window_frame($Frame.window_size)


func _ready() -> void:
	$Frame.set_content(_content)
	$Frame.set_body_content(_body)
	$Frame.set_body_content(_network)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	_network.configure(catalog)
	if not ($Frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) and \
			$Frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK)):
		last_error = "Prime notice footer sprites are unavailable."
		return false
	return true


## 网络页的同伴页。只做绑定，不做绘制：每个子页自己的窗口实现仍在它自己的目录里。
func bind_network_pages(slots: Node, battle_zone: Node, market: Node, island: Node, mail: Node,
		request: Node) -> void:
	_slots = slots
	_battle_zone = battle_zone
	_battle_zone.attach_window($Frame)
	_market = market
	_island = island
	_mail = mail
	_request = request


## 本页负责的场景：网络连接（15）与两张提示页（16／17）。
func regions(paint: Dictionary) -> Array[Dictionary]:
	var scene := int(paint.get("scene", -1))
	if scene in [C.PRESENT, C.ZONE]:
		return live_regions(paint)
	if scene == C.NETWORK:
		return _network_regions(paint)
	return []


## 网络页命中区：按钮／子页矩形喂给 `NetworkView.network_regions`，footer 用当前可见页的页脚。
func _network_regions(paint: Dictionary) -> Array[Dictionary]:
	if paint.get("network_result", {}).get("entry_error", false):
		if not paint.get("network_request_pending", false) and \
				paint.get("window_state", UI.WINDOW_PHASE.HIDDEN) in UI.BODY_PHASES:
			return [UI._region(TouchCode.Key.OK, _request.okay_rect())]
		return []
	if paint.get("network_slot_page", false) and not paint.get("network_menu_open", false) and \
			not paint.get("network_detail", false):
		return []
	var layout_paint := paint.duplicate()
	var button_rects: Array[Rect2i] = []
	button_rects.assign(_network.button_rects())
	layout_paint.network_button_rects = button_rects
	if paint.get("network_market_open", false) and not paint.get("network_detail", false):
		layout_paint.network_market_geometry = _market.layout_geometry()
	if paint.get("network_island_open", false) and not paint.get("network_detail", false):
		layout_paint.network_island_geometry = _island.layout_geometry()
	if paint.get("network_mail_open", false) and not paint.get("network_detail", false):
		layout_paint.network_mail_geometry = _mail.layout_geometry()
	if paint.get("network_battle_zone", false) and not paint.get("network_detail", false):
		layout_paint.network_battle_button_rects = _battle_zone.button_rects()
	var result := NetworkView.network_regions(layout_paint)
	for region: Dictionary in result:
		if not region.get("footer", false):
			continue
		if _slots != null and _slots.visible:
			region.merge(UI._region(region.key, _slots.footer_rect(region.key)), true)
		else:
			var slot: int = WindowTransition.FooterSlot.RIGHT
			if region.key == TouchCode.Key.OK:
				slot = WindowTransition.FooterSlot.LEFT
			region.merge(UI._region(region.key, $Frame.footer_rect(slot)), true)
	return result


static func notice_regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if paint.modal_state == 0 and paint.window_state == UI.WINDOW_PHASE.STABLE:
		result.append_array(NetworkView.footer_regions(NetworkView.geometry().panel))
	return result


func live_regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if paint.modal_state == 0 and paint.window_state == UI.WINDOW_PHASE.STABLE:
		result.append(UI._region(TouchCode.Key.OK, $Frame.footer_rect(WindowTransition.FooterSlot.LEFT)))
		result.append(UI._region(TouchCode.Key.BACK, $Frame.footer_rect(WindowTransition.FooterSlot.RIGHT)))
	return result


func notice_resource(target: int) -> Dictionary:
	if target not in [C.NETWORK, C.PRESENT, C.ZONE]:
		push_error("Unknown Prime notice scene: %d" % target)
		return {}
	var heading: String = _text(NOTICE_HEADINGS[target])
	var body: String = heading + (_text(Msg.Id.NETWORK_CONNECT_SERVER) % _text(Msg.Id.NETWORK_FEE_NOTICE))
	var layout := UI.TextLayout.layout(body, UI.UI_FONT, UI.FONT_SIZE, 196, true)
	if not layout.error.is_empty():
		push_error(layout.error)
		return {}
	var lines: Array[String] = []
	for line: Dictionary in layout.lines:
		lines.append(line.text)
	return {"title": _text(NOTICE_TITLES[target]),
		"heading": heading, "lines": lines, "rich_lines": layout.lines,
		"wait_text": _text(Msg.Id.NETWORK_CONNECTING)}


func presentation_window() -> Control:
	return $Frame


func present(paint: Dictionary) -> void:
	var state: int = paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)
	var network: bool = paint.scene == C.NETWORK
	var message: bool = paint.get("network_entry_request", false) or \
		paint.get("network_result", {}).get("entry_error", false)
	var slots: bool = paint.get("network_slot_page", false) and \
		not paint.get("network_menu_open", false) and not paint.get("network_detail", false)
	var battle_page: bool = paint.get("network_battle_zone", false) and \
		int(paint.get("network_battle_page", 0)) != 0 and not paint.get("network_detail", false)
	visible = paint.scene in [C.NETWORK, C.PRESENT, C.ZONE] and \
		state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED] and not (network and (message or slots or
		((paint.get("network_market_open", false) or paint.get("network_island_open", false) or \
		paint.get("network_mail_open", false) or battle_page) and \
		not paint.get("network_detail", false))))
	if not visible:
		return
	var panel := _frame_rect
	if network and paint.get("network_menu_open", false) and not paint.get("network_battle_zone", false):
		panel = UI.control_rect($MenuGeometry)
	$Frame.window_size = Vector2i(panel.size)
	modulate.a = $Frame.present_player_phase(state, false, self)
	var rect: Rect2 = $Frame.window_rect()
	var title: String
	if paint.get("network_battle_zone", false):
		title = _text(Msg.Id.NETWORK_BATTLE_ZONE)
	else:
		title = paint.notice.title
	$Frame.set_title(title)
	var content_visible := true
	var show_network: bool = network and (paint.get("network_menu_open", false) or
		paint.get("network_detail", false))
	_network.visible = content_visible and show_network
	_body.visible = content_visible and not show_network and not paint.get("network_battle_zone", false)
	if _network.visible:
		_network.present(paint)
	if _body.visible:
		_body.present(paint, Rect2(Vector2(_frame_rect.position), rect.size), _frame_rect)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
