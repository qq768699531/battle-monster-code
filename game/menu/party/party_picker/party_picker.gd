extends "res://game/menu/party/party_presentation_host.gd"
## 精灵选择窗共用队伍页的完整资料、技能与装备显示；候选槽位映射到原存档下标。
## 宿主负责输入与候选规则，本组件只接收只读投影，不打开队伍动作菜单。

const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")

var last_error := ""
@export var show_accept := true
@export var show_back := true
var _indices: Array[int] = []
var _title_delta_y := 0
var _last_progress: Dictionary = {}
var _last_indices: Array[int] = []
var _last_selected := -1
var _last_equipment := false
@onready var party_page: Control = $Party


func configure(catalog: Object) -> bool:
	if not configure_presentation(catalog) or not $Bounds/Accept.configure_option(catalog, 0) \
			or not $Bounds/Back.configure_option(catalog, 1):
		last_error = "Monster picker resources are unavailable."
		push_error(last_error)
		return false
	return true


func layout_geometry() -> Dictionary:
	var result: Dictionary = $Party.selection_geometry()
	var bounds := Rect2i($Bounds.get_rect())
	result["panel"] = bounds
	result["footers"] = [Rect2i(bounds.position + Vector2i($Bounds/Accept.position),
		Vector2i($Bounds/Accept.size)), Rect2i(bounds.position + Vector2i($Bounds/Back.position),
		Vector2i($Bounds/Back.size))]
	return result


func present(progress: Dictionary, slots: Array, selected: int, equipment: bool,
		state: int, title: String) -> void:
	$Frame.phase = state
	modulate.a = WindowGeometry.phase_alpha(state)
	var bounds: Control = $Bounds
	var normal := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
	var delta := WindowGeometry.box4_window_rect(normal, state).position - normal.position
	$Bounds/Title.text = title
	_title_delta_y = WindowGeometry.follow_window_title($Bounds/Title, delta.y, _title_delta_y)
	$Party.visible = state in WindowGeometry.BODY_PHASES
	$Bounds/Accept.visible = state == 4 and show_accept
	$Bounds/Back.visible = state == 4 and show_back
	if not $Party.visible:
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
	$Party._render_party()


func _select_party_slot(_index: int) -> void:
	# Prime 的 RegionButtons 负责输入，避免同一次触摸派发两次。
	pass


func _party_display_members() -> Array[int]:
	return _indices
