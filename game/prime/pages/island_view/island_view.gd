extends Node2D
## 未知岛主页。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const SCENE_PATH := "res://game/prime/pages/island_view/island_view.tscn"

var last_error := ""
var _catalog: Object
## 入口按钮（302 My未知岛／303 随机访问／304 喜欢）。
const BUTTON_IDS: Array[int] = [Msg.Id.ISLAND_MY, Msg.Id.ISLAND_RANDOM_VISIT, Msg.Id.ISLAND_FAVORITE]
var _title_delta_y := 0


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	var icons: Texture2D = catalog.load_window_frame(7)
	if icons == null or not $Bounds/Accept.configure_option(catalog, 0) or not $Bounds/Back.configure_option(catalog, 1):
		last_error = "Unknown-island interface sprites are unavailable."
		push_error(last_error)
		return false
	$Bounds/Information/LevelIcon.texture.atlas = icons
	$Bounds/Information/ExperienceIcon.texture.atlas = icons
	return true


static func geometry() -> Dictionary:
	return UI.scene_geometry(SCENE_PATH)


func layout_geometry() -> Dictionary:
	return UI.page_geometry(self)


static func regions(paint: Dictionary) -> Array[Dictionary]:
	return UI.menu_regions(paint.get("network_island_geometry", geometry()),
		int(paint.get("network_island_selected", 0)), int(paint.get("window_state", 0)))


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_island_open", false) and \
		not paint.get("network_detail", false) and state != -4
	if not visible:
		return
	var bounds: Control = $Bounds
	var normal := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
	var rect := UI.box4_window_rect(normal, state)
	var delta := rect.position - normal.position
	$Frame.phase = state
	modulate.a = UI.phase_alpha(state)
	$Bounds/Title.text = _text(Msg.Id.ISLAND_TITLE)
	_title_delta_y = UI.follow_window_title($Bounds/Title, delta.y, _title_delta_y)
	var content_visible := state in UI.BODY_PHASES
	$Bounds/Buttons.visible = content_visible
	$Bounds/Information.visible = content_visible
	for index in range(4):
		var button = $Bounds/Buttons.get_child(index)
		button.caption = _text(BUTTON_IDS[index])
		button.selected = index == int(paint.get("network_island_selected", 0))
	var info = $Bounds/Information
	info.get_node("Heading").text = _text(Msg.Id.ISLAND_MY_INFO)
	info.get_node("MyVisitsHeading").text = _text(Msg.Id.ISLAND_MY_VISITS)
	info.get_node("TotalVisitsHeading").text = _text(Msg.Id.ISLAND_TOTAL_VISITS)
	info.get_node("Level").text = "--"
	info.get_node("Experience").text = "--/--"
	info.get_node("MyVisits").text = _text(Msg.Id.ISLAND_VISITS_COUNT).replace("%d", "--")
	info.get_node("TotalVisits").text = _text(Msg.Id.ISLAND_VISITS_COUNT).replace("%d", "--")
	$Bounds/Accept.visible = state == 4
	$Bounds/Back.visible = state == 4
