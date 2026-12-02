extends Node2D
## 未知岛 - 喜欢列表页（原生 `Online_Unknown_Favorite_DrawList@0x5D565`）。
##
## 窗口 228×212 居中于 (86, 14)，标题消息 310「喜欢」；每屏 5 行、行高 26、步距 28，
## 首行 (13, 25)，列表框 (8,22) 212×144，滚动条在 (204,25)。空表画 311「没有喜欢列表.」。
## 行内容在 `island_favorite_row.tscn`；OK 进目标资料页（state 24）、48 开删除确认（318）。
##
## **口径**：原生底部还有一条「添加」输入行（消息 274 + 数字键盘输入电话号码），本地替身按用户名
## 标识、没有号码输入，所以那条输入行不做；加入喜欢列表走随机访问目标页与访问记录页的 48 键。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const SCENE_PATH := "res://game/prime/pages/island_favorite_view/island_favorite_view.tscn"
const ROW_SCENE := preload("res://game/prime/pages/island_favorite_view/island_favorite_row.tscn")
const Row := preload("res://game/prime/pages/island_favorite_view/island_favorite_row.gd")
const IdPad := preload("res://game/prime/pages/island_favorite_view/island_id_pad.gd")
const IslandRuntime = preload("res://game/prime/network/island_runtime/island_runtime.gd")

## 「添加」按钮的矩形（原生输入行的绿键 (10,170,40,22)）。
const ADD_BUTTON := Rect2i(10, 170, 40, 22)

## 每屏行数（原生 `DrawList` 把可见行夹到 5）、行步距、首行位置与行尺寸。
const VISIBLE_ROWS := 5
const ROW_STEP := 28
const ROW_ORIGIN := Vector2i(13, 25)
const ROW_SIZE := Vector2i(189, 26)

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
			not $Bounds/Extra.configure_option(catalog, 2) or \
			not $Bounds/Back.configure_option(catalog, 1):
		last_error = "Unknown-island favorite sprites are unavailable."
		push_error(last_error)
		return false
	$Bounds/Empty.text = _text(Msg.Id.ISLAND_FAVORITE_EMPTY)
	$Bounds/Title.text = _text(Msg.Id.ISLAND_FAVORITE_TITLE)
	$Bounds/AddLabel.text = _text(Msg.Id.ISLAND_ADD)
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
		_scene_geometry = {"panel": area, "footers": footers}
		page.free()
	return _scene_geometry


func layout_geometry() -> Dictionary:
	return geometry()


static func row_rect(index: int) -> Rect2i:
	return Rect2i(ROW_ORIGIN + Vector2i(0, ROW_STEP * index), ROW_SIZE)


## 页脚三键 + 「添加」按钮 + 每行一个命中区：选了的那行发 OK，其余按与光标的距离发上／下键
## （原生 `EFC_mainTouchSET` 的 press_count 同理）。输入态换成数字键盘的 12 个格子。
static func regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if int(paint.get("window_state", 0)) != 4:
		return result
	if paint.get("network_island_input", false):
		return _input_regions()
	var entries: Array = paint.get("network_island_favorites", [])
	var selected := int(paint.get("network_island_favorite_selected", 0))
	var count := mini(entries.size(), VISIBLE_ROWS)
	var first := _first_row(entries.size(), selected)
	for index in range(count):
		var row := index + first
		var region := UI._region(TouchCode.Key.OK if row == selected else
			(TouchCode.Pad.UP if row < selected else TouchCode.Pad.DOWN), row_rect(index))
		region.repeats = maxi(1, absi(row - selected))
		result.append(region)
	result.append(UI._region(IslandRuntime.KEY_ADD, ADD_BUTTON))
	result.append_array(_footer_regions())
	return result


## 输入态：12 个格子（1…9、退格、0、确定）+ 页脚三键。
static func _input_regions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var rects: Array[Rect2i] = IdPad.page_rects()
	var keys: Array[int] = [IslandRuntime.KEY_DIGIT_0 + 1, IslandRuntime.KEY_DIGIT_0 + 2,
		IslandRuntime.KEY_DIGIT_0 + 3, IslandRuntime.KEY_DIGIT_0 + 4,
		IslandRuntime.KEY_DIGIT_0 + 5, IslandRuntime.KEY_DIGIT_0 + 6,
		IslandRuntime.KEY_DIGIT_0 + 7, IslandRuntime.KEY_DIGIT_0 + 8,
		IslandRuntime.KEY_DIGIT_0 + 9, TouchCode.Key.BACK, IslandRuntime.KEY_DIGIT_0,
		TouchCode.Key.OK]
	for index in range(mini(rects.size(), keys.size())):
		result.append(UI._region(keys[index], rects[index]))
	result.append_array(_footer_regions())
	return result


static func _footer_regions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var footers: Array = geometry().footers
	var keys: Array[int] = [TouchCode.Key.OK, UI.PanelKey.DELETE, TouchCode.Key.BACK]
	for index in range(footers.size()):
		result.append(UI._region(keys[index], footers[index]))
	return result


static func _first_row(count: int, selected: int) -> int:
	if count <= VISIBLE_ROWS:
		return 0
	return clampi(selected - VISIBLE_ROWS + 1, 0, count - VISIBLE_ROWS)


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_island_open", false) and \
		int(paint.get("network_island_page", 0)) == 2 and \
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
	var entries: Array = paint.get("network_island_favorites", [])
	var selected := int(paint.get("network_island_favorite_selected", 0))
	var content_visible := state in UI.BODY_PHASES
	var input_open: bool = paint.get("network_island_input", false)
	$Bounds/ListFrame.visible = content_visible and not input_open
	$Bounds/Empty.visible = content_visible and not input_open and entries.is_empty()
	$Bounds/Scrollbar.visible = content_visible and not input_open and entries.size() > 1
	$Bounds/IdPad.visible = content_visible and input_open
	$Bounds/InputFrame.visible = content_visible
	$Bounds/AddButton.visible = content_visible
	$Bounds/InputCaret.visible = content_visible and input_open
	$Bounds/InputText.text = str(paint.get("network_island_input_text", "")) \
		if input_open else ""
	$Bounds/Accept.visible = state == 4
	$Bounds/Extra.visible = state == 4
	$Bounds/Back.visible = state == 4
	_present_rows(entries, selected, content_visible and not input_open)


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
	if entries.size() > 1:
		$Bounds/Scrollbar.set_page(first, entries.size())


func _ensure_rows(count: int) -> void:
	while _rows.size() < count:
		var row := ROW_SCENE.instantiate() as Row
		$Bounds.add_child(row)
		_rows.append(row)
