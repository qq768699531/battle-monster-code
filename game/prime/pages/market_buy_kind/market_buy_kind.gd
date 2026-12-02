extends Node2D
## 精灵市场 - 种类选择（原生 `Online_Auction_Buy_Kind`）：窗口 228×212 居中于 (86,14)，标题 288。
##
## 每属性 17 行（物种 `22×属性 + 行号`），行 189×29、从 (99,49) 起步进 31，每屏 5 行：
## 外框 (94,46,212,160) 只画描边（原生 `JC_grpDrawRoundRECT`，内部透出窗体的半透明底），
## 行区 (99,49)-(288,203) 另套一层裁切（左右各留 1px 给选中行朝外的描边），右侧滚动条复用
## `engine/ui/scrollbar`（原生 `Menu_Item_DrawScroll`，13×154 @ (290,49)）。行宽 189 = `width - 39`
## （原生 `Online_Auction_Buy_Kind_Draw` 的 `v32`）。顶部 RANKING 是原生
## `Menu_winDrawIcon9` 的 48×5 标签条（图集 `ui_window/frame-009`，已拆成 `window_frame_009`）。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const Row = preload("res://game/prime/pages/market_buy_kind/market_kind_row.gd")
const ROW_SCENE := preload("res://game/prime/pages/market_buy_kind/market_kind_row.tscn")
const TEMPLATE := preload("res://game/prime/pages/market_buy_kind/market_buy_kind.tscn")
const PAGE := 3
## 每属性 17 行（原生 `Buy_Kind_init` 的循环上限）。
const KIND_COUNT := 17
const VISIBLE_ROWS := 5
const ROW_ORIGIN := Vector2i(13, 35)
const ROW_STEP := 31
const ROW_SIZE := Vector2i(189, 29)

var last_error := ""
var _catalog: Object
var _title_delta_y := 0
var _rows: Array[Row] = []
static var _scene_geometry: Dictionary = {}
## 物种 → 品级（原生 `Ball_stdGradeRGB` 的输入 `kind_specific_84_bits`，即 `attribute_entry`）。
var _grades: Dictionary = {}


func _ready() -> void:
	_ensure_rows(VISIBLE_ROWS)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not $Bounds/Accept.configure_option(catalog, Footer.Glyph.OK) or \
			not $Bounds/Back.configure_option(catalog, Footer.Glyph.BACK):
		last_error = "Market kind footer sprites are unavailable."
		push_error(last_error)
		return false
	$Bounds/Title.text = _text(Msg.Id.MARKET_LIST_TITLE)
	var gameplay: GameplayData = catalog.load_gameplay_catalog()
	_grades.clear()
	if gameplay != null:
		for monster: MonsterDefinition in gameplay.monsters:
			_grades[monster.id] = int(monster.attribute_entry)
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
		var scrollbar := Rect2i(area.position + Vector2i(204, 35), Vector2i(13, 154))
		_scene_geometry = {"panel": area, "rows": rows, "footers": footers, "scrollbar": scrollbar}
		page.free()
	return _scene_geometry


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var data := geometry()
	var state := int(paint.get("window_state", 0))
	var result: Array[Dictionary] = []
	if paint.get("network_market_waiting", false) or state not in UI.BODY_PHASES:
		return result
	var rows: Array = paint.get("network_market_kind_rows", [])
	var count := mini(rows.size(), VISIBLE_ROWS)
	result.append_array(Common.list_regions(data.rows.slice(0, count),
		int(paint.get("network_market_kind_selected", 0))))
	if count > 0:
		result.append_array(Common.scroll_regions(data.scrollbar))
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
	$Bounds/Inner.visible = content
	$Bounds/Ranking.visible = content
	$Bounds/RowsClip.visible = content
	$Bounds/Scrollbar.visible = content
	var rows: Array = paint.get("network_market_kind_rows", [])
	var scroll := int(paint.get("network_market_kind_scroll", 0))
	var selected := int(paint.get("network_market_kind_selected", 0))
	var cursor := int(paint.get("network_market_kind_cursor", scroll + selected))
	$Bounds/Scrollbar.call("set_page", cursor, KIND_COUNT)
	var count := mini(rows.size() - scroll, VISIBLE_ROWS)
	for index in range(_rows.size()):
		var row: Row = _rows[index]
		row.visible = content and index < count
		if not row.visible:
			continue
		row.position = Vector2(0, ROW_STEP * index)
		var entry: Dictionary = rows[scroll + index]
		row.present(entry, index == selected, int(_grades.get(int(entry.get("species", -1)), -1)))
	$Bounds/Accept.visible = state == 4
	$Bounds/Back.visible = state == 4


func _ensure_rows(count: int) -> void:
	while _rows.size() < count:
		var row := ROW_SCENE.instantiate() as Row
		$Bounds/RowsClip/Rows.add_child(row)
		_rows.append(row)
