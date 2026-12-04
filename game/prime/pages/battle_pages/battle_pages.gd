extends Node2D
## 战斗区域子页：排行、好友、日志、挑战说明及双方阵容。

signal friend_focus_requested
signal friend_name_changed(value: String)
signal friend_name_submitted

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Runtime = preload("res://game/prime/title/battle_zone_runtime/battle_zone_runtime.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const RowScene = preload("res://game/prime/pages/battle_pages/battle_row.tscn")
const ROW_ORIGIN := Vector2i(99, 49)
const ROW_STEP := 26
const ROW_SIZE := Vector2i(189, 24)
const PANEL_ORIGIN := Vector2i(86, 14)
const FRIEND_ADD := Rect2i(96, 182, 42, 24)

var last_error := ""
var _catalog: Object
var _names := {}
var _rows: Array[Control] = []
var _title_delta_y := 0
var _extra_glyph := Footer.Glyph.FAVOURITE
static var _geometry: Dictionary = {}


func configure(catalog: Object) -> bool:
	_catalog = catalog
	_names = catalog.text_messages("common/item_mon.dat")
	if not $Bounds/Accept.configure_option(catalog, Footer.Glyph.OK) or \
			not $Bounds/Back.configure_option(catalog, Footer.Glyph.BACK) or \
			not $Bounds/Extra.configure_option(catalog, _extra_glyph):
		last_error = "Battle page footer sprites are unavailable."
		return false
	return true


static func _visible_rows(page: int) -> int:
	return 5 if page == Runtime.Page.FRIENDLY else 6


static func _first(count: int, selected: int, limit: int) -> int:
	return clampi(selected - limit + 1, 0, maxi(0, count - limit))


func layout_geometry() -> Dictionary:
	var panel := Rect2i(Vector2i($Bounds.position), Vector2i($Bounds.size))
	return {"panel": panel, "accept": UI.control_rect($Bounds/Accept, panel),
		"back": UI.control_rect($Bounds/Back, panel), "extra": UI.control_rect($Bounds/Extra, panel)}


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
		for index in mini(entries.size(), limit):
			var row := first + index
			var region := UI._region(TouchCode.Key.OK if row == selected else \
				(TouchCode.Pad.UP if row < selected else TouchCode.Pad.DOWN),
				Rect2i(ROW_ORIGIN + Vector2i(0, ROW_STEP * index), ROW_SIZE))
			region.repeats = maxi(1, absi(row - selected))
			result.append(region)
	if page != Runtime.Page.RANKING and (not entries.is_empty() or editing or \
			page in [Runtime.Page.TARGET, Runtime.Page.CHALLENGE]):
		result.append(UI._region(TouchCode.Key.OK, geometry().accept))
	if page == Runtime.Page.FRIENDLY:
		result.append(UI._region(Runtime.FRIEND_INPUT_KEY, FRIEND_ADD))
	if not editing and _has_extra(paint, page, entries):
		result.append(UI._region(UI.PanelKey.MIDDLE, geometry().extra))
	result.append(UI._region(TouchCode.Key.BACK, geometry().back))
	return result


static func _has_extra(paint: Dictionary, page: int, entries: Array) -> bool:
	return (page in [Runtime.Page.FRIENDLY, Runtime.Page.RANKING] and not entries.is_empty()) or \
		(page == Runtime.Page.TARGET and int(paint.get("network_battle_target_source", -1)) in \
			[Runtime.Page.HOME, Runtime.Page.RANKED, Runtime.Page.CHALLENGE, Runtime.Page.LOG])


func present(paint: Dictionary) -> void:
	var page := int(paint.get("network_battle_page", 0))
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_battle_zone", false) and \
		page != Runtime.Page.HOME and not paint.get("network_detail", false) and state != -4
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
	$Bounds/ListFrame.visible = content and list
	$Bounds/TargetOwn.visible = content and page == Runtime.Page.TARGET
	$Bounds/TargetOpponent.visible = content and page == Runtime.Page.TARGET
	$Bounds/Challenge.visible = content and page == Runtime.Page.CHALLENGE
	var entries: Array = paint.get("network_battle_entries", [])
	var friendly := page == Runtime.Page.FRIENDLY and content
	var editing := friendly and bool(paint.get("network_battle_friend_input", false)) and \
		int(paint.get("modal_state", 0)) == 0 and int(paint.get("warning_kind", 0)) == 0
	$Bounds/FriendInputFrame.visible = friendly
	$Bounds/FriendAdd.visible = friendly
	$Bounds/FriendInput.visible = friendly
	$Bounds/FriendInput.mouse_filter = Control.MOUSE_FILTER_STOP if \
		int(paint.get("modal_state", 0)) == 0 and int(paint.get("warning_kind", 0)) == 0 and \
		not paint.get("network_request_pending", false) else Control.MOUSE_FILTER_IGNORE
	$Bounds/FriendAdd.text = _catalog.text_message(Msg.SOURCE, 274)
	var friend_name := str(paint.get("network_battle_friend_name", ""))
	if not editing and $Bounds/FriendInput.text != friend_name:
		$Bounds/FriendInput.text = friend_name
	if editing and not $Bounds/FriendInput.has_focus():
		$Bounds/FriendInput.grab_focus()
	elif not editing and $Bounds/FriendInput.has_focus():
		$Bounds/FriendInput.release_focus()
	$Bounds/Accept.visible = state == 4 and page != Runtime.Page.RANKING and \
		(not entries.is_empty() or editing or page in [Runtime.Page.TARGET, Runtime.Page.CHALLENGE])
	$Bounds/Back.visible = state == 4
	$Bounds/Extra.visible = state == 4 and not editing and _has_extra(paint, page, entries)
	if $Bounds/Extra.visible:
		var glyph := Footer.Glyph.DELETE if page == Runtime.Page.FRIENDLY else Footer.Glyph.FAVOURITE
		if glyph != _extra_glyph:
			if not $Bounds/Extra.configure_option(_catalog, glyph):
				push_error("Battle page extra footer sprites are unavailable.")
			_extra_glyph = glyph
	if page == Runtime.Page.TARGET:
		var target: Dictionary = paint.get("network_battle_target", {})
		$Bounds/TargetOwn.present(target.get("own", {}), _names)
		$Bounds/TargetOpponent.present(target.get("opponent", {}), _names)
	if page == Runtime.Page.CHALLENGE:
		var lines := UI.wrap_text(_catalog.text_message(Msg.SOURCE, 241), 185, UI.UI_FONT)
		$Bounds/Challenge.present(lines)
	var selected := int(paint.get("network_battle_list_selected", 0))
	$Bounds/Empty.visible = content and list and entries.is_empty()
	$Bounds/Scrollbar.visible = content and list and entries.size() > 1
	if $Bounds/Scrollbar.visible:
		$Bounds/Scrollbar.set_page(selected, entries.size())
	if $Bounds/Empty.visible:
		var empty_id := 243 if page == Runtime.Page.LOG else (273 if page == Runtime.Page.FRIENDLY else 229)
		$Bounds/Empty.text = _catalog.text_message(Msg.SOURCE, empty_id)
	_present_rows(entries, selected, page, content and list)


func _friend_focus_entered() -> void:
	friend_focus_requested.emit()


func _friend_text_changed(value: String) -> void:
	friend_name_changed.emit(value)


func _friend_text_submitted(value: String) -> void:
	friend_name_changed.emit(value)
	friend_name_submitted.emit()


func _present_rows(entries: Array, selected: int, page: int, content: bool) -> void:
	var limit := _visible_rows(page)
	while _rows.size() < limit:
		var row: Control = RowScene.instantiate()
		$Bounds.add_child(row)
		_rows.append(row)
	var first := _first(entries.size(), selected, limit)
	for index in _rows.size():
		var row := _rows[index]
		row.visible = content and index < mini(entries.size(), limit)
		if row.visible:
			row.position = Vector2(ROW_ORIGIN - PANEL_ORIGIN + Vector2i(0, ROW_STEP * index))
			row.present(entries[first + index], first + index == selected, page == Runtime.Page.LOG)
