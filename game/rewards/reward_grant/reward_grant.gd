extends RefCounted
## 金币、经验和道具入账及奖励提示；精灵入包由 MonsterAcquisition 统一处理。
## 事务可把提示暂存到回执确认并写盘后发送。

const ExperienceProgress = preload("res://game/growth/experience_progress/experience_progress.gd")
const InventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const QuestNotice = preload("res://game/field/quests/quest_notice/quest_notice.gd")
const Book = preload("res://game/collection/book_records/book_records.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const MONEY_MAX := 999999999

enum ItemStatus { SUCCESS, FULL, ERROR }


static func money(progress: Dictionary, amount: int, emit := Callable()) -> void:
	if amount <= 0:
		return
	var parameter: Variant = progress.get("parameter")
	if not parameter is Dictionary or not parameter.get("moneyBalance") is int:
		push_error("获得金币失败：存档余额无效")
		return
	parameter.moneyBalance = mini(MONEY_MAX, parameter.moneyBalance + amount)
	announce(money_effect(amount), emit)


static func experience(progress: Dictionary, amount: int, emit := Callable()) -> void:
	if amount <= 0:
		return
	var parameter: Variant = progress.get("parameter")
	if not parameter is Dictionary or not parameter.get("development") is Dictionary:
		push_error("获得经验失败：存档经验无效")
		return
	ExperienceProgress.add_hero_experience(parameter, amount)
	announce(_effect(InventoryRules.Pseudo.GROUP_23, amount), emit)


## `Item_stdAddEx` 的绿色补充剂入手即永久生效，不占背包，也不触发物品任务清点。
## 返回空串表示已入账；失败时不修改存档，也不发送提示。
static func item(progress: Dictionary, item_id: int, quantity: int,
		record: ItemDefinition, emit := Callable()) -> String:
	return str(item_result(progress, item_id, quantity, record, emit).message)


static func item_result(progress: Dictionary, item_id: int, quantity: int,
		record: ItemDefinition, emit: Callable = Callable()) -> Dictionary:
	var type := ItemKind.kind_of(item_id)
	var index := ItemKind.index_of(item_id)
	if item_id < 0 or quantity <= 0 or record == null or \
			record.type != type or record.index != index:
		return {"status": ItemStatus.ERROR, "message": "原物品目录缺少 %d:%d" % [type, index]}
	if type == ItemKind.Kind.GROUP_7 and index == ItemEffect.AUTO_EXPERIENCE_INDEX:
		var parameter: Variant = progress.get("parameter")
		if not parameter is Dictionary:
			return {"status": ItemStatus.ERROR, "message": "获得绿色补充剂失败：存档参数无效"}
		parameter[StoryRuntime.AUTO_EXPERIENCE_BONUS_KEY] = true
		announce({"kind": "auto-experience-obtained"}, emit)
		return {"status": ItemStatus.SUCCESS, "message": ""}
	var bag := InventoryRules.bag_of(type, index)
	if bag < 0 or not progress.get("inventory") is Dictionary:
		return {"status": ItemStatus.ERROR, "message": "原物品类型 %d 没有可用背包" % type}
	var inventory: Dictionary = progress.inventory
	var existing_key := ""
	for key: Variant in inventory:
		if InventoryRules.canonical_numeric_key(str(key)) == str(item_id):
			if not existing_key.is_empty():
				return {"status": ItemStatus.ERROR, "message": "原物品背包存在重复数值键"}
			existing_key = str(key)
	var previous := 0
	if not existing_key.is_empty():
		previous = inventory[existing_key]
	if previous < 0 or previous > 65535:
		return {"status": ItemStatus.ERROR, "message": "原物品已有数量超出可保存范围"}
	if previous + quantity > 65535:
		return {"status": ItemStatus.FULL, "message": "原物品数量超出可保存范围"}
	var occupied := 0
	for key: Variant in inventory:
		if str(key) == existing_key:
			continue
		var numeric_key := InventoryRules.canonical_numeric_key(str(key))
		if numeric_key.length() > 9:
			return {"status": ItemStatus.ERROR, "message": "原物品背包键无法判定容量分类"}
		var existing_id := int(numeric_key)
		var existing_type := ItemKind.kind_of(existing_id)
		var existing_index := ItemKind.index_of(existing_id)
		if InventoryRules.bag_of(existing_type, existing_index) == bag:
			occupied += _stack_slots(int(inventory[key]),
				InventoryRules.max_stack(existing_type, existing_index))
	var final_slots := occupied + _stack_slots(previous + quantity,
		InventoryRules.max_stack(type, index))
	var capacities: Array[int] = SaveData.item_capacities(progress)
	if capacities.is_empty():
		return {"status": ItemStatus.ERROR, "message": "存档道具包容量无效"}
	if final_slots > capacities[bag]:
		return {"status": ItemStatus.FULL, "message": "原物品包已满（分类 %d）" % bag}
	if existing_key.is_empty():
		existing_key = str(item_id)
	inventory[existing_key] = previous + quantity
	Book.discover_item(progress, item_id)
	announce({"itemId": item_id, "count": quantity, "iconFrame": record.icon}, emit)
	return {"status": ItemStatus.SUCCESS, "message": ""}


## 任一物品袋没有空格时显示野外容量警示；背包槽数沿用入包时的堆叠规则。
static func any_item_bag_full(progress: Dictionary) -> bool:
	if not progress.get("inventory") is Dictionary:
		push_error("读取物品背包容量失败：存档背包无效")
		return false
	var inventory: Dictionary = progress["inventory"]
	var capacities: Array[int] = SaveData.item_capacities(progress)
	if capacities.size() != InventoryRules.BAG_COUNT:
		return false
	var used_slots_by_bag: Array[int] = []
	for _bag_index: int in InventoryRules.BAG_COUNT:
		used_slots_by_bag.append(0)
	for item_key: String in inventory:
		var numeric_key: String = InventoryRules.canonical_numeric_key(item_key)
		if not numeric_key.is_valid_int():
			push_error("读取物品背包容量失败：道具键无法分类")
			return false
		var item_id: int = int(numeric_key)
		if item_id < 0:
			push_error("读取物品背包容量失败：道具编号无效")
			return false
		var item_type: int = ItemKind.kind_of(item_id)
		var item_index: int = ItemKind.index_of(item_id)
		var bag: int = InventoryRules.bag_of(item_type, item_index)
		if bag < 0:
			push_error("读取物品背包容量失败：道具类型没有对应的背包")
			return false
		if not inventory[item_key] is int:
			push_error("读取物品背包容量失败：道具数量无效")
			return false
		var quantity: int = inventory[item_key]
		if quantity < 0:
			push_error("读取物品背包容量失败：道具数量为负")
			return false
		var stack_limit: int = InventoryRules.max_stack(item_type, item_index)
		used_slots_by_bag[bag] += _stack_slots(quantity, stack_limit)
	for bag_index: int in InventoryRules.BAG_COUNT:
		if used_slots_by_bag[bag_index] >= capacities[bag_index]:
			return true
	return false


static func _canonical_numeric_key(value: String) -> String:
	return InventoryRules.canonical_numeric_key(value)


static func _stack_slots(quantity: int, maximum: int) -> int:
	return int((quantity + maximum - 1) / maximum)


static func money_effect(amount: int) -> Dictionary:
	return _effect(InventoryRules.Pseudo.GROUP_24, amount)


static func _effect(kind: int, amount: int) -> Dictionary:
	return {"itemId": ItemKind.id_of(kind, 0), "count": amount, "iconFrame": -1}


static func announce(effect: Dictionary, emit: Callable = Callable()) -> void:
	if emit.is_valid():
		emit.call(str(effect.get("kind", "item-obtained")), effect)
	else:
		present_effects([effect])


static func present_effects(effects: Array) -> void:
	for effect: Dictionary in effects:
		if effect.get("kind") == "auto-experience-obtained":
			MessageStack.say("#C5" + AssetCatalog.text_message(Msg.SOURCE, 452).replace("%%", "%"))
			continue
		if effect.get("kind") == "quest-progress":
			QuestNotice.present_progress(effect)
			continue
		if effect.get("kind") == "monster-obtained":
			var species := int(effect.species)
			var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
			var definition: MonsterDefinition = null
			if catalog != null:
				definition = catalog.monster(species)
			if definition == null:
				push_error("获得精灵提示缺少物种 %d" % species)
				continue
			var name_text := definition.name_text(AssetCatalog)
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
