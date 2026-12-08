extends Node2D
## 精灵市场 - 购买列表（原生 `Online_Auction_Buy_List`）：窗口 228×212 居中于 (86,14)，标题 288。
##
## 顶部两只排序按钮（99,36／151,36，各 50×21；`*`=42 切价格序、`#`=35 切等级顺序，切换后立即重查），
## 内框 (94,59,212,129) 只画描边；行 189×23 从 (99,62) 起步进 25、每屏 5 行；底部页码框 `(120,190,50,18)`
## 与金币框 `(210,190,96,18)`，左右翻页箭头在 (90,185)／(160,185) 各 40×25。
## 空列表画 289。OK 前先查金币（不足提示 79），再开「要购买吗?」（296）的 Prime 模态。
## DETAIL 以所选挂单快照打开共用情报窗，替换列表窗；关闭后保留页码和光标。

signal detail_closed

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Row = preload("res://game/prime/pages/market_buy_list/market_buy_row.gd")
const ROW_SCENE := preload("res://game/prime/pages/market_buy_list/market_buy_row.tscn")
const TEMPLATE := preload("res://game/prime/pages/market_buy_list/market_buy_list.tscn")
const PAGE := 4
const VISIBLE_ROWS := 5
const ROW_ORIGIN := Vector2i(13, 48)
const ROW_STEP := 25
const ROW_SIZE := Vector2i(189, 23)
## 原生排序值：0／1 是价格序的两种方向、3／4 是等级顺序的两种方向（2 = 服务端默认序）。
## 高亮状态由状态机在 paint 里给（`network_market_sort_price_active` 等），本页不解释排序值。
## 面板键码：42 是 `*`（价格序）、35 是 `#`（等级序），与 `market_runtime` 同一对。
const KEY_SORT_PRICE := 42
const KEY_SORT_LEVEL := 35

var last_error := ""
var _catalog: Object
var _rows: Array[Row] = []
static var _scene_geometry: Dictionary = {}
@onready var _bounds: Control = $Bounds
@onready var _body_clip: Control = $Bounds/BodyClip
@onready var _inner: Control = $Bounds/BodyClip/Body/Inner
@onready var _rows_clip: Control = $Bounds/BodyClip/Body/RowsClip
@onready var _rows_container: Control = $Bounds/BodyClip/Body/RowsClip/Rows
@onready var _scrollbar: Control = $Bounds/BodyClip/Body/Scrollbar
@onready var _sort_price: Control = $Bounds/BodyClip/Body/SortPrice
@onready var _sort_level: Control = $Bounds/BodyClip/Body/SortLevel
@onready var _sort_price_label: Control = $Bounds/BodyClip/Body/SortPrice/Label
@onready var _sort_level_label: Control = $Bounds/BodyClip/Body/SortLevel/Label
@onready var list_footer: Control = $Bounds/BodyClip/Body/ListFooter
@onready var _empty: Control = $Bounds/BodyClip/Body/Empty
@onready var inspector: Control = $Inspector


func _ready() -> void:
	$Frame.set_content(_bounds)
	$Frame.set_body_content(_body_clip)
	_body_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ensure_rows(VISIBLE_ROWS)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.MIDDLE, Footer.Glyph.DETAIL) or \
			not inspector.configure(catalog) or not list_footer.configure(catalog):
		last_error = "Market buy footer sprites are unavailable."
		push_error(last_error)
		return false
	$Frame.set_title(_text(Msg.Id.MARKET_LIST_TITLE))
	_sort_price_label.text = _text(Msg.Id.MARKET_SORT_PRICE)
	_sort_level_label.text = _text(Msg.Id.MARKET_SORT_LEVEL)
	_empty.text = _text(Msg.Id.MARKET_EMPTY)
	return true


static func geometry() -> Dictionary:
	if _scene_geometry.is_empty():
		var page: Node = TEMPLATE.instantiate()
		var bounds: Control = page.get_node("Bounds")
		var area := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
		var rows: Array[Rect2i] = []
		for index in range(VISIBLE_ROWS):
			rows.append(Rect2i(area.position + ROW_ORIGIN + Vector2i(0, ROW_STEP * index), ROW_SIZE))
		var footers: Array[Rect2i] = []
		var frame: Control = page.get_node("Frame")
		var navigation: Array[Rect2i] = page.footer_navigation(area)
		footers.append(frame.footer_rect(WindowTransition.FooterSlot.LEFT))
		footers.append(frame.footer_rect(WindowTransition.FooterSlot.RIGHT))
		footers.append(frame.footer_rect(WindowTransition.FooterSlot.MIDDLE))
		_scene_geometry = {"panel": area, "rows": rows, "footers": footers,
			"scrollbar": Rect2i(area.position + Vector2i(204, 48), Vector2i(13, 123)),
			"sort": [Rect2i(area.position + Vector2i(13, 22), Vector2i(50, 21)),
				Rect2i(area.position + Vector2i(65, 22), Vector2i(50, 21))],
			"previous": navigation[0], "next": navigation[1]}
		page.free()
	return _scene_geometry


func footer_navigation(area: Rect2i) -> Array[Rect2i]:
	return $Bounds/BodyClip/Body/ListFooter.navigation_rects(area)


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var data := geometry()
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	var result: Array[Dictionary] = []
	if paint.get("network_market_waiting", false) or state != UI.WINDOW_PHASE.STABLE or \
			paint.get("network_market_buy_detail_open", false):
		return result
	var rows: Array = paint.get("network_market_rows", [])
	result.append_array(Common.list_regions(data.rows.slice(0, mini(rows.size(), VISIBLE_ROWS)),
		int(paint.get("network_market_row_selected", 0))))
	if not rows.is_empty():
		result.append_array(Common.scroll_regions(data.scrollbar))
	result.append(UI._region(TouchCode.Pad.LEFT, data.previous))
	result.append(UI._region(TouchCode.Pad.RIGHT, data.next))
	result.append(UI._region(KEY_SORT_PRICE, data.sort[0]))
	result.append(UI._region(KEY_SORT_LEVEL, data.sort[1]))
	result.append(UI._region(TouchCode.Key.OK, data.footers[0]))
	result.append(UI._region(TouchCode.Key.BACK, data.footers[1]))
	if not rows.is_empty():
		result.append(UI._region(UI.PanelKey.MIDDLE, data.footers[2]))
	return result


func presentation_window() -> Control:
	return $Frame


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_market_open", false) and \
		int(paint.get("network_market_page", 0)) == PAGE and \
		not paint.get("network_detail", false) and state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	if not visible:
		return
	if paint.get("network_market_buy_detail_open", false):
		$Frame.hide()
		inspector.open_member(paint.get("network_market_buy_detail_monster", {}))
		return
	$Frame.show()
	$Frame.present_player_phase(state)
	var content := true
	_inner.visible = content
	_rows_clip.visible = content
	_scrollbar.visible = content
	_scrollbar.call("set_page", int(paint.get("network_market_row_cursor", 0)),
		maxi(int(paint.get("network_market_total", 0)), 1))
	_sort_price.visible = content
	_sort_level.visible = content
	list_footer.visible = content
	var rows: Array = paint.get("network_market_rows", [])
	var selected := int(paint.get("network_market_row_selected", 0))
	_empty.visible = content and rows.is_empty()
	for index in range(_rows.size()):
		var row: Row = _rows[index]
		row.visible = content and index < rows.size()
		if not row.visible:
			continue
		row.position = Vector2(0, ROW_STEP * index)
		row.present(rows[index], index == selected)
	list_footer.present(int(paint.get("network_market_page_index", 1)),
		int(paint.get("network_market_page_count", 1)), int(paint.get("network_market_money", 0)))
	if bool(paint.get("network_market_sort_price_active", false)):
		_sort_price.background_color = Color("#024F85")
	else:
		_sort_price.background_color = Color("#0E1B2F")
	if bool(paint.get("network_market_sort_level_active", false)):
		_sort_level.background_color = Color("#024F85")
	else:
		_sort_level.background_color = Color("#0E1B2F")
	$Frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.MIDDLE, not rows.is_empty())


func handle_detail_key(key: int) -> void:
	if inspector.is_active():
		inspector.handle_key(key)


func _on_detail_closed() -> void:
	detail_closed.emit()


func _ensure_rows(count: int) -> void:
	while _rows.size() < count:
		var row := ROW_SCENE.instantiate() as Row
		_rows_container.add_child(row)
		_rows.append(row)
