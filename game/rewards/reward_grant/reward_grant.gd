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
## `Item_datBasic` 的 grade_index 与 `Ball_stdGradeINDEX` 使用不同的文字调色板。
const ITEM_GRADE_COLORS := ["#C6", "#C7", "#C8", "#C9"]
## Ball_stdGradeINDEX:8–14 先取 0x9C20C 的 #CA，再取 0x9C208 的 #CB。
const MONSTER_GRADE_COLORS := ["#CA", "#CB", "#CC", "#CD", "#CE", "#CF"]

enum ItemStatus { SUCCESS, FULL, ERROR, DENIED }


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
	announce(_effect(InventoryRules.Pseudo.EXPERIENCE_NOTICE, amount), emit)


## `Item_stdAddEx` 的精灵包和绿色补充剂入手即生效，不占背包，也不触发物品任务清点。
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
	# Item_stdAddEx:18–31 只调用一次 Ball_bagPlus(20)，即使已满也不转入物品袋。
	if type == ItemKind.Kind.CASH_ITEM and index == ItemEffect.CAPACITY_INDEX:
		var capacity := SaveData.monster_capacity(progress)
		if capacity <= 0:
			return {"status": ItemStatus.ERROR, "message": "获得精灵包失败：存档容量无效"}
		progress.monsterCapacity = mini(ItemEffect.CAPACITY_MAX, capacity + ItemEffect.CAPACITY_GAIN)
		announce({"itemId": item_id, "count": quantity, "iconFrame": record.icon}, emit)
		return {"status": ItemStatus.SUCCESS, "message": ""}
	if type == ItemKind.Kind.CASH_ITEM and index == ItemEffect.AUTO_EXPERIENCE_INDEX:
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
	var existing_key: Variant = InventoryRules.inventory_key(inventory, item_id)
	if existing_key == null:
		return {"status": ItemStatus.ERROR, "message": "原物品背包存在重复数值键"}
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
			occupied += InventoryRules.stack_slots(existing_type, existing_index, int(inventory[key]))
	var capacities: Array[int] = SaveData.item_capacities(progress)
	if capacities.is_empty():
		return {"status": ItemStatus.ERROR, "message": "存档道具包容量无效"}
	if not InventoryRules.fits_quantity(item_id, previous, quantity, capacities[bag] - occupied):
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
		used_slots_by_bag[bag] += InventoryRules.stack_slots(item_type, item_index, quantity)
	for bag_index: int in InventoryRules.BAG_COUNT:
		if used_slots_by_bag[bag_index] >= capacities[bag_index]:
			return true
	return false


static func money_effect(amount: int) -> Dictionary:
	return _effect(InventoryRules.Pseudo.MONEY_NOTICE, amount)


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
			push_monster(name_text, int(effect.grade),
				int(effect.nickname), int(effect.attribute))
			continue
		var kind := ItemKind.kind_of(int(effect.itemId))
		# `Item_datBasic:54–64` 以组号选经验或金币，`Item_stdAddEx:56–57` 套用无图标提示。
		var label: int
		match kind:
			InventoryRules.Pseudo.EXPERIENCE_NOTICE, InventoryRules.Pseudo.EXPERIENCE:
				label = Msg.Id.EXPERIENCE_LABEL
			InventoryRules.Pseudo.MONEY_NOTICE, InventoryRules.Pseudo.MONEY:
				label = Msg.Id.MONEY_LABEL
			_:
				push_item(int(effect.itemId), int(effect.count))
				continue
		MessageStack.say_record(Msg.Id.PSEUDO_ITEM_OBTAINED,
			[AssetCatalog.text_message(Msg.SOURCE, label), int(effect.count)])


## `Item_stdAddEx`：按物品编号解析图标、品级与当前语言的名称。
static func push_item(item_id: int, count: int = 1) -> bool:
	var record := _item_record(item_id)
	if record == null:
		return false
	var item_name := _item_name(record.name_record)
	if item_name.is_empty():
		push_error("消息提示栈：道具 %d 没有名称" % item_id)
		return false
	var color := _item_grade_color(record)
	if color.is_empty():
		return false
	return MessageStack.say_record_icon(record.icon, Msg.Id.ITEM_OBTAINED, [color, item_name, count])


## `Ball_stdUseEx` 返回 31：技能结果名按书的品级着色，不显示道具图标。
static func push_item_mix(item_id: int) -> bool:
	var record := _item_record(item_id)
	if record == null:
		return false
	var item_name := _item_name(record.result_name_record)
	if item_name.is_empty():
		push_error("消息提示栈：技能书 %d 没有结果名称" % item_id)
		return false
	var color := _item_grade_color(record)
	if color.is_empty():
		return false
	return MessageStack.say_record(Msg.Id.ITEM_MIX_DONE, [color, item_name, "#C0"])


static func _item_record(item_id: int) -> ItemDefinition:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	if catalog == null:
		push_error("消息提示栈：玩法目录不可用，无法解析道具 %d" % item_id)
		return null
	var record: ItemDefinition = catalog.item(item_id)
	if record == null:
		push_error("消息提示栈：道具 %d 不存在" % item_id)
	return record


static func _item_name(key: String) -> String:
	if key.is_empty():
		return ""
	var source := "common/item_basic.dat"
	if key.begins_with("item_skill."):
		source = "common/item_skill.dat"
	return AssetCatalog.text_message(source, key)


static func _item_grade_color(record: ItemDefinition) -> String:
	if record.grade_index >= 0 and record.grade_index < ITEM_GRADE_COLORS.size():
		return ITEM_GRADE_COLORS[record.grade_index]
	push_error("消息提示栈：道具 %d 的品级无效" % record.id)
	return ""


## `Ball_stdAddEx`：品级色和可选性格前缀在名称前，球图标由属性组决定。
static func push_monster(name_text: String, grade: int, nickname_code: int,
		attribute_group: int) -> bool:
	var prefix := ""
	if grade >= 0 and grade < MONSTER_GRADE_COLORS.size():
		prefix = MONSTER_GRADE_COLORS[grade]
	if nickname_code > 0:
		var nickname := MessageStack.resolve(Msg.SOURCE, Msg.Id.NICKNAME_PREFIX + nickname_code)
		if not nickname.is_empty():
			prefix += nickname + " "
	var icon := -1
	var ball_icon_frames: Array[int] = AssetCatalog.ball_icon_frames()
	if attribute_group >= 0 and attribute_group < ball_icon_frames.size():
		icon = ball_icon_frames[attribute_group]
	return MessageStack.notify(icon, prefix + MessageStack.resolve(
		Msg.SOURCE, Msg.Id.MONSTER_OBTAINED, [name_text]))
