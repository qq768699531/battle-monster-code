extends RefCounted

## 本作背包归属、堆叠规则和道具行；道具编号编码和类别契约由引擎侧 ItemKind 定义。

const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")
const CaptureBall = preload("res://game/inventory/capture_ball/capture_ball.gd")

## `Item_stdAdd` 在查袋前分派伪道具；23／24 只发提示，25／26 分别入账经验与金币。
enum Pseudo {
	GROUP_23 = 23,
	GROUP_24 = 24,
	EXPERIENCE = 25,
	MONEY = 26,
}

const PSEUDO_KINDS := [Pseudo.GROUP_23, Pseudo.GROUP_24, Pseudo.EXPERIENCE, Pseudo.MONEY]

enum Bag {
	ITEMS = 0,          ## 原生袋 0：第 1／7 组，战斗道具窗口的普通道具页
	EQUIPMENT = 1,      ## 第 2 组，队伍装备选择与装备提交使用同一袋。
	SKILL_BOOKS = 3,    ## 原生袋 3：第 4 组（技能书）。`Item_fndBag` 把 `IK_BOOK` 映到
	                    ## `INVENTORY_BAG_BOOK` = 3，`Menu_Item_SetMenuList` 的 `case 3` 给
	                    ## 「合成」（`Menu_List_Set(0xAu)` → 文案 177）＋「丢弃」（`Menu_List_Set(6u)`）
	CAPTURE_BALLS = 4,  ## 原生袋 4：捕获球页（`Battle_Item_Capture_Get` 只列这一袋）
}

## 原生袋号 2、5 只由 `bag_of` 的「组 2–6 → 袋 组号−1」规则产生，尚无消费点可证语义，故不登记。
## 菜单道具页的袋数是 0–5 共 6 个。
const BAG_COUNT := 6


static func is_pseudo(kind: int) -> bool:
	return PSEUDO_KINDS.has(kind)


## 原生 ``Menu_Item_*`` 的背包归属；不属于任何袋时返回 -1。
static func bag_of(kind: int, index: int) -> int:
	if kind >= ItemKind.Kind.EQUIPMENT and kind <= ItemKind.Kind.GROUP_6:
		return kind - 1
	if kind == ItemKind.Kind.GROUP_7 and \
			index in [CaptureBall.Index.NORMAL, CaptureBall.Index.STRONG]:
		return Bag.CAPTURE_BALLS
	if kind == ItemKind.Kind.CONSUMABLE or kind == ItemKind.Kind.GROUP_7:
		return Bag.ITEMS
	return -1


## 原生 `Item_stdMax`：单格堆叠上限；等于 1 时跳过丢弃数量选择。
static func max_stack(kind: int, index: int) -> int:
	match kind:
		ItemKind.Kind.CONSUMABLE:
			if index >= 19 and index <= 24:
				return 10
			return 99
		ItemKind.Kind.MATERIAL:
			return 99
		ItemKind.Kind.SKILL_BOOK:
			return 10
		ItemKind.Kind.GROUP_7:
			if index in [CaptureBall.Index.NORMAL, CaptureBall.Index.STRONG]:
				return 1
			return 20
	return 1


## 同种道具先合并数量再向上取整，满袋时仍可补足已有的一格。
static func stack_slots(kind: int, index: int, quantity: int) -> int:
	var maximum := max_stack(kind, index)
	return int((quantity + maximum - 1) / maximum)


## 保留一个零，并避免把超出整数范围的存档键转换成整数。
static func canonical_numeric_key(value: String) -> String:
	var stripped := value.lstrip("0")
	if stripped.is_empty() and not value.is_empty():
		return "0"
	return stripped


## 目录编号只解析九位以内的有效数字，存档原键可以有任意个前导零。
static func catalog_id(key: Variant) -> int:
	if not key is String:
		return -1
	var numeric := canonical_numeric_key(key)
	if numeric.length() > 9 or not numeric.is_valid_int() or numeric.begins_with("+") or numeric.begins_with("-"):
		return -1
	return int(numeric)


## 存档允许前导零。返回实际键名供原位更新；空串表示未持有，null 表示重复编号，
## 调用方必须拒绝写入，不能任选一格扣除或发放。
static func inventory_key(inventory: Dictionary, item_id: int) -> Variant:
	var wanted := str(item_id)
	var found := ""
	for key: Variant in inventory:
		if key is String and canonical_numeric_key(key) == wanted:
			if not found.is_empty():
				return null
			found = key
	return found


static func item_row(entry: ItemDefinition) -> Dictionary:
	var row := {"id": entry.id, "type": entry.type, "index": entry.index,
		"name": "原道具 %d:%d" % [entry.type, entry.index],
		"grade_index": entry.grade_index, "icon": entry.icon}
	if not entry.name_record.is_empty():
		row["name_record"] = entry.name_record
	if not entry.result_name_record.is_empty():
		row["result_name_record"] = entry.result_name_record
	if not entry.result_description_record.is_empty():
		row["result_description_record"] = entry.result_description_record
	if entry.purchase_price >= 0:
		row["purchase_price"] = entry.purchase_price
	if not entry.detail_slots.is_empty():
		row["detail_slots"] = entry.detail_slots.duplicate()
	return row


## 同编号的存档键合并数量，已知项按目录顺序，未解析项按编号升序排在末尾。
static func rows_for_bag(progress: Dictionary, catalog: GameplayData,
		category: int) -> Array[Dictionary]:
	var inventory: Variant = progress.get("inventory", {})
	if not inventory is Dictionary:
		inventory = {}

	var quantities := {}
	for key: Variant in inventory:
		var item_id := catalog_id(key)
		if item_id < 0:
			continue
		var quantity: Variant = inventory[key]
		if not quantity is int or quantity <= 0:
			continue
		quantities[item_id] = quantities.get(item_id, 0) + quantity

	var rows: Array[Dictionary] = []
	# 经验加成道具（`Ball_stdUse:1060-1070`）要按引用改写存档的 `standard_progress + 7`，
	# 而 `ItemEffect.apply` 只拿得到道具行，所以行里带上参数表这一份引用（战斗与菜单同源）。
	var parameter: Variant = progress.get("parameter")
	for entry: ItemDefinition in catalog.items:
		var item_id: int = entry.id
		var type: int = entry.type
		var index: int = entry.index
		if item_id != ItemKind.id_of(type, index) or bag_of(type, index) != category or \
				not quantities.has(item_id):
			continue
		var row := item_row(entry)
		row["quantity"] = quantities[item_id]
		if parameter is Dictionary:
			row["parameter"] = parameter
		rows.append(row)
		quantities.erase(item_id)

	var unknown_ids: Array = quantities.keys()
	unknown_ids.sort()
	for item_id: Variant in unknown_ids:
		var type := ItemKind.kind_of(item_id)
		var index := ItemKind.index_of(item_id)
		if bag_of(type, index) != category:
			continue
		rows.append({"id": item_id, "type": type, "index": index,
			"quantity": quantities[item_id], "name": "未解析原道具 %d" % item_id})
	return rows
