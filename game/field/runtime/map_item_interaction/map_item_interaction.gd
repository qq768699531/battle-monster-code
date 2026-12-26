extends RefCounted
class_name MapItemInteraction
## 地图物件交互：原版 `Field_Basic_mKeyPressed` 的 `Object_objHIT` 命中集合（帧 0／5／10／152／
## 166／176）与两种反应。
##
## 语义依据（不是按外观猜）：
## - 帧 152 是 16×8 档宽物件，公共图组 `obj/obj_f_99` 动作 52 是水晶矿；地图 14 的
##   (9,5) 有一处，事件 `evt0019.qst` 的触发 6 区域在 (10,5)，其任务文本是「在矿石前按OK键
##   采矿」。`Object_objHIT` 命中它时英雄播动作 3。
## - 帧 0／5／10 只有第 0 组地图会置 `active_state = 3`；`obj/obj_f_01` 的这三帧是阔叶树／
##   针叶树，事件 `evt0016.qst` 的触发 6 区域旁边就有帧 0／10 的树，任务文本写「敲击树木」。
##   命中时英雄播动作 4。
## - 166 → 167 是原生的换帧（发光石熄灭），不给道具。
## - 176 是宝箱（`Field_Box_Set`，已有独立实现）。
##
## 原版 `Field_Hero_procCurr` 直接按概率抽取奖励，独立于区域调查事件。

enum Kind {
	NONE,
	TREE,
	ORE,
	GLOW,
	CHEST,
}

## Field_Hero_procCurr 的采矿／摇树命中音效。
enum HarvestSound {
	TREE = 126,
	MINE = 127,
}

## 交互物件帧号（`Object_objHIT` 的命中集合）。宝箱另有两帧 176／177，开过之后是 177。
const TREE_FRAMES: Array[int] = [0, 5, 10]
const ORE_FRAME := 152
const GLOW_FRAME_FROM := 166
const GLOW_FRAME_TO := 167
const CHEST_FRAME_CLOSED := 176
const CHEST_FRAME_OPEN := 177

## 宽物件受击后的三段反应帧（`Field_Object_procNext` 把 153..155 收回 152）。
## 原生 `Field_Hero_procCurr` 的 case 3：面向右 → 155，左 → 154，上/下 → 153。
const ORE_REACTION_VERTICAL := 153
const ORE_REACTION_RIGHT := 155
const ORE_REACTION_LEFT := 154

## 树受击后的 6 帧摇摆动画：基础帧 0／5／10 各自对应 1–4／6–9／11–14；
## 原生 case 4 的映射是下=base、上=base+1、左=base+2、右=base+3。
const TREE_REACTION_BASE := {0: 1, 5: 6, 10: 11}

## `Field_Hero_procCurr` 的三组候选索引；组 3 随采矿／摇树使用不同候选。
const ORE_DROPS: Array[int] = [24, 25, 26]
const TREE_DROPS: Array[int] = [27, 28, 29]
const CONSUMABLE_DROPS: Array[int] = [1, 8, 9, 10, 11, 12, 13, 14, 15, 16, 37]
const CASH_ITEM_DROPS: Array[int] = [0, 4, 6]

## 采集节奏与次数上限（对齐原生 `Field_Hero_procCurr` 的 active_state）：
## 一次采集播两遍英雄动作（第一遍计数 0，结束回调重播时计数变 1），
## 命中帧各反应一次、第二遍命中帧才发道具。
## 矿石 `active_state` 从 2 递减，两次后移除；树从 3 递减，两次后仍可摇但只回「什么也没有」。
const HARVEST_SWINGS := 2
const ORE_HARVESTS := 2
const TREE_HARVESTS := 2
## 英雄动作 3 的原生命中帧（`Field_Hero_procCurr:47` 的 `frame_index == 6`）。
## 动作 4 的原生常量写作 0xF（15），但 hero 动作 4 的片段只有 11 帧，15 不可达；
## 这里取与采矿一致的第 6 帧作为动作中段的命中点（未确认原始意图）。
const MINE_HIT_FRAME := 6
const SHAKE_HIT_FRAME := 6


## 物件当前帧 → 交互种类。`tree_group` 是第 0 组地图的判定（原生只在第 0 组给树置
## `active_state = 3`），由调用方按 `map_group` 传入，避免两处各写一份组号常量。
static func kind_of(action: int, tree_group: bool) -> int:
	if action == ORE_FRAME:
		return Kind.ORE
	if action == GLOW_FRAME_FROM:
		return Kind.GLOW
	if action == CHEST_FRAME_CLOSED:
		return Kind.CHEST
	if tree_group and action in TREE_FRAMES:
		return Kind.TREE
	return Kind.NONE


## 英雄朝向（面前那一格的单位向量）→ 采矿反应帧：上下方向用 153，左右按原生映射。
static func reaction_action(facing: Vector2i) -> int:
	if facing.x == 0:
		return ORE_REACTION_VERTICAL
	if facing.x > 0:
		return ORE_REACTION_RIGHT
	return ORE_REACTION_LEFT


## 当前树帧 → 受击摇摆帧（不在 0／5／10 三张基础帧上时返回 0）。
static func tree_reaction_action(action: int, facing: Vector2i) -> int:
	var base := int(TREE_REACTION_BASE.get(action, 0))
	if base == 0:
		return 0
	if facing.x == 0:
		if facing.y > 0:
			return base
		return base + 1
	if facing.x > 0:
		return base + 3
	return base + 2


## Field_Object_procNext：树的受击动作完成后回到同组基础动作。
static func tree_resting_action(action: int) -> int:
	for resting: int in TREE_REACTION_BASE:
		var first: int = TREE_REACTION_BASE[resting]
		if action >= first and action <= first + 3:
			return resting
	return action


static func is_vertical(facing: Vector2i) -> bool:
	return facing.x == 0


## 单个采集点的收获次数上限：矿石与树各一份；其它种类 0（不参与采集）。
static func harvest_limit(kind: int) -> int:
	match kind:
		Kind.ORE:
			return ORE_HARVESTS
		Kind.TREE:
			return TREE_HARVESTS
	return 0


## 采集是否还成立：主角当前动作（原生 `animation_id`）必须还是这场采集请求的那个动作。
## 原生 `Field_Hero_mKeyPressed` 只对动作 10／11 吞按键，方向键无条件 `Object_objANI(hero, 1／2)`：
## 一按方向，走路／奔跑动作就顶掉采集动作，这一遍采集作废（已给的物件反应与道具不回退），
## 松开后能立刻重新采集；遇敌转场与事件位移同样会顶替动作。
## 不判这一条会留下永不结束的采集状态：`FieldRuntime._start_map_harvest` 会一直认为「正在采集」
## 而拒绝之后的每一次采集，直到换图重建物件。
static func harvest_continues(harvest: Dictionary, hero_action: int) -> bool:
	if harvest.is_empty():
		return false
	return int(harvest["action"]) == hero_action


## 一次采集抽签的结果：空手是正常业务结果，类型无效是已原生报告的技术错误。
class GatherDrop extends RefCounted:
	enum Status { EMPTY, ITEM, TECHNICAL_ERROR }
	var status: Status = Status.TECHNICAL_ERROR
	var id: int = 0
	var count: int = 0

	static func empty() -> GatherDrop:
		var drop: GatherDrop = GatherDrop.new()
		drop.status = Status.EMPTY
		return drop

	static func item(item_id: int, quantity: int) -> GatherDrop:
		var drop: GatherDrop = GatherDrop.new()
		drop.status = Status.ITEM
		drop.id = item_id
		drop.count = quantity
		return drop

	static func technical_error(message: String) -> GatherDrop:
		push_error(message)
		return GatherDrop.new()


## 两次百分比抽签依次判定空手和组别；随后按原版顺序抽索引和数量。
static func gather_drop(kind: int, roll: Callable) -> GatherDrop:
	if kind not in [Kind.ORE, Kind.TREE]:
		return GatherDrop.technical_error("采集类型无效：%d" % kind)
	if int(roll.call(100)) > 79:
		return GatherDrop.empty()
	var group_roll: int = int(roll.call(100))
	var group: ItemKind.Kind = ItemKind.Kind.CONSUMABLE
	var candidates: Array[int] = CONSUMABLE_DROPS
	if group_roll <= 76:
		group = ItemKind.Kind.MATERIAL
		candidates = ORE_DROPS
		if kind == Kind.TREE:
			candidates = TREE_DROPS
	elif group_roll > 96:
		group = ItemKind.Kind.CASH_ITEM
		candidates = CASH_ITEM_DROPS
	var index: int = candidates[int(roll.call(candidates.size()))]
	var quantity: int = 1
	if group != ItemKind.Kind.CASH_ITEM:
		var limit: int = 4
		if kind == Kind.TREE:
			limit = 2
		quantity += int(roll.call(limit))
	return GatherDrop.item(ItemKind.id_of(group, index), quantity)
