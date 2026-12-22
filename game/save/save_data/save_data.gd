extends RefCounted
## 本作存档数据的访问规则：角色、物品栏、怪物栏、持有数等可变数据。
##
## 原生这些值都在 `ParamData`（存档里的 `itemCapacity`／`monsterCapacity`／`monsters`／
## `inventory` 等），菜单、商店、战斗结算、剧情共用同一份。模块只从这里按 `progress` 读，
## 不各自写 72／20，也不在读取时补默认数组；**缺键或类型不对就是存档数据错误**。
## 静态的种族／图鉴数值不属于存档，仍走 `content/` 与 `AssetCatalog`。

const InventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")

## 原生 `ItemData.bags` 的袋数（0 道具、1 装备、2 素材、3 技能书、4 精灵球、5 特殊球）。
const BAG_COUNT := 6
## Item_bagSet:3–8 每类最多 72 格，新建角色时六类均按上限开放。
const ITEM_CAPACITY_MAX := 72
const INITIAL_ITEM_CAPACITY := ITEM_CAPACITY_MAX
## 新建角色时写入的初值（原生 `ParamData.monsterCapacity` 初值）。
const INITIAL_MONSTER_CAPACITY := 20
## 怪物栏的硬上限：原生 `Ball_bagSet` 与 `Ball_bagPlus` 都把全局的
## `ItemData.monster_slot_capacity` 夹到 100（100 条 ×104 字节正好占满记录数组）。
## 上限本身是**存档里的运行时值**，只有这个夹断值才是常量；逐条上限见 `monster_capacity()`。
const MONSTER_CAPACITY_MAX := 100
## 装备袋（`Item_bagList` 的 1 号袋）。
const EQUIPMENT_BAG := 1
## 出战位上限（`ItemData.party_monsters[0..2]`）。
const PARTY_SIZE := 3


## 新建角色用的六袋初值；只有角色创建这一处用，读取路径不走它。
static func initial_item_capacities() -> Array[int]:
	var caps: Array[int] = []
	for _bag in BAG_COUNT:
		caps.append(INITIAL_ITEM_CAPACITY)
	return caps


## 六袋上限。必须是长度 6 的非负整数数组；否则报错并返回空数组。
static func item_capacities(progress: Dictionary) -> Array[int]:
	var raw: Variant = progress.get("itemCapacity")
	if not raw is Array or raw.size() != BAG_COUNT:
		push_error("存档缺少合法的 itemCapacity[%d]：%s" % [BAG_COUNT, raw])
		return []
	var caps: Array[int] = []
	for bag in BAG_COUNT:
		var value: Variant = raw[bag]
		if not value is int or value < 0:
			push_error("存档的 itemCapacity[%d] 不是非负整数：%s" % [bag, value])
			return []
		caps.append(value)
	return caps


static func item_capacity(progress: Dictionary, bag: int) -> int:
	if bag < 0 or bag >= BAG_COUNT:
		return 0
	var caps := item_capacities(progress)
	if bag < caps.size():
		return caps[bag]
	return 0


## 怪物栏上限。必须是正整数；否则报错并返回 0。
static func monster_capacity(progress: Dictionary) -> int:
	var raw: Variant = progress.get("monsterCapacity")
	if not raw is int or raw <= 0:
		push_error("存档缺少合法的 monsterCapacity：%s" % raw)
		return 0
	return raw


## 全部怪物实例（存档 `monsters`，含出战与仓库）。返回记录引用，写字段会落到存档。
static func monsters(progress: Dictionary) -> Array[Dictionary]:
	var raw: Variant = progress.get("monsters")
	if not raw is Array:
		push_error("存档缺少 monsters：%s" % raw)
		return []
	var result: Array[Dictionary] = []
	for member: Variant in raw:
		if not member is Dictionary:
			push_error("存档 monsters 里出现非字典记录：%s" % member)
			return []
		result.append(member)
	return result


static func monster_count(progress: Dictionary) -> int:
	return monsters(progress).size()


## 显式整理仓库。Ball_bagSort:34–59、194–250 按品级、定义号升序排列，
## 再按原槽位重建队伍引用。存档使用紧凑数组，末尾空位由容量与实际数量之差表示。
## 保留实例引用，先校验所有成员和出战下标，再一起更新。入库、交易均不自动调用。
static func sort_monsters(progress: Dictionary, catalog: GameplayData) -> bool:
	var records: Variant = progress.get("monsters")
	var order: Variant = progress.get("partyOrder", [])
	if not records is Array or not order is Array or order.size() > PARTY_SIZE or catalog == null:
		return false
	var entries: Array[Dictionary] = []
	for index in records.size():
		var member: Variant = records[index]
		if not member is Dictionary:
			return false
		if member.is_empty():
			continue
		if not member.get("species") is int:
			return false
		var species := catalog.monster(member.species)
		if species == null:
			return false
		var grade := species.attribute_entry
		var definition_id := species.id
		var args: Variant = member.get("nativeArguments")
		if args is Array and args.size() > 2 and args[2] == 1:
			grade = species.awakened_data.get("attribute_entry", grade)
			definition_id += ItemKind.ID_SCALE
		entries.append({"index": index, "grade": grade, "id": definition_id})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.grade != b.grade:
			return a.grade < b.grade
		if a.id != b.id:
			return a.id < b.id
		return a.index < b.index)
	var sorted: Array[Dictionary] = []
	var positions := {}
	for entry in entries:
		positions[entry.index] = sorted.size()
		sorted.append(records[entry.index])
	var remapped: Array[int] = []
	for index: Variant in order:
		if not index is int or not positions.has(index) or remapped.has(positions[index]):
			return false
		remapped.append(positions[index])
	records.assign(sorted)
	if progress.has("partyOrder"):
		order.assign(remapped)
	return true


static func monster_at(progress: Dictionary, index: int) -> Dictionary:
	var all := monsters(progress)
	if index >= 0 and index < all.size():
		return all[index]
	return {}


## 出战顺序（存档 `partyOrder` 的下标表）。该字段允许缺省（没有出战队伍），
## 缺省就是空数组；出现但不是合法下标数组则报错。
static func party_order(progress: Dictionary) -> Array[int]:
	if not progress.has("partyOrder"):
		return []
	var raw: Variant = progress["partyOrder"]
	if not raw is Array:
		push_error("存档 partyOrder 不是数组：%s" % raw)
		return []
	var result: Array[int] = []
	for index: Variant in raw:
		if not index is int or index < 0:
			push_error("存档 partyOrder 含非法下标：%s" % index)
			return []
		result.append(index)
	return result


## 出战队伍（按 `partyOrder` 映射到 `monsters` 的记录）。
static func party_monsters(progress: Dictionary) -> Array[Dictionary]:
	var all := monsters(progress)
	var result: Array[Dictionary] = []
	for index in party_order(progress):
		if index >= all.size():
			push_error("存档 partyOrder 下标越界：%d / %d" % [index, all.size()])
			return []
		result.append(all[index])
	return result


## 入队；容量满或记录非法返回 false，不静默改存档。
static func add_monster(progress: Dictionary, monster: Dictionary) -> bool:
	if monster.is_empty():
		return false
	var all := monsters(progress)
	if all.size() >= monster_capacity(progress):
		return false
	all.append(monster)
	progress["monsters"] = all
	return true


static func inventory(progress: Dictionary) -> Dictionary:
	var raw: Variant = progress.get("inventory")
	if not raw is Dictionary:
		push_error("存档缺少 inventory：%s" % raw)
		return {}
	return raw


static func item_count(progress: Dictionary, item_id: int) -> int:
	var items := inventory(progress)
	var key: Variant = InventoryRules.inventory_key(items, item_id)
	if key == null:
		push_error("原物品背包存在重复数值键")
		return 0
	var quantity: Variant = items.get(key, 0)
	return quantity if quantity is int else 0
