extends RefCounted

## 队伍页与嵌入式选择窗共用的精灵展示查询。

const AWAKENED_NAME_COLOR := Color("#fccf45")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")


static func species(catalog: GameplayData, species_id: int) -> MonsterDefinition:
	if catalog != null:
		return catalog.monster(species_id)
	return null


static func member_species(catalog: GameplayData, member: Variant) -> MonsterDefinition:
	if not member is Dictionary:
		return null
	var args: Variant = member.get("nativeArguments")
	if not args is Array or args.is_empty() or not args[0] is int:
		return null
	return species(catalog, int(args[0]))


static func icon(catalog: GameplayData, assets: Object, member: Variant) -> Texture2D:
	var record := member_species(catalog, member)
	if record == null:
		return null
	var icon_id: Variant = Menu.menu_ball_icon(record.attribute_group, AssetCatalog.ball_icon_frames())
	if icon_id != null:
		return assets.item_icon(int(icon_id))
	return null


static func grade(catalog: GameplayData, member: Variant) -> Variant:
	var record := member_species(catalog, member)
	if record != null:
		return SlotGrade.of(record.attribute_entry, true)
	return null


static func attribute(catalog: GameplayData, member: Variant) -> int:
	var record := member_species(catalog, member)
	if record != null:
		return record.attribute_group
	return -1


static func item_icon(catalog: GameplayData, item_id: int) -> int:
	if catalog != null:
		var record: ItemDefinition = catalog.item(item_id)
		if record != null:
			return record.icon
	return -1


static func item_name(item: Dictionary, names: Dictionary) -> String:
	var name_record: Variant = item.get("name_record")
	if name_record is String and names.has(name_record):
		return str(names[name_record])
	var item_name: Variant = item.get("name")
	if item_name is String and not item_name.is_empty():
		return str(item_name)
	return "原道具 %d:%d" % [int(item.get("type", -1)), int(item.get("index", -1))]


static func portrait_offset(catalog: GameplayData, species_id: int, variant: int) -> Vector2:
	var record := species(catalog, species_id)
	if record == null or variant < 0 or variant >= record.portrait_offset.size():
		return Vector2.ZERO
	return record.portrait_offset[variant]
