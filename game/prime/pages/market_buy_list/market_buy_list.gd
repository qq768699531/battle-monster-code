extends Node2D
## 精灵市场 - 购买列表（原生 `Online_Auction_Buy_List`）：窗口 228×212 居中于 (86,14)，标题 288。
##
## 顶部两只排序按钮（99,36／151,36，各 50×21；`*`=42 切价格序、`#`=35 切等级顺序，切换后立即重查），
## 内框 (94,59,212,129) 只画描边；行 189×23 从 (99,62) 起步进 25、每屏 5 行；底部页码框 `(120,190,50,18)`
## 与金币框 `(210,190,96,18)`，左右翻页箭头在 (90,185)／(160,185) 各 40×25。
## 空列表画 289。OK 前先查金币（不足提示 79），再开「要购买吗?」（296）的 Prime 模态。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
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


func _ready() -> void:
	_ensure_rows(VISIBLE_ROWS)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not $Bounds/Accept.configure_option(catalog, Footer.Glyph.OK) or \
			not $Bounds/Back.configure_option(catalog, Footer.Glyph.BACK):
		last_error = "Market buy footer sprites are unavailable."
		push_error(last_error)
		return false
	$Bounds/Title.text = _text(Msg.Id.MARKET_LIST_TITLE)
	$Bounds/BodyClip/Body/SortPrice/Label.text = _text(Msg.Id.MARKET_SORT_PRICE)
	$Bounds/BodyClip/Body/SortLevel/Label.text = _text(Msg.Id.MARKET_SORT_LEVEL)
	$Bounds/BodyClip/Body/Empty.text = _text(Msg.Id.MARKET_EMPTY)
	for row in _rows:
		if not bool(row.configure(catalog)):
			last_error = "Market buy row number sheet is unavailable."
			push_error(last_error)
			return false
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
			"scrollbar": Rect2i(area.position + Vector2i(204, 48), Vector2i(13, 123)),
			"sort": [Rect2i(area.position + Vector2i(13, 22), Vector2i(50, 21)),
				Rect2i(area.position + Vector2i(65, 22), Vector2i(50, 21))],
			"previous": Rect2i(area.position + Vector2i(4, 171), Vector2i(40, 25)),
			"next": Rect2i(area.position + Vector2i(74, 171), Vector2i(40, 25))}
		page.free()
	return _scene_geometry


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var data := geometry()
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	var result: Array[Dictionary] = []
	if paint.get("network_market_waiting", false) or state != UI.WINDOW_PHASE.STABLE:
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
	modulate.a = $Frame.present_player_phase(state, false, self)
	$Frame.fit_overlay($Bounds, $Bounds/BodyClip)
	$Bounds/Title.visible = true
	var content := true
	$Bounds/BodyClip/Body/Inner.visible = content
	$Bounds/BodyClip/Body/RowsClip.visible = content
	$Bounds/BodyClip/Body/Scrollbar.visible = content
	$Bounds/BodyClip/Body/Scrollbar.call("set_page", int(paint.get("network_market_row_cursor", 0)),
		maxi(int(paint.get("network_market_total", 0)), 1))
	$Bounds/BodyClip/Body/SortPrice.visible = content
	$Bounds/BodyClip/Body/SortLevel.visible = content
	$Bounds/BodyClip/Body/PageBox.visible = content
	$Bounds/BodyClip/Body/PageText.visible = content
	$Bounds/BodyClip/Body/MoneyBox.visible = content
	$Bounds/BodyClip/Body/Money.visible = content
	$Bounds/BodyClip/Body/Previous.visible = content
	$Bounds/BodyClip/Body/Next.visible = content
	var rows: Array = paint.get("network_market_rows", [])
	var selected := int(paint.get("network_market_row_selected", 0))
	$Bounds/BodyClip/Body/Empty.visible = content and rows.is_empty()
	for index in range(_rows.size()):
		var row: Row = _rows[index]
		row.visible = content and index < rows.size()
		if not row.visible:
			continue
		row.position = Vector2(0, ROW_STEP * index)
		row.present(rows[index], index == selected)
	$Bounds/BodyClip/Body/PageText.text = "%d/%d" % [int(paint.get("network_market_page_index", 1)),
		int(paint.get("network_market_page_count", 1))]
	$Bounds/BodyClip/Body/Money.text = "%sG" % Common.money_text(int(paint.get("network_market_money", 0)))
	$Bounds/BodyClip/Body/SortPrice.background_color = Color("#024F85") \
		if bool(paint.get("network_market_sort_price_active", false)) else Color("#0E1B2F")
	$Bounds/BodyClip/Body/SortLevel.background_color = Color("#024F85") \
		if bool(paint.get("network_market_sort_level_active", false)) else Color("#0E1B2F")
	$Bounds/Accept.visible = true
	$Bounds/Back.visible = true


func _ensure_rows(count: int) -> void:
	while _rows.size() < count:
		var row := ROW_SCENE.instantiate() as Row
		$Bounds/BodyClip/Body/RowsClip/Rows.add_child(row)
		_rows.append(row)
