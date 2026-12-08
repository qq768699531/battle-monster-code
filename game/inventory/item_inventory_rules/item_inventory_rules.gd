extends RefCounted

## 本作背包归属与堆叠规则；道具编号编码和类别契约由引擎侧 ItemKind 定义。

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
	SKILL_BOOKS = 3,    ## 原生袋 3：第 4 组（技能书）。`Item_fndBag` 把 `IK_BOOK` 映到
	                    ## `INVENTORY_BAG_BOOK` = 3，`Menu_Item_SetMenuList` 的 `case 3` 给
	                    ## 「合成」（`Menu_List_Set(0xAu)` → 文案 177）＋「丢弃」（`Menu_List_Set(6u)`）
	CAPTURE_BALLS = 4,  ## 原生袋 4：捕获球页（`Battle_Item_Capture_Get` 只列这一袋）
}

## 原生袋号 1、2、5 只由 `bag_of` 的「组 2–6 → 袋 组号−1」规则产生，尚无消费点可证语义，故不登记。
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
			return 10 if index >= 19 and index <= 24 else 99
		ItemKind.Kind.MATERIAL:
			return 99
		ItemKind.Kind.SKILL_BOOK:
			return 10
		ItemKind.Kind.GROUP_7:
			return 1 if index in [
				CaptureBall.Index.NORMAL, CaptureBall.Index.STRONG] else 20
	return 1


## 保留一个零，并避免把超出整数范围的存档键转换成整数。
static func canonical_numeric_key(value: String) -> String:
	var first_nonzero := 0
	while first_nonzero < value.length() - 1 and value.substr(first_nonzero, 1) == "0":
		first_nonzero += 1
	return value.substr(first_nonzero)


static func stack_slots(quantity: int, maximum: int) -> int:
	return int((quantity + maximum - 1) / maximum)
