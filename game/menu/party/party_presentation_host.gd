extends Control
## 精灵选择窗与只读详情窗共用的数据绑定；只持有展示副本，不提供修改存档的操作。

const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const PartyPresentation = preload("res://game/menu/party/party_presentation.gd")

var story_progress: Dictionary = {}
var gameplay_catalog: GameplayData
var _assets: Object
var _item_names: Dictionary = {}
var selected_party_member_index := 0
var selected_party_detail_skill := 0
var selected_status_skill := 0
var party_navigation_open := true
var party_actions_open := false
var party_equip_open := false
var party_details_open := false
var party_discard_open := false
var party_equipment_display_open := false


func _presentation_progress() -> Dictionary:
	return story_progress


func configure_presentation(catalog: Object) -> bool:
	_assets = catalog
	gameplay_catalog = catalog.load_gameplay_catalog()
	if gameplay_catalog == null:
		return false
	for source in ["common/item_basic.dat", "common/item_skill.dat"]:
		_item_names.merge(catalog.text_messages(source))
	return true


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
