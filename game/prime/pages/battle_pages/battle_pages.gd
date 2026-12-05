extends Node2D
## 战斗区域子页：排行、好友、日志、挑战说明及双方阵容。
## 排名战／排行／友谊战／战斗记录复用 engine 的 icon_scroll_list；行几何分别对照
## Online_Basic_DrawRankingData、Online_Friendly_List_DrawItem、Online_Basic_DrawLogData。
## SCORE 使用本地服务 rating，不拿 wins 代替积分；PHONE 使用真实编号，缺字段不造数。
## 标题、正文与页脚交给通用窗口，开合时由同一播放器驱动裁切和位置。

signal friend_focus_requested
signal friend_name_changed(value: String)
signal friend_name_submitted

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Runtime = preload("res://game/prime/title/battle_zone_runtime/battle_zone_runtime.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const IconList = preload("res://engine/ui/icon_scroll_list/icon_scroll_list.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const PANEL_ORIGIN := Vector2i(86, 14)

@export var ranking_heading: Texture2D
@export var log_heading: Texture2D

var last_error := ""
var _catalog: Object
var _extra_glyph := Footer.Glyph.FRIEND
var _showing_target := false
static var _geometry: Dictionary = {}
@onready var ranked_list: Control = $Bounds/BodyClip/Body/RankedList
@onready var friendly_list: Control = $Bounds/BodyClip/Body/FriendlyList
@onready var log_list: Control = $Bounds/BodyClip/Body/LogList
@onready var add_row: Control = $Bounds/BodyClip/Body/AddEntry
@onready var own_team: Control = $Bounds/BodyClip/Body/TargetOwn
@onready var opponent_team: Control = $Bounds/BodyClip/Body/TargetOpponent
@onready var challenge_view: Control = $Bounds/BodyClip/Body/Challenge
@onready var ranking_list: Control = $Bounds/BodyClip/Body/RankingList
@onready var ranking_own: Control = $Bounds/BodyClip/Body/RankingOwn
@onready var ranking_heading_icon: TextureRect = $Bounds/BodyClip/Body/RankingHeading
@onready var _bounds: Control = $Bounds
@onready var _body_clip: Control = $Bounds/BodyClip
@onready var _list_heading: TextureRect = $Bounds/BodyClip/Body/ListHeading
@onready var _empty: Control = $Bounds/BodyClip/Body/Empty
@onready var number_pad: Node2D = $TouchNumberPad
@onready var touch_keys: Node2D = $TouchKeys


func _ready() -> void:
	touch_keys.set_interactive(false)
	$Frame.set_content(_bounds)
	$Frame.set_body_content(_body_clip)
	_body_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	add_row.set_caption(catalog.text_message(Msg.SOURCE, 274))
	if not own_team.configure(catalog) or not opponent_team.configure(catalog):
		last_error = "Battle team preview resources are unavailable."
		return false
	challenge_view.configure(catalog)
	var ranking_icons: Texture2D = catalog.load_window_frame(9)
	if ranking_icons == null:
		last_error = "Ranking heading sprite is unavailable."
		return false
	var heading := AtlasTexture.new()
	heading.atlas = ranking_icons
	heading.region = Rect2(0, 0, 48, 5)
	ranking_heading_icon.texture = heading
	ranking_own.set_icons(ranking_list.icons)
	if not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.MIDDLE, _extra_glyph):
		last_error = "Battle page footer sprites are unavailable."
		return false
	return true


static func _visible_rows(page: int) -> int:
	return 5 if page in [Runtime.Page.FRIENDLY, Runtime.Page.RANKING] else 6


static func _first(count: int, selected: int, limit: int) -> int:
	return clampi(selected - limit + 1, 0, maxi(0, count - limit))


func layout_geometry() -> Dictionary:
	var panel := Rect2i(Vector2i($Bounds.position), Vector2i($Bounds.size))
	return {"panel": panel, "accept": $Frame.footer_rect(WindowTransition.FooterSlot.LEFT),
		"back": $Frame.footer_rect(WindowTransition.FooterSlot.RIGHT),
		"extra": $Frame.footer_rect(WindowTransition.FooterSlot.MIDDLE),
		"friend_add": UI.control_rect($Bounds/BodyClip/Body/AddEntry, panel),
		"touch_keys": $TouchKeys.key_rects(),
		"icon_lists": {
			Runtime.Page.RANKED: $Bounds/BodyClip/Body/RankedList.hit_regions(6, 0),
			Runtime.Page.RANKING: $Bounds/BodyClip/Body/RankingList.hit_regions(5, 0),
			Runtime.Page.FRIENDLY: $Bounds/BodyClip/Body/FriendlyList.hit_regions(5, 0),
			Runtime.Page.LOG: $Bounds/BodyClip/Body/LogList.hit_regions(6, 0)}}


static func geometry() -> Dictionary:
	if _geometry.is_empty():
		var scene: Node = load("res://game/prime/pages/battle_pages/battle_pages.tscn").instantiate()
		_geometry = scene.layout_geometry()
		scene.free()
	return _geometry


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)) != UI.WINDOW_PHASE.STABLE or \
			paint.get("network_request_pending", false):
		return result
	var page := int(paint.get("network_battle_page", 0))
	if page == Runtime.Page.HOME:
		return result
	var entries: Array = paint.get("network_battle_entries", [])
	var selected := int(paint.get("network_battle_list_selected", 0))
	var editing: bool = paint.get("network_battle_friend_input", false)
	if page == Runtime.Page.FRIENDLY and editing:
		var rects := TouchNumberPad.digit_rects()
		for index in rects.size():
			result.append(UI._region(UI.NUMBER_PAD_DIGIT_0 + TouchNumberPad.DIGITS[index], rects[index]))
		for key: int in geometry().touch_keys:
			result.append(UI._region(key, geometry().touch_keys[key]))
		return result
	if page in [Runtime.Page.RANKED, Runtime.Page.FRIENDLY, Runtime.Page.RANKING, Runtime.Page.LOG] and not editing:
		var limit := _visible_rows(page)
		var first := _first(entries.size(), selected, limit)
		var icon_lists: Dictionary = geometry().icon_lists
		for hit: Dictionary in icon_lists.get(page, []):
			var kind: int = hit.kind
			var row: int = first + int(hit.get("index", 0))
			if entries.is_empty() or (kind == IconList.Hit.ROW and row >= entries.size()):
				continue
			var key := TouchCode.Pad.UP if kind == IconList.Hit.UP else TouchCode.Pad.DOWN
			if kind == IconList.Hit.ROW:
				key = TouchCode.Key.OK if row == selected else \
					(TouchCode.Pad.UP if row < selected else TouchCode.Pad.DOWN)
			var rect: Rect2i = hit.rect
			var region := UI._region(key, Rect2i(geometry().panel.position + rect.position, rect.size))
			region.repeats = maxi(1, absi(row - selected)) if kind == IconList.Hit.ROW else 1
			result.append(region)
	if page != Runtime.Page.RANKING and (not entries.is_empty() or editing or \
			page in [Runtime.Page.TARGET, Runtime.Page.CHALLENGE]):
		result.append(UI._region(TouchCode.Key.OK, geometry().accept))
	if page == Runtime.Page.FRIENDLY:
		result.append(UI._region(Runtime.FRIEND_INPUT_KEY, geometry().friend_add))
	if not editing and _has_extra(paint, page, entries):
		result.append(UI._region(UI.PanelKey.MIDDLE, geometry().extra))
	result.append(UI._region(TouchCode.Key.BACK, geometry().back))
	return result


static func _has_extra(paint: Dictionary, page: int, entries: Array) -> bool:
	return (page in [Runtime.Page.RANKED, Runtime.Page.FRIENDLY, Runtime.Page.RANKING,
		Runtime.Page.LOG] and not entries.is_empty()) or \
		(page == Runtime.Page.TARGET and int(paint.get("network_battle_target_source", -1)) in \
			[Runtime.Page.HOME, Runtime.Page.RANKED, Runtime.Page.CHALLENGE, Runtime.Page.LOG])


func presentation_window() -> Control:
	return $Frame


func present(paint: Dictionary) -> void:
	var page := int(paint.get("network_battle_page", 0))
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_battle_zone", false) and \
		page != Runtime.Page.HOME and not paint.get("network_detail", false) and \
		state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	var showing_target := visible and page == Runtime.Page.TARGET
	if _showing_target and not showing_target:
		own_team.clear()
		opponent_team.clear()
	_showing_target = showing_target
	if not visible:
		return
	var title_ids := {Runtime.Page.RANKED: 227, Runtime.Page.FRIENDLY: 272,
		Runtime.Page.RANKING: 228, Runtime.Page.LOG: 238, Runtime.Page.CHALLENGE: 240}
	var title_id: int = title_ids.get(page, 234)
	if page == Runtime.Page.TARGET:
		var source := int(paint.get("network_battle_target_source", Runtime.Page.HOME))
		title_id = {Runtime.Page.HOME: 234, Runtime.Page.RANKED: 235, Runtime.Page.FRIENDLY: 236,
			Runtime.Page.CHALLENGE: 237, Runtime.Page.LOG: 238}.get(source, 234)
	$Frame.set_title(_catalog.text_message(Msg.SOURCE, title_id))
	modulate.a = $Frame.present_player_phase(state, false, self)
	var content := true
	var list := page in [Runtime.Page.RANKED, Runtime.Page.FRIENDLY, Runtime.Page.RANKING, Runtime.Page.LOG]
	var icon_page := list
	_list_heading.visible = content and page in [Runtime.Page.RANKED, Runtime.Page.LOG]
	if _list_heading.visible:
		_list_heading.texture = ranking_heading if page == Runtime.Page.RANKED else log_heading
		_list_heading.size = _list_heading.texture.get_size()
	ranked_list.visible = content and page == Runtime.Page.RANKED
	ranking_list.visible = content and page == Runtime.Page.RANKING
	ranking_own.visible = ranking_list.visible
	ranking_heading_icon.visible = ranking_list.visible
	friendly_list.visible = content and page == Runtime.Page.FRIENDLY
	log_list.visible = content and page == Runtime.Page.LOG
	own_team.visible = content and page == Runtime.Page.TARGET
	opponent_team.visible = content and page == Runtime.Page.TARGET
	challenge_view.visible = content and page == Runtime.Page.CHALLENGE
	var entries: Array = paint.get("network_battle_entries", [])
	var friendly := page == Runtime.Page.FRIENDLY and content
	var editing := friendly and bool(paint.get("network_battle_friend_input", false)) and \
		int(paint.get("modal_state", 0)) == 0 and int(paint.get("warning_kind", 0)) == 0
	number_pad.visible = editing and state == UI.WINDOW_PHASE.STABLE and \
		not paint.get("network_request_pending", false)
	var cursor := int(paint.get("network_battle_friend_cursor", 0))
	number_pad.set_cursor(9 if cursor == 10 else cursor,
		number_pad.visible and cursor not in [9, 11])
	var focused_key := TouchCode.Key.BACK if cursor == 9 else \
		TouchCode.Key.OK if cursor == 11 else 0
	touch_keys.present(TouchControls.Mask.OK | TouchControls.Mask.BACK \
		if number_pad.visible else TouchControls.Style.NONE, focused_key)
	add_row.visible = friendly
	var friend_name := str(paint.get("network_battle_friend_name", ""))
	add_row.present(friend_name if editing else "", editing, true,
		int(paint.get("modal_state", 0)) == 0 and int(paint.get("warning_kind", 0)) == 0 and \
		not paint.get("network_request_pending", false))
	$Frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, not editing and page != Runtime.Page.RANKING and \
		(not entries.is_empty() or editing or page in [Runtime.Page.TARGET, Runtime.Page.CHALLENGE]))
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, not editing)
	var extra_visible := not editing and _has_extra(paint, page, entries)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.MIDDLE, extra_visible)
	if extra_visible:
		var glyph := Footer.Glyph.DELETE if page == Runtime.Page.FRIENDLY else Footer.Glyph.FRIEND
		if glyph != _extra_glyph:
			if not $Frame.configure_footer(_catalog, WindowTransition.FooterSlot.MIDDLE, glyph):
				push_error("Battle page extra footer sprites are unavailable.")
			_extra_glyph = glyph
	if page == Runtime.Page.TARGET:
		var target: Dictionary = paint.get("network_battle_target", {})
		if content:
			own_team.present(target.get("own", {}))
			opponent_team.present(target.get("opponent", {}))
	if page == Runtime.Page.CHALLENGE:
		challenge_view.present(paint.get("network_battle_challenge_completed"))
	if ranking_own.visible:
		ranking_own.present(score_values(paint.get("network_battle_ranking_own", {})), false)
		ranking_own.set_identity(_catalog.text_message(Msg.SOURCE, 231))
	var selected := int(paint.get("network_battle_list_selected", 0))
	_empty.visible = content and list and entries.is_empty()
	if _empty.visible:
		if icon_page:
			_empty.position.y = 35 if page == Runtime.Page.FRIENDLY else 45
		var empty_id := 243 if page == Runtime.Page.LOG else (273 if page == Runtime.Page.FRIENDLY else 229)
		_empty.text = _catalog.text_message(Msg.SOURCE, empty_id)
	_present_rows(entries, selected, page, content and list, not editing)


func _friend_focus_entered() -> void:
	friend_focus_requested.emit()


func _friend_text_changed(value: String) -> void:
	friend_name_changed.emit(value)


func _friend_text_submitted(value: String) -> void:
	friend_name_changed.emit(value)
	friend_name_submitted.emit()


func _present_rows(entries: Array, selected: int, page: int, content: bool, highlight := true) -> void:
	if not content:
		return
	if page == Runtime.Page.LOG:
		log_list.present(entries, selected)
		return
	var list: Control = {Runtime.Page.RANKED: ranked_list, Runtime.Page.FRIENDLY: friendly_list,
		Runtime.Page.RANKING: ranking_list}[page]
	var values: Array = []
	for entry: Dictionary in entries:
		values.append(score_values(entry))
	list.present(values, selected, highlight)


static func score_values(entry: Dictionary) -> Array[String]:
	var rank: Variant = Runtime._battle_integer(entry.get("rank"))
	var score: Variant = Runtime._battle_integer(entry.get("score", entry.get("rating")))
	var id: Variant = entry.get("id", entry.get("phone", ""))
	return [str(rank) if rank != null and rank > 0 else "XXXX",
		str(score) if score != null and score >= 0 else "--",
		IslandId.masked(id) if id is String and id.is_valid_int() else "XXX-XXXX-XXXX"]
