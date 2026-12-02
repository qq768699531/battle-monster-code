extends "res://engine/data/book_records/book_records.gd"

## 图鉴（原生 `Game_Book_List`／`Game_Book_Monster`／`Game_Book_Skill`）的数据投影与导航规则。
##
## 获得记录与物种编号见基础层 `book_records.gd`；这里保留页面导航及战斗个体投影。
##
## 怪物分 6 类 × 22 条：`Game_Book_Monster_Load` 用 `22 * 类别 + 序号` 取物种，
## 而光标取模 `6 * ((22 + 5) / 6) = 24`，所以每类末两格是 X（`Menu_winDrawIcon16` 帧 2，
## 落在这两格时详情显示空记录 NO.000）。

const Battle = preload("res://game/battle/combat/battle.gd")

const MONSTER_COLUMNS := 6
const MONSTER_ROWS := 2
const MONSTER_CURSOR_SLOTS := 24
const SKILL_ROWS := 4


## 每类只有 22 条真实记录；22／23 是光标能到、但没有物种的 X 格。
static func monster_slot_exists(category: int, cursor: int) -> bool:
	return cursor >= 0 and cursor < MONSTER_SLOTS and \
		monster_id(category, cursor) < MONSTER_CATEGORIES * MONSTER_SLOTS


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


## `Game_Book_Monster_mKeyPressed`：四个方向在 24 格上取模环绕。
static func step_monster_cursor(cursor: int, delta: int) -> int:
	return posmod(cursor + delta, MONSTER_CURSOR_SLOTS)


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
