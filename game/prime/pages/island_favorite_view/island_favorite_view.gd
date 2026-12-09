extends Node2D
## 未知岛 - 喜欢列表页（原生 `Online_Unknown_Favorite_DrawList@0x5D565`）。
##
## 窗口 228×212 居中于 (86, 14)，标题消息 310「喜欢」；每屏 5 行、行高 26、步距 28，
## 首行 (13, 25)，列表框 (8,22) 212×144，滚动条在 (204,25)。空表画 311「没有喜欢列表.」。
## 行内容在 `island_favorite_row.tscn`；OK 进目标资料页（state 24）、48 开删除确认（318）。
##
## 编号输入使用本地服务的岛编号与屏幕数字键盘；方向键和手柄可选择键位。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const SCENE_PATH := "res://game/prime/pages/island_favorite_view/island_favorite_view.tscn"
const ROW_SCENE := preload("res://game/prime/pages/island_favorite_view/island_favorite_row.tscn")
const Row := preload("res://game/prime/pages/island_favorite_view/island_favorite_row.gd")
const IdInput := preload("res://game/prime/pages/id_input/id_input.gd")
const IslandRuntime = preload("res://game/prime/network/island_runtime/island_runtime.gd")

## 添加行的矩形；整行都能打开输入。
const ADD_BUTTON := Rect2i(8, 168, 212, 26)

## 每屏行数（原生 `DrawList` 把可见行夹到 5）、行步距、首行位置与行尺寸。
const VISIBLE_ROWS := 5
const ROW_STEP := 28
const ROW_ORIGIN := Vector2i(13, 25)
const ROW_SIZE := Vector2i(189, 26)

var last_error := ""
var _catalog: Object
var _rows: Array[Row] = []
static var _scene_geometry: Dictionary = {}


@onready var id_input: Node2D = $IdInput
@onready var _bounds: Control = $Bounds
@onready var _body_clip: Control = $Bounds/BodyClip
@onready var _list_frame: Control = $Bounds/BodyClip/Body/ListFrame
@onready var _empty: Control = $Bounds/BodyClip/Body/Empty
@onready var _scrollbar: Control = $Bounds/BodyClip/Body/Scrollbar


func _ready() -> void:
	id_input.mount_row($Bounds/BodyClip/Body)
	$Frame.set_content(_bounds)
	$Frame.set_body_content(_body_clip)
	_body_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.MIDDLE, Footer.Glyph.DELETE) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Unknown-island favorite sprites are unavailable."
		push_error(last_error)
		return false
	_empty.text = _text(Msg.Id.ISLAND_FAVORITE_EMPTY)
	$Frame.set_title(_text(Msg.Id.ISLAND_FAVORITE_TITLE))
	id_input.set_caption(_text(Msg.Id.ISLAND_ADD))
	return true


static func geometry() -> Dictionary:
	if _scene_geometry.is_empty():
		var page: Node = load(SCENE_PATH).instantiate()
		var bounds: Control = page.get_node("Bounds")
		var area := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
		var footers: Array[Rect2i] = []
		var frame: Control = page.get_node("Frame")
		for slot in [WindowTransition.FooterSlot.LEFT, WindowTransition.FooterSlot.MIDDLE,
				WindowTransition.FooterSlot.RIGHT]:
			footers.append(frame.footer_rect(slot))
		_scene_geometry = {"panel": area, "footers": footers,
			"touch_keys": page.get_node("IdInput").key_rects()}
		page.free()
	return _scene_geometry


func layout_geometry() -> Dictionary:
	return geometry()


static func row_rect(index: int) -> Rect2i:
	return Rect2i(ROW_ORIGIN + Vector2i(0, ROW_STEP * index), ROW_SIZE)


## 页脚三键 + 「添加」按钮 + 每行一个命中区：选了的那行发 OK，其余按与光标的距离发上／下键
## （原生 `EFC_mainTouchSET` 的 press_count 同理）。输入态用两侧的数字和确认键。
static func regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)) != UI.WINDOW_PHASE.STABLE:
		return result
	if paint.get("network_island_input", false):
		if paint.get("network_island_editing", false):
			return IdInput.regions(geometry().touch_keys)
		var footers: Array = geometry().footers
		return [UI._region(TouchCode.Key.OK, footers[0]), UI._region(TouchCode.Key.BACK, footers[2]),
			UI._region(IslandRuntime.KEY_ADD,
				Rect2i(geometry().panel.position + ADD_BUTTON.position, ADD_BUTTON.size))]
	var entries: Array = paint.get("network_island_favorites", [])
	var selected := int(paint.get("network_island_favorite_selected", 0))
	var count := mini(entries.size(), VISIBLE_ROWS)
	var first := _first_row(entries.size(), selected)
	for index in range(count):
		var row := index + first
		var region := UI._region(UI.selection_key(row, selected),
			Rect2i(geometry().panel.position + row_rect(index).position, ROW_SIZE))
		region.repeats = maxi(1, absi(row - selected))
		result.append(region)
	result.append(UI._region(IslandRuntime.KEY_ADD,
		Rect2i(geometry().panel.position + ADD_BUTTON.position, ADD_BUTTON.size)))
	result.append_array(_footer_regions())
	return result


static func _footer_regions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var footers: Array = geometry().footers
	var keys: Array[int] = [TouchCode.Key.OK, UI.PanelKey.MIDDLE, TouchCode.Key.BACK]
	for index in range(footers.size()):
		result.append(UI._region(keys[index], footers[index]))
	return result


static func _first_row(count: int, selected: int) -> int:
	if count <= VISIBLE_ROWS:
		return 0
	return clampi(selected - VISIBLE_ROWS + 1, 0, count - VISIBLE_ROWS)


func presentation_window() -> Control:
	return $Frame


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_island_open", false) and \
		int(paint.get("network_island_page", 0)) == 2 and \
		not paint.get("network_detail", false) and state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	if not visible:
		return
	modulate.a = $Frame.present_player_phase(state, false, self)
	var entries: Array = paint.get("network_island_favorites", [])
	var selected := int(paint.get("network_island_favorite_selected", 0))
	var content_visible := true
	var input_open: bool = paint.get("network_island_input", false)
	var editing := input_open and bool(paint.get("network_island_editing", false))
	_list_frame.visible = content_visible
	_empty.visible = content_visible and entries.is_empty()
	_scrollbar.visible = content_visible and entries.size() > 1
	var cursor := int(paint.get("network_island_input_cursor", 0))
	var input_text := ""
	if input_open:
		input_text = str(paint.get("network_island_input_text", ""))
	id_input.present(content_visible, input_open and not paint.get("network_island_submit_selected", false), state == UI.WINDOW_PHASE.STABLE and editing,
		input_text, cursor,
		int(paint.get("number_pad_pressed_digit", -1)), bool(paint.get("number_pad_digit_held", false)))
	$Frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, not editing)
	$Frame.set_footer_selected(WindowTransition.FooterSlot.LEFT,
		input_open and bool(paint.get("network_island_submit_selected", false)))
	$Frame.set_footer_visible(WindowTransition.FooterSlot.MIDDLE, not input_open)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, not editing)
	_present_rows(entries, selected, content_visible, input_open)


func _present_rows(entries: Array, selected: int, content_visible: bool, input_open: bool) -> void:
	var first := _first_row(entries.size(), selected)
	var count := mini(entries.size(), VISIBLE_ROWS)
	_ensure_rows(count)
	for index in range(_rows.size()):
		var row: Row = _rows[index]
		row.visible = content_visible and index < count
		if not row.visible:
			continue
		row.position = Vector2(ROW_ORIGIN + Vector2i(0, ROW_STEP * index))
		row.present(entries[index + first], not input_open and index + first == selected)
	if entries.size() > 1:
		_scrollbar.set_page(first, entries.size())


func _ensure_rows(count: int) -> void:
	while _rows.size() < count:
		var row := ROW_SCENE.instantiate() as Row
		_body_clip.add_child(row)
		_rows.append(row)
