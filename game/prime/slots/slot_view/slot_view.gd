extends Node2D
## 存档槽选择展示层。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const WindowPhase = preload("res://engine/ui/window_transition/window_transition.gd").BoxPhase
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")

var _npc_records: Array = []
var slot_progress: Array[Dictionary] = []
var _portraits_released := true
## 上一次画的选中栏位：换栏位时给新选中的卡片播一次弹跳（时间轴在卡片 tscn 里）。
var _last_selected := -1
var _catalog: Object
var last_error := ""
@onready var _frame_rect := UI.box4_window_frame($Window.window_size)
@onready var _content: Control = $Content
@onready var _title: Control = $Content/Title
@onready var _names: Node2D = $Content/Names
@onready var _accept: Control = $Content/Accept
@onready var _back: Control = $Content/Back
@onready var _extra: Control = $Content/Extra
@onready var _slot_details: Array[Node2D] = [$Content/Card0, $Content/Card1]
@onready var _title_origin: Vector2 = _title.position
@onready var _extra_origin: Vector2 = _extra.position
static var _scene_geometry: Dictionary = {}


func _ready() -> void:
	$Window.set_content(_content)
	$Window.set_body_content(_names)
	for card: Node2D in _slot_details:
		$Window.set_body_content(card)


static func geometry() -> Dictionary:
	if _scene_geometry.is_empty():
		var scene = load("res://game/prime/slots/slot_view/slot_view.tscn").instantiate()
		var cards: Array[Rect2i] = []
		for card: Node2D in [scene.get_node("Content/Card0"), scene.get_node("Content/Card1")]:
			cards.append(UI.control_rect(card.get_node("Hit"), Rect2i(Vector2i(card.position), Vector2i.ZERO)))
		_scene_geometry = {"window": UI.box4_window_frame(scene.get_node("Window").window_size),
		"cards": cards,
			"footers": [UI.control_rect(scene.get_node("Content/Accept")), UI.control_rect(scene.get_node("Content/Back"))],
			"extra": UI.control_rect(scene.get_node("Content/Extra"))}
		scene.free()
	return _scene_geometry


func live_regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if paint.get("slot_substate", 0) != 0 or paint.window_state != WindowPhase.STABLE:
		return result
	for index in range(2):
		var card := _slot_details[index].get_node("Hit") as Control
		result.append(UI._region(TouchCode.Key.OK if index == paint.save_slot_selected else (TouchCode.Pad.UP if index == 0 else TouchCode.Pad.DOWN),
			Rect2i(card.get_global_rect())))
	if paint.window_state == WindowPhase.STABLE:
		result.append(UI._region(TouchCode.Key.OK, footer_rect(TouchCode.Key.OK)))
		result.append(UI._region(TouchCode.Key.BACK, footer_rect(TouchCode.Key.BACK)))
		if paint.save_slots[paint.save_slot_selected]:
			result.append(UI._region(UI.PanelKey.MIDDLE, Rect2i(_extra.get_global_rect())))
	return result


## 存档槽页自己的命中区（两张卡、OK／BACK、删除）。网络页的存档槽子页由网络页汇总。
func regions(paint: Dictionary) -> Array[Dictionary]:
	if int(paint.get("scene", -1)) != C.SAVE_SELECT:
		return []
	return live_regions(paint)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not _names.configure(catalog) or \
			not _slot_details[0].configure(catalog) or not _slot_details[1].configure(catalog) or \
			not _accept.configure_option(catalog, 0) or \
			not _back.configure_option(catalog, 1) or \
			not _extra.configure_option(catalog, 2):
		last_error = "Prime slot sprites are unavailable."
		push_error(last_error)
		return false
	var world := WorldResources.new()
	if not world.initialize(catalog):
		last_error = world.last_error
		return false
	var bindings: Variant = world.npc_bindings()
	if bindings == null:
		last_error = world.last_error
		return false
	_npc_records = bindings
	return true


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func footer_rect(key: int) -> Rect2i:
	return Rect2i((_accept if key == TouchCode.Key.OK else _back).get_global_rect())


func slot_card_data(progress: Dictionary) -> Dictionary:
	var parameter: Dictionary = progress.parameter
	var identity := int(parameter.identity)
	if identity >= _npc_records.size() or not _npc_records[identity].name_text is String:
		push_error("Prime slot identity has no exported NPC name: %d" % identity)
		return {}
	# 流派图标走存档层的唯一读点（原生 `Prime_Game_DrawData` 传 `preferred_mastery_index`）：
	# 新存档读 `preferredMastery`，旧存档回落 `parameter.trait`，与状态页／战斗读的是同一个值。
	var title_id := MenuModel.guild_title_record(progress)
	return {"heading": "%s %s" % [_text(title_id), _npc_records[identity].name_text],
		"level": int(parameter.level), "mastery": Story.preferred_mastery(progress)}


func presentation_window() -> Control:
	return $Window


func present(paint: Dictionary) -> void:
	var network: bool = paint.scene == C.NETWORK and paint.get("network_slot_page", false) and \
		not paint.get("network_menu_open", false) and not paint.get("network_detail", false)
	var saving: bool = paint.scene == C.SAVE_SELECT
	visible = saving or network
	if not visible:
		_release_portraits()
		_last_selected = -1
		return
	_portraits_released = false
	var state: int = paint.get("window_state", WindowPhase.STABLE)
	$Window.visible = state not in [WindowPhase.HIDDEN, WindowPhase.CLOSED]
	$Window.present_player_phase(state)
	var rect: Rect2 = $Window.window_rect()
	var discrete_rect := UI.box4_window_rect(_frame_rect, state)
	var positions: Array = paint.slot_positions.duplicate()
	for index in range(positions.size()):
		positions[index] = Vector2(positions[index]) - Vector2(discrete_rect.position - _frame_rect.position)
	var adjusted_paint := paint.duplicate()
	adjusted_paint.slot_positions = positions
	_title.visible = state not in [WindowPhase.HIDDEN, WindowPhase.CLOSED]
	_title.text = _text(Msg.Id.TITLE_MENU_NETWORK if network else Msg.Id.TITLE_MENU_START)
	_title.position = _title_origin
	var details_visible := state not in [WindowPhase.HIDDEN, WindowPhase.CLOSED]
	_names.visible = details_visible
	if details_visible:
		_names.present(adjusted_paint)
	for index in range(2):
		var details = _slot_details[index]
		details.visible = details_visible
		if details_visible:
			details.position = positions[index] - Vector2(_frame_rect.position)
			var progress: Dictionary = slot_progress[index] if index < slot_progress.size() else {}
			var card := slot_card_data(progress) if not progress.is_empty() else {}
			details.present(bool(paint.save_slots[index]), index == paint.save_slot_selected, card, progress)
	if details_visible:
		var selected: int = int(paint.save_slot_selected)
		if selected != _last_selected:
			_last_selected = selected
			_slot_details[selected].play_bounce()
	_accept.visible = state not in [WindowPhase.HIDDEN, WindowPhase.CLOSED]
	_back.visible = state not in [WindowPhase.HIDDEN, WindowPhase.CLOSED]
	_extra.visible = saving and state not in [WindowPhase.HIDDEN, WindowPhase.CLOSED] and paint.save_slots[paint.save_slot_selected]
	_extra.position.y = _extra_origin.y + rect.size.y - _frame_rect.size.y


func _release_portraits() -> void:
	if _portraits_released:
		return
	for card: Node2D in _slot_details:
		card.release_portraits()
	_portraits_released = true
