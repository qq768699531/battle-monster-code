extends Node2D
## 战斗区域子页：排行、好友、日志、挑战说明及双方阵容。
## 排名战／排行／友谊战／战斗记录复用 engine 的 icon_scroll_list；行几何分别对照
## Online_Basic_DrawRankingData、Online_Friendly_List_DrawItem、Online_Basic_DrawLogData。
## SCORE 使用本地服务 rating，不拿 wins 代替积分；PHONE 使用真实编号，缺字段不造数。

signal friend_focus_requested
signal friend_name_changed(value: String)
signal friend_name_submitted

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Runtime = preload("res://game/prime/title/battle_zone_runtime/battle_zone_runtime.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const IconList = preload("res://engine/ui/icon_scroll_list/icon_scroll_list.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const PANEL_ORIGIN := Vector2i(86, 14)

@export var ranking_heading: Texture2D
@export var log_heading: Texture2D

var last_error := ""
var _catalog: Object
var _title_delta_y := 0
var _extra_glyph := Footer.Glyph.FRIEND
var _showing_target := false
static var _geometry: Dictionary = {}
@onready var ranked_list: Control = $Bounds/RankedList
@onready var friendly_list: Control = $Bounds/FriendlyList
@onready var log_list: Control = $Bounds/LogList
@onready var add_row: Control = $Bounds/AddEntry
@onready var own_team: Control = $Bounds/TargetOwn
@onready var opponent_team: Control = $Bounds/TargetOpponent
@onready var challenge_view: Control = $Bounds/Challenge
@onready var ranking_list: Control = $Bounds/RankingList
@onready var ranking_own: Control = $Bounds/RankingOwn
@onready var ranking_heading_icon: TextureRect = $Bounds/RankingHeading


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
	if not $Bounds/Accept.configure_option(catalog, Footer.Glyph.OK) or \
			not $Bounds/Back.configure_option(catalog, Footer.Glyph.BACK) or \
			not $Bounds/Extra.configure_option(catalog, _extra_glyph):
		last_error = "Battle page footer sprites are unavailable."
		return false
	return true


static func _visible_rows(page: int) -> int:
	return 5 if page in [Runtime.Page.FRIENDLY, Runtime.Page.RANKING] else 6


static func _first(count: int, selected: int, limit: int) -> int:
	return clampi(selected - limit + 1, 0, maxi(0, count - limit))


func layout_geometry() -> Dictionary:
	var panel := Rect2i(Vector2i($Bounds.position), Vector2i($Bounds.size))
	return {"panel": panel, "accept": UI.control_rect($Bounds/Accept, panel),
		"back": UI.control_rect($Bounds/Back, panel), "extra": UI.control_rect($Bounds/Extra, panel),
		"friend_add": UI.control_rect($Bounds/AddEntry, panel),
		"icon_lists": {
			Runtime.Page.RANKED: $Bounds/RankedList.hit_regions(6, 0),
			Runtime.Page.RANKING: $Bounds/RankingList.hit_regions(5, 0),
			Runtime.Page.FRIENDLY: $Bounds/FriendlyList.hit_regions(5, 0),
			Runtime.Page.LOG: $Bounds/LogList.hit_regions(6, 0)}}


static func geometry() -> Dictionary:
	if _geometry.is_empty():
		var scene: Node = load("res://game/prime/pages/battle_pages/battle_pages.tscn").instantiate()
		_geometry = scene.layout_geometry()
		scene.free()
	return _geometry


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if int(paint.get("window_state", 0)) != 4 or paint.get("network_request_pending", false):
		return result
	var page := int(paint.get("network_battle_page", 0))
	if page == Runtime.Page.HOME:
		return result
	var entries: Array = paint.get("network_battle_entries", [])
	var selected := int(paint.get("network_battle_list_selected", 0))
	var editing: bool = paint.get("network_battle_friend_input", false)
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


func present(paint: Dictionary) -> void:
	var page := int(paint.get("network_battle_page", 0))
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_battle_zone", false) and \
		page != Runtime.Page.HOME and not paint.get("network_detail", false) and state != -4
	var showing_target := visible and page == Runtime.Page.TARGET and state in UI.BODY_PHASES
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
	$Bounds/Title.text = _catalog.text_message(Msg.SOURCE, title_id)
	$Frame.phase = state
	modulate.a = UI.phase_alpha(state)
	var normal := Rect2i(PANEL_ORIGIN, Vector2i(228, 212))
	var delta := UI.box4_window_rect(normal, state).position - normal.position
	_title_delta_y = UI.follow_window_title($Bounds/Title, delta.y, _title_delta_y)
	var content := state in UI.BODY_PHASES
	var list := page in [Runtime.Page.RANKED, Runtime.Page.FRIENDLY, Runtime.Page.RANKING, Runtime.Page.LOG]
	var icon_page := list
	$Bounds/ListHeading.visible = content and page in [Runtime.Page.RANKED, Runtime.Page.LOG]
	if $Bounds/ListHeading.visible:
		$Bounds/ListHeading.texture = ranking_heading if page == Runtime.Page.RANKED else log_heading
		$Bounds/ListHeading.size = $Bounds/ListHeading.texture.get_size()
	ranked_list.visible = content and page == Runtime.Page.RANKED
	ranking_list.visible = content and page == Runtime.Page.RANKING
	ranking_own.visible = ranking_list.visible
	ranking_heading_icon.visible = ranking_list.visible
	friendly_list.visible = content and page == Runtime.Page.FRIENDLY
	log_list.visible = content and page == Runtime.Page.LOG
	$Bounds/TargetOwn.visible = content and page == Runtime.Page.TARGET
	$Bounds/TargetOpponent.visible = content and page == Runtime.Page.TARGET
	$Bounds/Challenge.visible = content and page == Runtime.Page.CHALLENGE
	var entries: Array = paint.get("network_battle_entries", [])
	var friendly := page == Runtime.Page.FRIENDLY and content
	var editing := friendly and bool(paint.get("network_battle_friend_input", false)) and \
		int(paint.get("modal_state", 0)) == 0 and int(paint.get("warning_kind", 0)) == 0
	add_row.visible = friendly
	var friend_name := str(paint.get("network_battle_friend_name", ""))
	add_row.present(friend_name if editing else "", editing, true,
		int(paint.get("modal_state", 0)) == 0 and int(paint.get("warning_kind", 0)) == 0 and \
		not paint.get("network_request_pending", false))
	$Bounds/Accept.visible = state == 4 and page != Runtime.Page.RANKING and \
		(not entries.is_empty() or editing or page in [Runtime.Page.TARGET, Runtime.Page.CHALLENGE])
	$Bounds/Back.visible = state == 4
	$Bounds/Extra.visible = state == 4 and not editing and _has_extra(paint, page, entries)
	if $Bounds/Extra.visible:
		var glyph := Footer.Glyph.DELETE if page == Runtime.Page.FRIENDLY else Footer.Glyph.FRIEND
		if glyph != _extra_glyph:
			if not $Bounds/Extra.configure_option(_catalog, glyph):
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
	$Bounds/Empty.visible = content and list and entries.is_empty()
	if $Bounds/Empty.visible:
		if icon_page:
			$Bounds/Empty.position.y = 35 if page == Runtime.Page.FRIENDLY else 45
		var empty_id := 243 if page == Runtime.Page.LOG else (273 if page == Runtime.Page.FRIENDLY else 229)
		$Bounds/Empty.text = _catalog.text_message(Msg.SOURCE, empty_id)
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
