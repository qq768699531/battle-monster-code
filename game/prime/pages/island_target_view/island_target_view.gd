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
##
## 页脚按来源分档（原生 `EFC_mainTouchSTYLE` 的 `ONLINE_STATE_TARGET_USER_PROFILE_22／23／24`）：
## 22 本人、24 从喜欢列表进来只有确定／返回（style 4130）；23 随机访问多一个中键，
## 图标是 `Menu_battleDrawIcon17` 第 8 张 FAVOURITE（style 528418 的 0x80000 位）＝加喜欢。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const SCENE_PATH := "res://game/prime/pages/island_target_view/island_target_view.tscn"

## 三种来源的标题（原生 321／322／323，按 `current_state_index_bits` 22／23／24 选）。
const TITLE_IDS: Array[int] = [Msg.Id.ISLAND_MY_TITLE, Msg.Id.ISLAND_RANDOM_TITLE,
	Msg.Id.ISLAND_FAVORITE_PAGE_TITLE]

## 三种来源（原生 `current_state_index_bits` 22／23／24 → 0／1／2，同时是 `TITLE_IDS` 的下标）。
enum Origin {
	SELF,
	RANDOM,
	FAVORITE,
}

var last_error := ""
var _catalog: Object
static var _scene_geometry: Dictionary = {}
@onready var _bounds: Control = $Bounds
@onready var _body_clip: Control = $Bounds/BodyClip
@onready var _information: Control = $Bounds/BodyClip/Body/Information
@onready var _level_icon: TextureRect = $Bounds/BodyClip/Body/Information/LevelIcon
@onready var _experience_icon: TextureRect = $Bounds/BodyClip/Body/Information/ExperienceIcon
@onready var _identity: Control = $Bounds/BodyClip/Body/Information/Identity
@onready var _level: Control = $Bounds/BodyClip/Body/Information/Level
@onready var _experience_label: Control = $Bounds/BodyClip/Body/Information/Experience
@onready var _my_visits: Control = $Bounds/BodyClip/Body/Information/MyVisits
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
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.MIDDLE, Footer.Glyph.FAVOURITE) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Unknown-island target sprites are unavailable."
		push_error(last_error)
		return false
	_level_icon.texture.atlas = icons
	_experience_icon.texture.atlas = icons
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
		_scene_geometry = {"panel": area, "footers": footers}
		page.free()
	return _scene_geometry


func layout_geometry() -> Dictionary:
	return geometry()


## 页脚：确定（开进岛确认）与返回；只有随机访问来的目标才有中键（48＝加喜欢）。
static func regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)) != UI.WINDOW_PHASE.STABLE:
		return result
	var footers: Array = geometry().footers
	result.append(UI._region(TouchCode.Key.OK, footers[0]))
	if _origin(paint) == Origin.RANDOM:
		result.append(UI._region(UI.PanelKey.MIDDLE, footers[1]))
	result.append(UI._region(TouchCode.Key.BACK, footers[2]))
	return result


## 来源序号：0 本人／1 随机访问／2 从喜欢列表进来。
static func _origin(paint: Dictionary) -> int:
	return clampi(int(paint.get("network_island_target_origin", 0)), 0, 2)


func presentation_window() -> Control:
	return $Frame


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_island_open", false) and \
		int(paint.get("network_island_page", 0)) == 1 and \
		not paint.get("network_detail", false) and state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	if not visible:
		return
	modulate.a = $Frame.present_player_phase(state, false, self)
	var origin := _origin(paint)
	$Frame.set_title(_text(TITLE_IDS[origin]))
	_information.visible = true
	$Frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.MIDDLE, origin == Origin.RANDOM)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
	var target: Dictionary = paint.get("network_island_target", {})
	# 本人的编号要完整读得出来（好告诉别人）；别人的照原生 `Online_phnCONVERT2` 掩码。
	_identity.text = IslandId.grouped_text(str(target.get("id", ""))) \
		if origin == Origin.SELF else IslandId.masked(str(target.get("id", "")))
	_level.text = _number(target.get("level", -1))
	_experience_label.text = _experience(target.get("experience", []))
	_my_visits.text = _visits(target.get("my_visits", -1))
	_total_visits.text = _visits(target.get("visits", -1))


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
