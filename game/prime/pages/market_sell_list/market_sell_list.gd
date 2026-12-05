extends Node2D
## 精灵市场 - 我的出售列表（原生 `Online_Auction_Sell_List`）：窗口 228×212 居中于 (86,14)，
## 标题 298「精灵市场--出售列表」。
##
## 列表底板 (94,36,212,154)，行 189×23 从 (99,39) 起步进 25、每屏 6 行；空列表画 289。
## 底部页码框 `(120,192,50,16)` 与金币框 `(210,192,96,16)`，左右翻页点击区在 (90,187)／(160,187)
## 各 40×25。OK 按行的状态分两条确认：未售出「要取消出售吗?」（299，默认停在「否」）、
## 已售出「收取出售道具获得的钱吗?」（300）。
## 精灵摘要复用 party_sale_row，由 VBoxContainer 批量排列；翻页复用 page_arrow，
## 点击仍统一交给 RegionButtons，角标自身不再接第二遍输入。
## DETAIL 先隐藏整个列表窗再开通用详细情报窗，避免不同宿主的窗框同时显示。
## 详情关闭信号沿 PrimeView 返回模型，保留原页码与光标并重新播放列表开窗。

signal detail_closed

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Row = preload("res://game/menu/party/party_sale_row/party_sale_row.gd")
const ROW_SCENE := preload("res://game/menu/party/party_sale_row/party_sale_row.tscn")
const TEMPLATE := preload("res://game/prime/pages/market_sell_list/market_sell_list.tscn")
const PAGE := 5
const VISIBLE_ROWS := 6
const ROW_ORIGIN := Vector2i(13, 25)
const ROW_STEP := 25
const ROW_SIZE := Vector2i(189, 23)

var last_error := ""
var _catalog: Object
var rows: Array[Row] = []
var _on_sale := ""
static var _scene_geometry: Dictionary = {}
@onready var previous_arrow: Button = $Bounds/BodyClip/Body/Previous
@onready var next_arrow: Button = $Bounds/BodyClip/Body/Next
@onready var page_box: Control = $Bounds/BodyClip/Body/PageBox
@onready var page_text: Control = $Bounds/BodyClip/Body/PageText
@onready var money_box: Control = $Bounds/BodyClip/Body/MoneyBox
@onready var balance: Control = $Bounds/BodyClip/Body/Money
@onready var _row_container: VBoxContainer = $Bounds/BodyClip/Body/RowsClip/Rows
@onready var inspector: Control = $Inspector
@onready var window: Control = $Frame
@onready var _bounds: Control = $Bounds
@onready var _body_clip: Control = $Bounds/BodyClip
@onready var _list_frame: Control = $Bounds/BodyClip/Body/ListFrame
@onready var _rows_clip: Control = $Bounds/BodyClip/Body/RowsClip
@onready var _scrollbar: Control = $Bounds/BodyClip/Body/Scrollbar
@onready var _empty: Control = $Bounds/BodyClip/Body/Empty


func _ready() -> void:
	window.set_content(_bounds)
	window.set_body_content(_body_clip)
	_body_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ensure_rows(VISIBLE_ROWS)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not window.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not window.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK) or \
			not window.configure_footer(catalog, WindowTransition.FooterSlot.MIDDLE, Footer.Glyph.DETAIL) or \
			not inspector.configure(catalog) or \
			not previous_arrow.configure(catalog) or not next_arrow.configure(catalog):
		last_error = "Market sell-list navigation sprites are unavailable."
		push_error(last_error)
		return false
	window.set_title(_text(Msg.Id.MARKET_SELL_LIST_TITLE))
	_empty.text = _text(Msg.Id.MARKET_EMPTY)
	_on_sale = _text(Msg.Id.MARKET_ON_SALE)
	return true


static func geometry() -> Dictionary:
	if _scene_geometry.is_empty():
		var page: Node = TEMPLATE.instantiate()
		_scene_geometry = page.layout_geometry()
		page.free()
	return _scene_geometry


func layout_geometry() -> Dictionary:
	if is_node_ready():
		return geometry()
	var bounds: Control = $Bounds
	var area := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
	var row_rects: Array[Rect2i] = []
	for index in range(VISIBLE_ROWS):
		row_rects.append(Rect2i(area.position + ROW_ORIGIN + Vector2i(0, ROW_STEP * index), ROW_SIZE))
	return {"panel": area, "rows": row_rects,
		"footers": [$Frame.footer_rect(WindowTransition.FooterSlot.LEFT),
			$Frame.footer_rect(WindowTransition.FooterSlot.RIGHT),
			$Frame.footer_rect(WindowTransition.FooterSlot.MIDDLE)],
		"scrollbar": UI.control_rect($Bounds/BodyClip/Body/Scrollbar, area),
		"previous": UI.control_rect($Bounds/BodyClip/Body/Previous, area),
		"next": UI.control_rect($Bounds/BodyClip/Body/Next, area)}


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var data := geometry()
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	var result: Array[Dictionary] = []
	if paint.get("network_market_waiting", false) or state != UI.WINDOW_PHASE.STABLE or \
			paint.get("network_market_mine_detail_open", false):
		return result
	var rows: Array = paint.get("network_market_mine_rows", [])
	result.append_array(Common.list_regions(data.rows.slice(0, mini(rows.size(), VISIBLE_ROWS)),
		int(paint.get("network_market_mine_selected", 0))))
	if not rows.is_empty():
		result.append_array(Common.scroll_regions(data.scrollbar))
	result.append(UI._region(TouchCode.Pad.LEFT, data.previous))
	result.append(UI._region(TouchCode.Pad.RIGHT, data.next))
	result.append(UI._region(TouchCode.Key.OK, data.footers[0]))
	result.append(UI._region(TouchCode.Key.BACK, data.footers[1]))
	if not rows.is_empty():
		result.append(UI._region(UI.PanelKey.MIDDLE, data.footers[2]))
	return result


func presentation_window() -> Control:
	return window


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_market_open", false) and \
		int(paint.get("network_market_page", 0)) == PAGE and \
		not paint.get("network_detail", false) and state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	if not visible:
		return
	if paint.get("network_market_mine_detail_open", false):
		window.hide()
		inspector.open_member(paint.get("network_market_mine_detail_monster", {}))
		return
	window.show()
	modulate.a = window.present_player_phase(state, false, self)
	var content := true
	_list_frame.visible = content
	_rows_clip.visible = content
	_scrollbar.visible = content
	_scrollbar.call("set_page", int(paint.get("network_market_mine_cursor", 0)),
		maxi(int(paint.get("network_market_mine_total", 0)), 1))
	page_box.visible = content
	page_text.visible = content
	money_box.visible = content
	balance.visible = content
	previous_arrow.visible = content
	next_arrow.visible = content
	var listings: Array = paint.get("network_market_mine_rows", [])
	var selected := int(paint.get("network_market_mine_selected", 0))
	_empty.visible = content and listings.is_empty()
	for index in range(rows.size()):
		var row: Row = rows[index]
		row.visible = content and index < listings.size()
		if not row.visible:
			continue
		var listing: Dictionary = listings[index]
		var on_sale := bool(listing.get("on_sale", str(listing.get("status", "")) != "sold"))
		row.present(int(listing.get("level", 0)), int(listing.get("brain_current", 0)),
			int(listing.get("brain_limit", 0)), _on_sale if on_sale else str(listing.get("buyer", "")),
			int(listing.get("price", 0)), index == selected)
	page_text.text = "%d/%d" % [int(paint.get("network_market_mine_page_index", 1)),
		int(paint.get("network_market_mine_page_count", 1))]
	balance.text = "%s [color=#FF9200]G[/color]" % \
		Common.money_text(int(paint.get("network_market_money", 0)), true)
	window.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	window.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
	window.set_footer_visible(WindowTransition.FooterSlot.MIDDLE, not listings.is_empty())


func handle_detail_key(key: int) -> void:
	if inspector.is_active():
		inspector.handle_key(key)


func _on_detail_closed() -> void:
	detail_closed.emit()


func _ensure_rows(count: int) -> void:
	while rows.size() < count:
		var row := ROW_SCENE.instantiate() as Row
		_row_container.add_child(row)
		rows.append(row)
