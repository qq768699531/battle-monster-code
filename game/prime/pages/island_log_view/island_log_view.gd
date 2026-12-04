extends Node2D
## 未知岛 - 访问记录页（原生 `Online_Unknown_Log_DrawList@0x5D1C4`）。
##
## 窗口 228×212 居中于 (86, 14)，标题消息 319「访问记录」；每屏 6 行、行高 26、步距 28，
## 首行 (13, 25)，列表框 (8,22) 212×172，滚动条在 (204,25)。空表画 320「没有访问记录.」。
## 行内容在 `island_log_row.tscn`。原生本页 OK 不生效，48 对选中的那条开「加喜欢」确认（317）。
## 页脚只有中键与返回：原生 style 528386 = 0x80000（第 8 张 FAVOURITE）| 0x1000 | 0x2，
## 没有 0x20，所以不画左页脚；空表时 style 回 4098（0x1002），中键也不画。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const SCENE_PATH := "res://game/prime/pages/island_log_view/island_log_view.tscn"
const ROW_SCENE := preload("res://game/prime/pages/island_log_view/island_log_row.tscn")
const Row := preload("res://game/prime/pages/island_log_view/island_log_row.gd")

## 每屏行数（原生 `DrawList` 把可见行夹到 6，`JC_knlSTART(...,1,6)` 同值）。
const VISIBLE_ROWS := 6
const ROW_STEP := 28
const ROW_ORIGIN := Vector2i(13, 25)
const ROW_SIZE := Vector2i(189, 26)
## scrollbar.tscn 的 Arrow 切片高度；点击区与实际箭头一致。
const SCROLL_ARROW_HEIGHT := 8

var last_error := ""
var _catalog: Object
var _title_delta_y := 0
var _rows: Array[Row] = []
static var _scene_geometry: Dictionary = {}


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not $Bounds/Accept.configure_option(catalog, 0) or \
			not $Bounds/Extra.configure_option(catalog, Footer.Glyph.FAVOURITE) or \
			not $Bounds/Back.configure_option(catalog, 1):
		last_error = "Unknown-island log sprites are unavailable."
		push_error(last_error)
		return false
	$Bounds/Empty.text = _text(Msg.Id.ISLAND_LOG_EMPTY)
	$Bounds/Title.text = _text(Msg.Id.ISLAND_LOG_TITLE)
	return true


static func geometry() -> Dictionary:
	if _scene_geometry.is_empty():
		var page: Node = load(SCENE_PATH).instantiate()
		var bounds: Control = page.get_node("Bounds")
		var area := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
		var footers: Array[Rect2i] = []
		for footer: Control in [page.get_node("Bounds/Accept"), page.get_node("Bounds/Extra"),
				page.get_node("Bounds/Back")]:
			footers.append(UI.control_rect(footer, area))
		_scene_geometry = {"panel": area, "footers": footers,
			"scrollbar": UI.control_rect(page.get_node("Bounds/Scrollbar"), area)}
		page.free()
	return _scene_geometry


func layout_geometry() -> Dictionary:
	return geometry()


static func row_rect(index: int) -> Rect2i:
	return Rect2i(ROW_ORIGIN + Vector2i(0, ROW_STEP * index), ROW_SIZE)


## 页脚：中键加喜欢（只有表里有记录时才有）+ 返回；行命中区把非选中行映射成上／下键。
static func regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if int(paint.get("window_state", 0)) != 4:
		return result
	var entries: Array = paint.get("network_island_logs", [])
	var selected := int(paint.get("network_island_log_selected", 0))
	var count := mini(entries.size(), VISIBLE_ROWS)
	var first := _first_row(entries.size(), selected)
	for index in range(count):
		var row := index + first
		var region := UI._region(TouchCode.Key.OK if row == selected else
			(TouchCode.Pad.UP if row < selected else TouchCode.Pad.DOWN),
			Rect2i(geometry().panel.position + row_rect(index).position, ROW_SIZE))
		region.repeats = maxi(1, absi(row - selected))
		result.append(region)
	if not entries.is_empty():
		var scrollbar: Rect2i = geometry().scrollbar
		result.append(UI._region(TouchCode.Pad.UP,
			Rect2i(scrollbar.position, Vector2i(scrollbar.size.x, SCROLL_ARROW_HEIGHT))))
		result.append(UI._region(TouchCode.Pad.DOWN,
			Rect2i(scrollbar.end - Vector2i(scrollbar.size.x, SCROLL_ARROW_HEIGHT),
				Vector2i(scrollbar.size.x, SCROLL_ARROW_HEIGHT))))
	var footers: Array = geometry().footers
	if not entries.is_empty():
		result.append(UI._region(UI.PanelKey.MIDDLE, footers[1]))
	result.append(UI._region(TouchCode.Key.BACK, footers[2]))
	return result


static func _first_row(count: int, selected: int) -> int:
	if count <= VISIBLE_ROWS:
		return 0
	return clampi(selected - VISIBLE_ROWS + 1, 0, count - VISIBLE_ROWS)


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_island_open", false) and \
		int(paint.get("network_island_page", 0)) == 3 and \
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
	var entries: Array = paint.get("network_island_logs", [])
	var selected := int(paint.get("network_island_log_selected", 0))
	var content_visible := state in UI.BODY_PHASES
	$Bounds/ListFrame.visible = content_visible
	$Bounds/Empty.visible = content_visible and entries.is_empty()
	$Bounds/Scrollbar.visible = content_visible
	$Bounds/Accept.visible = false  # 原生本页没有左页脚（style 528386／4098 都不含 0x20）
	$Bounds/Extra.visible = state == 4 and not entries.is_empty()
	$Bounds/Back.visible = state == 4
	_present_rows(entries, selected, content_visible)


func _present_rows(entries: Array, selected: int, content_visible: bool) -> void:
	var first := _first_row(entries.size(), selected)
	var count := mini(entries.size(), VISIBLE_ROWS)
	_ensure_rows(count)
	for index in range(_rows.size()):
		var row: Row = _rows[index]
		row.visible = content_visible and index < count
		if not row.visible:
			continue
		row.position = Vector2(ROW_ORIGIN + Vector2i(0, ROW_STEP * index))
		row.present(entries[index + first], index + first == selected)
	$Bounds/Scrollbar.set_page(selected, entries.size())


func _ensure_rows(count: int) -> void:
	while _rows.size() < count:
		var row := ROW_SCENE.instantiate() as Row
		$Bounds.add_child(row)
		_rows.append(row)
