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

## 伪道具：`Item_stdAdd` 在查袋之前先按组号分派，这几组**不进任何背包**。
## 道具号编码与真道具相同（组号 × 1000 + 索引），所以 26000 就是「2000 块钱」。
## 事件 2 的初始包里有 `Op.ADD_ITEM(26000, 2000)`，宝箱表的 26000 也是钱（`Battle_Drop_BOX`）。
enum Pseudo {
	GROUP_23 = 23,   ## 含义未确认；`Item_stdAdd` 只把记录清零并返回成功
	GROUP_24 = 24,   ## 同上
	EXPERIENCE = 25, ## `Param_expSET(6, 数量)`：加进英雄 `player_progress`
	MONEY = 26,      ## `Param_moneySET(数量)`：加进 `money_balance`
}

## 组 23–26 都在 `Item_stdAdd` 查袋之前分派，永不进入任何背包。
const PSEUDO_KINDS := [Pseudo.GROUP_23, Pseudo.GROUP_24, Pseudo.EXPERIENCE, Pseudo.MONEY]

## 捕获球在原生第 7 组里的两个索引（`Battle_Capture_Action_IsCapture` 单独调权）。
const CAPTURE_BALL_INDEX := 6
const CAPTURE_BALL_STRONG_INDEX := 7
## 第 7 组第 20 号「超级大理石」：`Ball_stdUse` 的 `SHIWORD(n4) == 20` 分支
## （`feel += food > 30 ? 70 : 140` 后再 `Ball_stdFood(ball, 100)`）。
const SUPER_MARBLE_INDEX := 20


static func kind_of(item_id: int) -> int:
	return int(item_id / ID_SCALE)


static func index_of(item_id: int) -> int:
	return item_id % ID_SCALE


static func id_of(kind: int, index: int) -> int:
	return kind * ID_SCALE + index


## 伪道具（组 23–26）：`Item_stdAdd` 不查袋、不登记图鉴，但仍推 `Item_stdAddEx` 的入手提示。
static func is_pseudo(kind: int) -> bool:
	return PSEUDO_KINDS.has(kind)
