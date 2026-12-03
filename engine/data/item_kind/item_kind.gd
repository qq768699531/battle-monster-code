extends RefCounted
class_name ItemKind
## 原生道具编号与类别契约。
##
## `Item_datBasic` 以 `type`（= `item_basic.dat` 的组号）选组、`id % 1000` 取组内索引，
## 所以道具号恒为 `type * 1000 + index`（见 `wiki\data-format\dat-item-table.md`）。只有能对上原生消费点的
## 组才起语义名；其余保留 `GROUP_n` 并注明「含义未确认」，不按外观猜。

const ID_SCALE := 1000

enum Kind {
	CONSUMABLE = 1,   ## 第 1 组：可用道具（`wiki\data-format\dat-item-food.md`）
	EQUIPMENT = 2,    ## 第 2 组：装备（`battle.gd` 按 `type == 2` 查装备；`Field_Item_Sell_Price` 固定 100）
	MATERIAL = 3,     ## 第 3 组：材料（`wiki\data-format\dat-item-basic.md`「材料引用第 3 组」）
	SKILL_BOOK = 4,   ## 第 4 组：技能书（`item_skill.dat` 的类型 4 入口；`book_model` 只收 type 4）
	ATTRIBUTE_BALL = 5,      ## 第 5 组：属性球（`capture_rating` 的 5 号索引 1–6 对应六属性）
	GROUP_6 = 6,      ## 原生第 6 组，含义未确认
	GROUP_7 = 7,      ## 原生第 7 组，具体用途依消费点确认
}

static func kind_of(item_id: int) -> int:
	return int(item_id / ID_SCALE)


static func index_of(item_id: int) -> int:
	return item_id % ID_SCALE


static func id_of(kind: int, index: int) -> int:
	return kind * ID_SCALE + index
