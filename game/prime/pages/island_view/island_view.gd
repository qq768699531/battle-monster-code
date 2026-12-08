extends Node2D
## 未知岛主页。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const SCENE_PATH := "res://game/prime/pages/island_view/island_view.tscn"

var last_error := ""
var _catalog: Object
@onready var _bounds: Control = $Bounds
@onready var _body_clip: Control = $Bounds/BodyClip
@onready var _information: Control = $Bounds/BodyClip/Body/Information
@onready var _level_icon: TextureRect = $Bounds/BodyClip/Body/Information/LevelIcon
@onready var _experience_icon: TextureRect = $Bounds/BodyClip/Body/Information/ExperienceIcon
@onready var _buttons: VBoxContainer = $Bounds/BodyClip/Body/Buttons
## 入口按钮（302 My未知岛／303 随机访问／304 喜欢／305 访问记录）。
const BUTTON_IDS: Array[int] = [Msg.Id.ISLAND_MY, Msg.Id.ISLAND_RANDOM_VISIT,
	Msg.Id.ISLAND_FAVORITE, Msg.Id.ISLAND_HISTORY]
@onready var _heading: Control = $Bounds/BodyClip/Body/Information/Heading
@onready var _level: Control = $Bounds/BodyClip/Body/Information/Level
@onready var _experience: Control = $Bounds/BodyClip/Body/Information/Experience
@onready var _my_visits_heading: Control = $Bounds/BodyClip/Body/Information/MyVisitsHeading
@onready var _my_visits: Control = $Bounds/BodyClip/Body/Information/MyVisits
@onready var _total_visits_heading: Control = $Bounds/BodyClip/Body/Information/TotalVisitsHeading
@onready var _total_visits: Control = $Bounds/BodyClip/Body/Information/TotalVisits


func _ready() -> void:
	$Frame.set_content(_bounds)
	$Frame.set_body_content(_body_clip)
	_body_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	var icons: Texture2D = catalog.load_window_frame(7)
	if icons == null or not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Unknown-island interface sprites are unavailable."
		push_error(last_error)
		return false
	_level_icon.texture.atlas = icons
	_experience_icon.texture.atlas = icons
	return true


static func geometry() -> Dictionary:
	return UI.scene_geometry(SCENE_PATH)


func layout_geometry() -> Dictionary:
	var bounds: Control
	if is_node_ready():
		bounds = _bounds
	else:
		bounds = $Bounds
	var buttons: VBoxContainer
	if is_node_ready():
		buttons = _buttons
	else:
		buttons = $Bounds/BodyClip/Body/Buttons
	var result := UI.menu_geometry(bounds, buttons, [])
	result.footers = [$Frame.footer_rect(WindowTransition.FooterSlot.LEFT),
		$Frame.footer_rect(WindowTransition.FooterSlot.RIGHT)]
	return result


static func regions(paint: Dictionary) -> Array[Dictionary]:
	return UI.menu_regions(paint.get("network_island_geometry", geometry()),
		int(paint.get("network_island_selected", 0)), int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)))


func presentation_window() -> Control:
	return $Frame


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_island_open", false) and \
		int(paint.get("network_island_page", 0)) == 0 and \
		not paint.get("network_detail", false) and state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	if not visible:
		return
	modulate.a = $Frame.present_player_phase(state, false, self)
	$Frame.set_title(_text(Msg.Id.ISLAND_TITLE))
	var content_visible := true
	_buttons.visible = content_visible
	_information.visible = content_visible
	for index in range(BUTTON_IDS.size()):
		var button = _buttons.get_child(index)
		button.caption = _text(BUTTON_IDS[index])
		button.selected = index == int(paint.get("network_island_selected", 0))
	var my: Dictionary = paint.get("network_island_my", {})
	_heading.text = _text(Msg.Id.ISLAND_MY_INFO)
	_my_visits_heading.text = _text(Msg.Id.ISLAND_MY_VISITS)
	_total_visits_heading.text = _text(Msg.Id.ISLAND_TOTAL_VISITS)
	_level.text = _number(my.get("level", -1))
	var experience: Array = my.get("experience", [])
	var experience_text := "--/--"
	if experience.size() == 2:
		experience_text = "%d/%d" % [int(experience[0]), int(experience[1])]
	_experience.text = experience_text
	var my_visits_text := "--"
	if int(my.get("my_visits", -1)) >= 0:
		my_visits_text = _text(Msg.Id.ISLAND_VISITS_COUNT) % int(my.get("my_visits", -1))
	_my_visits.text = my_visits_text
	var visits_text := "--"
	if int(my.get("visits", -1)) >= 0:
		visits_text = _text(Msg.Id.ISLAND_VISITS_COUNT) % int(my.get("visits", -1))
	_total_visits.text = visits_text
	$Frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)


## 未拿到的数值画 `--`（原生没有「未知」形态，但本地服务确实可能还没有快照）。
func _number(value: Variant) -> String:
	if value is int and int(value) >= 0:
		return str(int(value))
	return "--"
