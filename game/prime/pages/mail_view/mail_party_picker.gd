extends Control
## 邮箱选择窗复用队伍页；显示索引由邮箱候选列表映射到原存档。

const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const PartyPresentation = preload("res://game/menu/party/party_presentation.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")

var last_error := ""
var story_progress: Dictionary = {}
var gameplay_catalog: GameplayData
var _assets: Object
var _item_names: Dictionary = {}
var _indices: Array[int] = []
var selected_party_member_index := 0
var selected_party_detail_skill := 0
var selected_status_skill := 0
var party_navigation_open := true
var party_actions_open := false
var party_equip_open := false
var party_details_open := false
var party_discard_open := false
var party_equipment_display_open := false
var _title_delta_y := 0
var _last_progress: Dictionary = {}
var _last_indices: Array[int] = []
var _last_selected := -1
var _last_equipment := false
@onready var party_page: Control = $Party


func configure(catalog: Object) -> bool:
	_assets = catalog
	gameplay_catalog = catalog.load_gameplay_catalog()
	if gameplay_catalog == null or not $Bounds/Accept.configure_option(catalog, 0) \
			or not $Bounds/Back.configure_option(catalog, 1):
		last_error = "Mail monster picker resources are unavailable."
		push_error(last_error)
		return false
	for source in ["common/item_basic.dat", "common/item_skill.dat"]:
		_item_names.merge(catalog.text_messages(source))
	return true


func layout_geometry() -> Dictionary:
	var result: Dictionary = $Party.selection_geometry()
	var bounds := UI.control_rect($Bounds)
	result["footers"] = [UI.control_rect($Bounds/Accept, bounds), UI.control_rect($Bounds/Back, bounds)]
	return result


func present(paint: Dictionary, opened: bool, title: String) -> void:
	visible = opened
	if not visible:
		return
	var state := int(paint.get("window_state", 0))
	$Frame.phase = state
	modulate.a = UI.phase_alpha(state)
	var bounds: Control = $Bounds
	var normal := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
	var delta := UI.box4_window_rect(normal, state).position - normal.position
	$Bounds/Title.text = title
	_title_delta_y = UI.follow_window_title($Bounds/Title, delta.y, _title_delta_y)
	$Party.visible = state in UI.BODY_PHASES
	$Bounds/Accept.visible = state == 4
	$Bounds/Back.visible = state == 4
	if not $Party.visible:
		return
	var progress: Dictionary = paint.get("mail_progress", {})
	var indices: Array[int] = []
	for slot: Dictionary in paint.get("mail_ball_slots", []):
		indices.append(int(slot.index))
	var selected := int(paint.get("mail_selected", 0))
	var equipment := bool(paint.get("mail_equipment_open", false))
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


func _party_species_record(species_id: int) -> MonsterDefinition:
	return PartyPresentation.species(gameplay_catalog, species_id)


func _member_attribute_group(member: Variant) -> int:
	return PartyPresentation.attribute(gameplay_catalog, member)


func _party_icon(member: Variant) -> Texture2D:
	return PartyPresentation.icon(gameplay_catalog, _assets, member)


func _party_grade_color(member: Variant) -> Variant:
	return PartyPresentation.grade(gameplay_catalog, member)


func _native_grade_color(grade_index: int, party_member: bool) -> Variant:
	return SlotGrade.of(grade_index, party_member)


func _item_icon_id(item_id: int) -> int:
	return PartyPresentation.item_icon(gameplay_catalog, item_id)


func _native_item_name(item: Dictionary) -> String:
	return PartyPresentation.item_name(item, _item_names)


func _menu_text(message_id: int) -> String:
	return _assets.text_message(Msg.SOURCE, message_id)


func portrait_offset(species_id: int, variant: int) -> Vector2:
	return PartyPresentation.portrait_offset(gameplay_catalog, species_id, variant)
