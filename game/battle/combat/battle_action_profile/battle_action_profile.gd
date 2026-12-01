extends RefCounted

## 「这个物种怎么打」的唯一入口。
##
## 用法：`const BattleActionProfile = preload(".../battle_action_profile.gd")`，不用 `class_name`
## （静态工具类，改文件不需要重新导入工程的全局类缓存）。
##
## 三层数据都在这里汇总，其它文件不再直接读表：
## - `battle-species.tres`（`BattleSpeciesTable`）：本体分段、命中帧、分身、技能码；
## - `battle-poses.tres`（`BattlePoses`）：每帧的本体定位指令（原生 `Battle_Monster_procPosition`）；
## - 原生写死在某个物种函数里的特例（下面的 `skill_is_guard`／`skill_cooldown`）。
##
## 新增一只精灵时：把 ANI 资产放好、`core/gameplay` 加一条物种记录，再让解包仓库的
## `export_battle_species.py`／`export_battle_poses.py` 生成那两张表；本文件与演出层都不用改。
## 只有「原生把行为写死在 `Battle_Monster_00NN_proc*` 里、表里没有」的特例才需要在这里加一条，
## 并在注释里写出处——那也正是将来该由生成器补成数据键的地方。

## 该物种有没有导出过动作分段；没有时整场战斗不开（`battle.support_error()` 的门槛）。
static func has(species_id: int) -> bool:
	return BattleSpeciesTable.has(species_id)


## 该物种攻击／技能的播放分段（按顺序；每段带 `animation`／`hits`／`clones`／`dash`）。
static func segments(species_id: int, skill: bool) -> Array:
	return BattleSpeciesTable.segments(species_id, skill)


## `Battle_Monster_00NN_procSkill` 的返回值：技能附带的状态码（0 表示只结算伤害）。
static func status(species_id: int) -> int:
	return BattleSpeciesTable.status(species_id)


static func skill_code(hit: Dictionary) -> int:
	return BattleSpeciesTable.skill_code(hit)


## 该物种会用到的 ANI 动作号（本体分段 + 分身），供开战时预载与登记帧数。
static func clip_actions(species_id: int) -> Array[int]:
	return BattleSpeciesTable.clip_actions(species_id)


## ANI 动作第 `frame` 帧的定位指令 `(form, code)`，见 `battle_poses.gd` 的文件头。
static func command(identity: String, action: int, frame: int) -> Vector2i:
	return _poses().command(identity, action, frame)


## 原生 `Battle_Monster_0062_procSkill` 写死成防御：物种 62 的「技能」不是攻击，
## 而是给自身写防御槽（`Param_dmg2SKILL(自身, 自身, 0x21, 100)`），所以不进选目标流程。
static func skill_is_guard(species_id: int) -> bool:
	return BattleSpeciesTable.key(species_id) == 62


## 技能结束后的冷却步数（原生 `Battle_Monster_0062_procSkill` 写 2，其余分支写 1）。
static func skill_cooldown(species_id: int) -> int:
	return 2 if BattleSpeciesTable.key(species_id) == 62 else 1


static var _poses_cache: Resource


static func _poses() -> Resource:
	if _poses_cache == null:
		_poses_cache = load("res://game/battle/combat/battle_poses/battle-poses.tres")
	return _poses_cache
