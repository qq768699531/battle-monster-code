extends Node2D
## 未知岛 - 目标用户资料页（原生 `Online_Unknown_Target_DrawInfo@0x5C418`）。
##
## 三种来源共用这一页：本人（标题 321 My未知岛）、随机访问（322 随机访问）、从喜欢列表进（323 喜欢）；
## 标题由 `network_island_target_origin` 选，BACK 的去向在状态机里，页面不管。
## 窗口 200×177 居中于 (100, 31)；信息卡 (10,25) 180×131，LEVEL／EXP 图标是
## `Menu_winDrawIcon7` 的原图集 29×5 切片（行索引 0 = LEVEL、3 = EXP）。
##
## 进岛确认（324）与加喜欢确认（317）不在这页：走 Prime 统一模态（`island_runtime.gd` 开，
## `dialog_view` 的 `$Modal` 画）；结果提示走 Prime 警告框。本页只画资料。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const IslandId = preload("res://engine/data/island_id/island_id.gd")
const SCENE_PATH := "res://game/prime/pages/island_target_view/island_target_view.tscn"

## 三种来源的标题（原生 321／322／323，按 `current_state_index_bits` 22／23／24 选）。
const TITLE_IDS: Array[int] = [Msg.Id.ISLAND_MY_TITLE, Msg.Id.ISLAND_RANDOM_TITLE,
	Msg.Id.ISLAND_FAVORITE_PAGE_TITLE]

var last_error := ""
var _catalog: Object
var _title_delta_y := 0
static var _scene_geometry: Dictionary = {}


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	var icons: Texture2D = catalog.load_window_frame(7)
	if icons == null or not $Bounds/Accept.configure_option(catalog, 0) or \
			not $Bounds/Extra.configure_option(catalog, 2) or \
			not $Bounds/Back.configure_option(catalog, 1):
		last_error = "Unknown-island target sprites are unavailable."
		push_error(last_error)
		return false
	$Bounds/Information/LevelIcon.texture.atlas = icons
	$Bounds/Information/ExperienceIcon.texture.atlas = icons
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


## 页脚三键：确定（开进岛确认）、48（开加喜欢确认，只对随机访问来的目标有意义）、返回。
static func regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if int(paint.get("window_state", 0)) != 4:
		return result
	var footers: Array = geometry().footers
	var keys: Array[int] = [TouchCode.Key.OK, UI.PanelKey.DELETE, TouchCode.Key.BACK]
	for index in range(footers.size()):
		result.append(UI._region(keys[index], footers[index]))
	return result


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_island_open", false) and \
		int(paint.get("network_island_page", 0)) == 1 and \
		not paint.get("network_detail", false) and state != -4
	if not visible:
		return
	var bounds: Control = $Bounds
	var normal := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
	var rect := UI.box4_window_rect(normal, state)
	var delta := rect.position - normal.position
	$Frame.phase = state
	modulate.a = UI.phase_alpha(state)
	var origin := clampi(int(paint.get("network_island_target_origin", 0)), 0, 2)
	$Bounds/Title.text = _text(TITLE_IDS[origin])
	_title_delta_y = UI.follow_window_title($Bounds/Title, delta.y, _title_delta_y)
	$Bounds/Information.visible = state in UI.BODY_PHASES
	$Bounds/Accept.visible = state == 4
	$Bounds/Extra.visible = state == 4
	$Bounds/Back.visible = state == 4
	var target: Dictionary = paint.get("network_island_target", {})
	# 本人的编号要完整读得出来（好告诉别人）；别人的照原生 `Online_phnCONVERT2` 掩码。
	$Bounds/Information/Identity.text = IslandId.grouped_text(str(target.get("id", ""))) \
		if origin == 0 else IslandId.masked(str(target.get("id", "")))
	$Bounds/Information/Level.text = _number(target.get("level", -1))
	$Bounds/Information/Experience.text = _experience(target.get("experience", []))
	$Bounds/Information/MyVisits.text = _visits(target.get("my_visits", -1))
	$Bounds/Information/TotalVisits.text = _visits(target.get("visits", -1))


static func _number(value: Variant) -> String:
	return str(int(value)) if value is int and int(value) >= 0 else "--"


static func _experience(value: Variant) -> String:
	if value is Array and value.size() == 2:
		return "%d/%d" % [int(value[0]), int(value[1])]
	return "--/--"


func _visits(value: Variant) -> String:
	if value is int and int(value) >= 0:
		return _text(Msg.Id.ISLAND_VISITS_COUNT) % int(value)
	return "--"
