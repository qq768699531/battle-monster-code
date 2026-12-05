extends RefCounted
## 奖励入账与提示的统一入口；事务可把提示暂存到回执确认并写盘后发送。

const ExperienceProgress = preload("res://game/growth/experience_progress/experience_progress.gd")
const InventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const Book = preload("res://game/collection/book_records/book_records.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const MONEY_MAX := 999999999


static func money(progress: Dictionary, amount: int, emit := Callable()) -> void:
	if amount <= 0:
		return
	var parameter: Variant = progress.get("parameter")
	if not parameter is Dictionary or not parameter.get("moneyBalance") is int:
		push_error("获得金币失败：存档余额无效")
		return
	parameter.moneyBalance = mini(MONEY_MAX, parameter.moneyBalance + amount)
	_announce(money_effect(amount), emit)


static func experience(progress: Dictionary, amount: int, emit := Callable()) -> void:
	if amount <= 0:
		return
	var parameter: Variant = progress.get("parameter")
	if not parameter is Dictionary or not parameter.get("development") is Dictionary:
		push_error("获得经验失败：存档经验无效")
		return
	ExperienceProgress.add_hero_experience(parameter, amount)
	_announce(_effect(InventoryRules.Pseudo.GROUP_23, amount), emit)


## 返回空串表示已入包；失败时不修改存档，也不发送提示。
static func item(progress: Dictionary, item_id: int, quantity: int,
		record: ItemDefinition, emit := Callable()) -> String:
	var type := ItemKind.kind_of(item_id)
	var index := ItemKind.index_of(item_id)
	if item_id < 0 or quantity <= 0 or record == null or \
			record.type != type or record.index != index:
		return "原物品目录缺少 %d:%d" % [type, index]
	var bag := InventoryRules.bag_of(type, index)
	if bag < 0 or not progress.get("inventory") is Dictionary:
		return "原物品类型 %d 没有可用背包" % type
	var inventory: Dictionary = progress.inventory
	var existing_key := ""
	for key: Variant in inventory:
		if _canonical_numeric_key(str(key)) == str(item_id):
			if not existing_key.is_empty():
				return "原物品背包存在重复数值键"
			existing_key = str(key)
	var previous: int = inventory[existing_key] if not existing_key.is_empty() else 0
	if previous + quantity > 65535:
		return "原物品数量超出可保存范围"
	var occupied := 0
	for key: Variant in inventory:
		if str(key) == existing_key:
			continue
		var numeric_key := _canonical_numeric_key(str(key))
		if numeric_key.length() > 9:
			return "原物品背包键无法判定容量分类"
		var existing_id := int(numeric_key)
		var existing_type := ItemKind.kind_of(existing_id)
		var existing_index := ItemKind.index_of(existing_id)
		if InventoryRules.bag_of(existing_type, existing_index) == bag:
			occupied += _stack_slots(int(inventory[key]),
				InventoryRules.max_stack(existing_type, existing_index))
	var final_slots := occupied + _stack_slots(previous + quantity,
		InventoryRules.max_stack(type, index))
	if final_slots > SaveData.item_capacity(progress, bag):
		return "原物品包已满（分类 %d）" % bag
	if existing_key.is_empty():
		existing_key = str(item_id)
	inventory[existing_key] = previous + quantity
	Book.discover_item(progress, item_id)
	_announce({"itemId": item_id, "count": quantity, "iconFrame": record.icon}, emit)
	return ""


static func monster(progress: Dictionary, record: Dictionary, catalog: GameplayData,
		emit := Callable(), grade_override := -1) -> String:
	var species := int(record.get("species", -1))
	var definition: MonsterDefinition = catalog.monster(species % 1000) if catalog != null else null
	if definition == null:
		return "缺少原物种 %d" % species
	if not progress.get("monsters") is Array or \
			progress.monsters.size() >= SaveData.monster_capacity(progress):
		return "怪物背包已满，捕获到的精灵没有入包"
	progress.monsters.append(record)
	Book.discover_monster(progress, species)
	_announce(monster_effect(record, definition, grade_override), emit)
	return ""


static func monster_effect(record: Dictionary, definition: MonsterDefinition,
		grade_override := -1) -> Dictionary:
	return {"kind": "monster-obtained", "species": int(record["species"]),
		"grade": grade_override if grade_override >= 0 else int(definition.attribute_entry),
		"nickname": int(record.get("nickname", 0)),
		"attribute": int(definition.attribute_group) - 1}


static func _canonical_numeric_key(value: String) -> String:
	var first_nonzero := 0
	while first_nonzero < value.length() - 1 and value.substr(first_nonzero, 1) == "0":
		first_nonzero += 1
	return value.substr(first_nonzero)


static func _stack_slots(quantity: int, maximum: int) -> int:
	return int((quantity + maximum - 1) / maximum)


static func money_effect(amount: int) -> Dictionary:
	return _effect(InventoryRules.Pseudo.GROUP_24, amount)


static func _effect(kind: int, amount: int) -> Dictionary:
	return {"itemId": ItemKind.id_of(kind, 0), "count": amount, "iconFrame": -1}


static func _announce(effect: Dictionary, emit: Callable) -> void:
	if emit.is_valid():
		emit.call(str(effect.get("kind", "item-obtained")), effect)
	else:
		present_effects([effect])


static func present_effects(effects: Array) -> void:
	for effect: Dictionary in effects:
		if effect.get("kind") == "monster-obtained":
			var species := int(effect.species) % 1000
			var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
			var definition: MonsterDefinition = catalog.monster(species) if catalog != null else null
			if definition == null:
				push_error("获得精灵提示缺少物种 %d" % species)
				continue
			var names: Dictionary = AssetCatalog.text_messages("common/item_mon.dat")
			var name_text := str(names.get(definition.name_record, ""))
			if name_text.is_empty():
				push_error("获得精灵提示缺少名称 %d" % species)
				continue
			MessageStack.push_monster(name_text, int(effect.grade),
				int(effect.nickname), int(effect.attribute))
			continue
		var kind := ItemKind.kind_of(int(effect.itemId))
		var label: int
		match kind:
			InventoryRules.Pseudo.GROUP_23, InventoryRules.Pseudo.EXPERIENCE:
				label = Msg.Id.EXPERIENCE_LABEL
			InventoryRules.Pseudo.GROUP_24, InventoryRules.Pseudo.MONEY:
				label = Msg.Id.MONEY_LABEL
			_:
				MessageStack.push_item(int(effect.itemId), int(effect.count))
				continue
		MessageStack.push_pseudo_item(AssetCatalog.text_message(Msg.SOURCE, label), int(effect.count))
