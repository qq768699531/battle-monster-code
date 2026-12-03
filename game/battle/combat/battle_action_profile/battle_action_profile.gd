extends RefCounted

## 「这个物种怎么打」的唯一入口。
##
## 用法：`const BattleActionProfile = preload(".../battle_action_profile.gd")`，不用 `class_name`
## （静态工具类，改文件不需要重新导入工程的全局类缓存）。
##
## 三层数据都在这里汇总，其它文件不再直接读表：
## - `battle-species.tres`（`BattleSpeciesTable`）：本体分段、命中帧、分身、技能码；
## - 内容目录配置的物种技能特例（防御与冷却步数）；
## - 逐帧位移（“一帧站在哪”）**不在表里**：它已经烤进精灵自己的场景动画
##   （`BattleMotion:position` 轨道，见 `MonsterAnimation.motion_frames`）。
##
## 新增一只精灵时：把场景（原生手写或转换器生成）放好、`core/gameplay` 加一条物种记录；
## 动作分段仍由解包仓库的 `export_battle_species.py` 生成。本文件与演出层都不用改。
## 原生写在物种函数里、未包含在生成表中的特例由内容目录配置。

static func validate_action_overrides(overrides: Dictionary[int, Dictionary]) -> String:
	for species_id: int in overrides:
		var override: Dictionary = overrides[species_id]
		if species_id < 0 or \
				(override.has("guard") and not override["guard"] is bool) or \
				(override.has("cooldown") and \
				(not override["cooldown"] is int or override["cooldown"] < 1)):
			return "Invalid battle action override: %d" % species_id
		for key: Variant in override:
			if key != "guard" and key != "cooldown":
				return "Invalid battle action override field: %s" % key
	return ""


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


## 防御技能不进攻击目标流程；内容配置对应原生 `Battle_Monster_0062_procSkill` 的防御槽。
static func skill_is_guard(species_id: int) -> bool:
	var override: Dictionary = AssetCatalog.battle_action_overrides.get(
		BattleSpeciesTable.key(species_id), {})
	return bool(override.get("guard", false))


## 普通技能冷却一步；特殊步数由内容配置。
static func skill_cooldown(species_id: int) -> int:
	var override: Dictionary = AssetCatalog.battle_action_overrides.get(
		BattleSpeciesTable.key(species_id), {})
	return int(override.get("cooldown", 1))
