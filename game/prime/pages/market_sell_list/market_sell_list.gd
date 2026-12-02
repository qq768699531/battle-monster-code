extends Node2D
## 精灵市场 - 我的出售列表（原生 `Online_Auction_Sell_List`）：窗口 228×212 居中于 (86,14)，
## 标题 298「精灵市场--出售列表」。
##
## 列表底板 (94,36,212,154)，行 189×23 从 (99,39) 起步进 25、每屏 6 行；空列表画 289。
## 底部页码框 `(120,192,50,16)` 与金币框 `(210,192,96,16)`，左右翻页箭头在 (86,189)／(156,189)
## 各 40×25。OK 按行的状态分两条确认：未售出「要取消出售吗?」（299，默认停在「否」）、
## 已售出「收取出售道具获得的钱吗?」（300）。行绘制在 `market_sell_row`。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const Row = preload("res://game/prime/pages/market_sell_list/market_sell_row.gd")
const ROW_SCENE := preload("res://game/prime/pages/market_sell_list/market_sell_row.tscn")
const TEMPLATE := preload("res://game/prime/pages/market_sell_list/market_sell_list.tscn")
const PAGE := 5
const VISIBLE_ROWS := 6
const ROW_ORIGIN := Vector2i(13, 25)
const ROW_STEP := 25
const ROW_SIZE := Vector2i(189, 23)

var last_error := ""
var _catalog: Object
var _title_delta_y := 0
var _rows: Array[Row] = []
static var _scene_geometry: Dictionary = {}


func _ready() -> void:
	_ensure_rows(VISIBLE_ROWS)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not $Bounds/Accept.configure_option(catalog, Footer.Glyph.OK) or \
			not $Bounds/Back.configure_option(catalog, Footer.Glyph.BACK):
		last_error = "Market sell-list footer sprites are unavailable."
		push_error(last_error)
		return false
	$Bounds/Title.text = _text(Msg.Id.MARKET_SELL_LIST_TITLE)
	$Bounds/Empty.text = _text(Msg.Id.MARKET_EMPTY)
	for row in _rows:
		row.configure(catalog)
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
		for footer: Control in [page.get_node("Bounds/Accept"), page.get_node("Bounds/Back")]:
			footers.append(UI.control_rect(footer, area))
		_scene_geometry = {"panel": area, "rows": rows, "footers": footers,
			"scrollbar": Rect2i(area.position + Vector2i(204, 25), Vector2i(13, 148)),
			"previous": Rect2i(area.position + Vector2i(0, 175), Vector2i(40, 25)),
			"next": Rect2i(area.position + Vector2i(70, 175), Vector2i(40, 25))}
		page.free()
	return _scene_geometry


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var data := geometry()
	var state := int(paint.get("window_state", 0))
	var result: Array[Dictionary] = []
	if paint.get("network_market_waiting", false) or state not in UI.BODY_PHASES:
		return result
	var rows: Array = paint.get("network_market_mine_rows", [])
	result.append_array(Common.list_regions(data.rows.slice(0, mini(rows.size(), VISIBLE_ROWS)),
		int(paint.get("network_market_mine_selected", 0))))
	if not rows.is_empty():
		result.append_array(Common.scroll_regions(data.scrollbar))
	result.append(UI._region(TouchCode.Pad.LEFT, data.previous))
	result.append(UI._region(TouchCode.Pad.RIGHT, data.next))
	if state == 4:
		result.append(UI._region(TouchCode.Key.OK, data.footers[0]))
		result.append(UI._region(TouchCode.Key.BACK, data.footers[1]))
	return result


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_market_open", false) and \
		int(paint.get("network_market_page", 0)) == PAGE and \
		not paint.get("network_detail", false) and state != -4
	if not visible:
		return
	var bounds: Control = $Bounds
	var normal := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
	var rect := UI.box4_window_rect(normal, state)
	var delta := rect.position - normal.position
	$Frame.phase = state
	modulate.a = UI.phase_alpha(state)
	_title_delta_y = UI.follow_window_title($Bounds/Title, delta.y, _title_delta_y)
	var content := state in UI.BODY_PHASES
	$Bounds/ListFrame.visible = content
	$Bounds/RowsClip.visible = content
	$Bounds/Scrollbar.visible = content
	$Bounds/Scrollbar.call("set_page", int(paint.get("network_market_mine_cursor", 0)),
		maxi(int(paint.get("network_market_mine_total", 0)), 1))
	$Bounds/PageBox.visible = content
	$Bounds/PageText.visible = content
	$Bounds/MoneyBox.visible = content
	$Bounds/Money.visible = content
	$Bounds/Previous.visible = content
	$Bounds/Next.visible = content
	var rows: Array = paint.get("network_market_mine_rows", [])
	var selected := int(paint.get("network_market_mine_selected", 0))
	$Bounds/Empty.visible = content and rows.is_empty()
	for index in range(_rows.size()):
		var row: Row = _rows[index]
		row.visible = content and index < rows.size()
		if not row.visible:
			continue
		row.position = Vector2(0, ROW_STEP * index)
		row.present(rows[index], index == selected)
	$Bounds/PageText.text = "%d/%d" % [int(paint.get("network_market_mine_page_index", 1)),
		int(paint.get("network_market_mine_page_count", 1))]
	$Bounds/Money.text = "%sG" % Common.money_text(int(paint.get("network_market_money", 0)))
	$Bounds/Accept.visible = state == 4
	$Bounds/Back.visible = state == 4


func _ensure_rows(count: int) -> void:
	while _rows.size() < count:
		var row := ROW_SCENE.instantiate() as Row
		$Bounds/RowsClip/Rows.add_child(row)
		_rows.append(row)
