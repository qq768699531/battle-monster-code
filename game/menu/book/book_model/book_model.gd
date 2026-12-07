extends "res://game/collection/book_records/book_records.gd"

## 图鉴（原生 `Game_Book_List`／`Game_Book_Monster`／`Game_Book_Skill`）的数据投影与导航规则。
##
## 获得记录与物种编号见共享图鉴记录模块；这里保留页面导航及战斗个体投影。
##
## 原版怪物分 6 类 × 22 条；保留原版位置，新增物种按属性追加。
## 光标按每类实际条目数向上取整到 6 的倍数，尾部空格显示空记录。

const Battle = preload("res://game/battle/combat/battle.gd")

const MONSTER_COLUMNS := 6
const MONSTER_ROWS := 2
const MONSTER_CURSOR_SLOTS := 24
const SKILL_ROWS := 4


## 每类只有 22 条真实记录；22／23 是光标能到、但没有物种的 X 格。
static func monster_slot_exists(category: int, cursor: int) -> bool:
	return cursor >= 0 and cursor < MONSTER_SLOTS and \
		monster_id(category, cursor) < MONSTER_CATEGORIES * MONSTER_SLOTS


## 原版位置保持不变；显式登记的新增物种按属性追加，未登记的旧位置保留空格。
static func category_species(catalog: GameplayData, category: int) -> Array[int]:
	var result: Array[int] = []
	result.resize(MONSTER_SLOTS)
	result.fill(-1)
	var additional: Array[int] = []
	for record: MonsterDefinition in catalog.monsters:
		if record.attribute_group != category + 1:
			continue
		if record.id >= 0 and record.id < MONSTER_TOTAL:
			if record.id / MONSTER_SLOTS == category:
				result[record.id % MONSTER_SLOTS] = record.id
		elif record.id >= MONSTER_TOTAL:
			additional.append(record.id)
	additional.sort()
	result.append_array(additional)
	return result


## `JC_knlSTART`：把光标所在行保持进可见窗口，返回新的滚动起点。
static func scroll_start(scroll: int, cursor: int, rows: int) -> int:
	var row := cursor / MONSTER_COLUMNS
	var top := mini(row, scroll / MONSTER_COLUMNS)
	var bottom := row + 1 - rows
	return MONSTER_COLUMNS * maxi(bottom, top)


static func monster_scroll(cursor: int, scroll: int) -> int:
	return scroll_start(scroll, cursor, MONSTER_ROWS)


static func skill_scroll(cursor: int, scroll: int) -> int:
	return scroll_start(scroll, cursor, SKILL_ROWS)


## 原版每类 22 条时在 24 格上环绕，新增条目后扩展到完整行。
static func step_monster_cursor(cursor: int, delta: int, count: int = MONSTER_SLOTS) -> int:
	return posmod(cursor + delta, skill_cursor_slots(count))


## `Game_Book_Skill_mKeyPressed`：格数是 `Item_passiveCount()` 上取整到 6 的倍数。
static func skill_cursor_slots(count: int) -> int:
	return MONSTER_COLUMNS * maxi(1, (maxi(count, 1) + MONSTER_COLUMNS - 1) / MONSTER_COLUMNS)


static func step_skill_cursor(cursor: int, delta: int, count: int) -> int:
	return posmod(cursor + delta, skill_cursor_slots(count))


## 原生 `Ball_stdSet(..., r2_0: 1, r3_0: 0, ...)`：图鉴里每只怪物都按 1 级、无成长、
## 无觉醒、无被动与装备的原始个体展示，所以数值来自同一个 `make_ball`。
static func native_ball(catalog: GameplayData, species: int) -> Dictionary:
	if catalog == null or catalog.monster(species) == null:
		return {}
	return Battle.make_ball(catalog, [species, 1, 0, 0, 0, 0, 0, 0, -1, 0], 0)
