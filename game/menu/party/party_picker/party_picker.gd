extends "res://game/menu/party/party_presentation_host.gd"
## 精灵选择窗共用队伍页的完整资料、技能与装备显示；候选槽位映射到原存档下标。
## 宿主负责输入与候选规则，本组件只接收只读投影，不打开队伍动作菜单。

const WindowPhase = preload("res://engine/ui/window_transition/window_transition.gd").BoxPhase
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")

signal focused(index: int)
signal selected(index: int)

var last_error := ""
@export var show_accept := true
@export var show_back := true
var _indices: Array[int] = []
var _last_progress: Dictionary = {}
var _last_indices: Array[int] = []
var _last_selected := -1
var _last_equipment := false
@onready var party_page: Control = $Party


func _ready() -> void:
	$Frame.set_content(party_page)
	$Frame.set_body_content(party_page)
	party_page.mount_footer($Frame)
	party_page.selected.connect(selected.emit)


func configure(catalog: Object) -> bool:
	if not configure_presentation(catalog) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Monster picker resources are unavailable."
		push_error(last_error)
		return false
	return true


func layout_geometry() -> Dictionary:
	var party: Control
	if is_node_ready():
		party = party_page
	else:
		party = $Party
	var result: Dictionary = party.selection_geometry()
	if is_node_ready():
		var offset := Vector2i($Frame.window_rect().position)
		var slots: Array[Rect2i] = []
		for slot: Rect2i in result.slots:
			slot.position += offset
			slots.append(slot)
		result["slots"] = slots
		var toggle: Rect2i = result.toggle
		toggle.position += offset
		result["toggle"] = toggle
	var bounds: Rect2i
	if is_node_ready():
		bounds = Rect2i($Frame.window_rect())
	else:
		bounds = WindowGeometry.box4_window_frame($Frame.window_size)
	result["panel"] = bounds
	result["footers"] = [$Frame.footer_rect(WindowTransition.FooterSlot.LEFT),
		$Frame.footer_rect(WindowTransition.FooterSlot.RIGHT)]
	return result


func presentation_window() -> Control:
	return $Frame


func present_player(progress: Dictionary, slots: Array, selected: int, equipment: bool,
		state: int, title: String) -> void:
	modulate.a = $Frame.present_player_phase(state, false, self)
	_present_content(progress, slots, selected, equipment, state, title)


func _present_content(progress: Dictionary, slots: Array, selected: int, equipment: bool,
		state: int, title: String) -> void:
	$Frame.set_title(title)
	party_page.visible = state not in [WindowPhase.HIDDEN, WindowPhase.CLOSED]
	$Frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, show_accept)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, show_back)
	if not party_page.visible:
		return
	var indices: Array[int] = []
	for slot: Dictionary in slots:
		indices.append(int(slot.index))
	if progress == _last_progress and indices == _last_indices and selected == _last_selected \
			and equipment == _last_equipment:
		return
	story_progress = progress
	_indices = indices
	selected_party_member_index = selected
	party_equipment_display_open = equipment
	_last_progress = progress.duplicate(true)
	_last_indices = indices.duplicate()
	_last_selected = selected
	_last_equipment = equipment
	_render_content()


func _render_content() -> void:
	party_page._render_party()


func _select_party_slot(index: int) -> void:
	focused.emit(index)


func _party_display_members() -> Array[int]:
	return _indices
