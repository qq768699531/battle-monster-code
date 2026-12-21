extends Node2D
## 存档槽选择展示层。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const WindowPhase = preload("res://engine/ui/window_transition/window_transition.gd").BoxPhase
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const WindowFooter = preload("res://engine/ui/window_footer/window_footer.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")

signal region_pressed(key: int, repeats: int)
signal region_released

var slot_progress: Array[Dictionary] = []
var _portraits_released := true
## 上一次画的选中栏位：换栏位时由卡片播放编号共用的弹跳。
var _last_selected := -1
## 其它页面复用选槽时只需提供标题，删除按钮仅属于本地存档页。
var selection_title := ""
var _catalog: Object
var _selected := 0
var last_error := ""
@onready var _frame_rect := UI.box4_window_frame($Window.window_size)
@onready var _content: Control = $Content
@onready var _slot_frames: Array[Node2D] = [$Content/Slot0, $Content/Slot1]
@onready var _slot_details: Array[Node2D] = [$Content/Slot0/Card, $Content/Slot1/Card]
@onready var _slot_names: Array[Node2D] = [$Content/Slot0/Names, $Content/Slot1/Names]
static var _scene_geometry: Dictionary = {}


func _ready() -> void:
	$Window.set_content(_content)
	for index in _slot_frames.size():
		_slot_details[index].set_label(_slot_names[index])
		$Window.set_body_content(_slot_frames[index])


static func geometry() -> Dictionary:
	if _scene_geometry.is_empty():
		var scene = load("res://game/prime/slots/slot_view/slot_view.tscn").instantiate()
		var cards: Array[Rect2i] = []
		for slot: Node2D in [scene.get_node("Content/Slot0"), scene.get_node("Content/Slot1")]:
			cards.append(UI.control_rect(slot.get_node("Card/Hit"), Rect2i(Vector2i(slot.position), Vector2i.ZERO)))
		var window: Control = scene.get_node("Window")
		_scene_geometry = {"window": UI.box4_window_frame(window.window_size),
		"cards": cards,
			"footers": [window.footer_rect(WindowTransition.FooterSlot.LEFT), window.footer_rect(WindowTransition.FooterSlot.RIGHT)],
			"extra": window.footer_rect(WindowTransition.FooterSlot.MIDDLE)}
		scene.free()
	return _scene_geometry


func regions(_paint: Dictionary) -> Array[Dictionary]:
	return []


func _on_card_activated(index: int) -> void:
	var key: int = TouchCode.Pad.DOWN
	if index == _selected:
		key = TouchCode.Key.OK
	elif index == 0:
		key = TouchCode.Pad.UP
	region_pressed.emit(key, 1)


func _on_card_released() -> void:
	region_released.emit()


func _on_footer_pressed(slot: int) -> void:
	var key: int = TouchCode.Key.BACK
	if slot == WindowTransition.FooterSlot.LEFT:
		key = TouchCode.Key.OK
	elif slot == WindowTransition.FooterSlot.MIDDLE:
		key = UI.PanelKey.MIDDLE
	region_pressed.emit(key, 1)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	var world := WorldResources.new()
	if not world.initialize(catalog):
		return false
	var bindings: Variant = world.npc_bindings()
	if bindings == null:
		return false
	for index in _slot_details.size():
		if not _slot_details[index].configure(catalog, bindings) or \
				not _slot_names[index].configure(catalog, index):
			last_error = "Prime slot sprites are unavailable."
			push_error(last_error)
			return false
	if not $Window.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, WindowFooter.Glyph.OK) or \
			not $Window.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, WindowFooter.Glyph.BACK) or \
			not $Window.configure_footer(catalog, WindowTransition.FooterSlot.MIDDLE, WindowFooter.Glyph.DELETE):
		last_error = "Prime slot sprites are unavailable."
		push_error(last_error)
		return false
	return true


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func footer_rect(key: int) -> Rect2i:
	var slot := WindowTransition.FooterSlot.RIGHT
	if key == TouchCode.Key.OK:
		slot = WindowTransition.FooterSlot.LEFT
	return $Window.footer_rect(slot)


func presentation_window() -> Control:
	return $Window


func present(paint: Dictionary) -> void:
	var network: bool = paint.scene == C.NETWORK and paint.get("network_slot_page", false) and \
		not paint.get("network_menu_open", false) and not paint.get("network_detail", false)
	var saving: bool = paint.scene == C.SAVE_SELECT
	visible = saving or network or not selection_title.is_empty()
	if not visible:
		_release_portraits()
		_last_selected = -1
		return
	_portraits_released = false
	var state: int = paint.get("window_state", WindowPhase.STABLE)
	_selected = int(paint.save_slot_selected)
	var interactive: bool = state == WindowPhase.STABLE and \
		int(paint.get("slot_substate", 0)) == 0 and int(paint.get("modal_state", 0)) == 0
	$Window.visible = state not in [WindowPhase.HIDDEN, WindowPhase.CLOSED]
	$Window.present_player_phase(state)
	var title: int = Msg.Id.TITLE_MENU_START
	if network:
		title = Msg.Id.TITLE_MENU_NETWORK
	$Window.set_title(selection_title if not selection_title.is_empty() else _text(title))
	var details_visible := state not in [WindowPhase.HIDDEN, WindowPhase.CLOSED]
	for index in _slot_details.size():
		var details = _slot_details[index]
		details.set_interactive(interactive)
		_slot_frames[index].visible = details_visible
		if details_visible:
			_slot_frames[index].position = Vector2(paint.slot_positions[index]) - Vector2(_frame_rect.position)
			var progress: Dictionary = {}
			if index < slot_progress.size():
				progress = slot_progress[index]
			if not paint.save_slots[index]:
				progress = {}
			elif progress.is_empty():
				push_error("Prime slot %d is occupied but has no save record." % index)
			details.set_appearance(index == _selected)
			details.present(progress)
			_slot_names[index].present(index == _selected)
	if details_visible:
		var selected: int = int(paint.save_slot_selected)
		if selected != _last_selected:
			_last_selected = selected
			_slot_details[selected].play_bounce()
	$Window.set_footer_visible(WindowTransition.FooterSlot.LEFT, details_visible)
	$Window.set_footer_visible(WindowTransition.FooterSlot.RIGHT, details_visible)
	$Window.set_footer_visible(WindowTransition.FooterSlot.MIDDLE, saving and details_visible and paint.save_slots[paint.save_slot_selected])
	for slot: WindowTransition.FooterSlot in [WindowTransition.FooterSlot.LEFT,
			WindowTransition.FooterSlot.RIGHT, WindowTransition.FooterSlot.MIDDLE]:
		$Window.set_footer_interactive(slot, interactive)


func _release_portraits() -> void:
	if _portraits_released:
		return
	for card: Node2D in _slot_details:
		card.release_portraits()
	_portraits_released = true
