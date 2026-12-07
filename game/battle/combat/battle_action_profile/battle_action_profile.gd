extends RefCounted

## 「这个物种怎么打」的唯一入口。
##
## 用法：`const BattleActionProfile = preload(".../battle_action_profile.gd")`，不用 `class_name`
## （静态工具类，改文件不需要重新导入工程的全局类缓存）。
##
## 两类数据在这里汇总，其它文件不再直接读表：
## - `battle-species.tres` 与物种定义的 `battle_profile`：动作分段、命中帧、分身及技能配置；
## - 逐帧位移（“一帧站在哪”）**不在表里**：它已经烤进精灵自己的场景动画
##   （`BattleMotion:position` 轨道，见 `MonsterAnimation.motion_frames`）。
##
## 新增一只精灵时：把场景（原生手写或转换器生成）放好、`core/gameplay` 加一条物种记录；
## 原版动作分段由解包仓库生成；新增物种可在自己的定义中写 `battle_profile`。
## 该物种有没有导出过动作分段；没有时整场战斗不开（`battle.support_error()` 的门槛）。
static func has(species_id: int) -> bool:
	return BattleSpeciesTable.has(species_id)


## 该物种攻击／技能的播放分段（按顺序；每段带 `animation`／`hits`／`clones`／`dash`）。
static func segments(species_id: int, skill: bool, awakened := false) -> Array:
	return BattleSpeciesTable.segments(species_id, skill, awakened)


static func draw_frames(species_id: int, action: int, frame: int, awakened := false) -> Array:
	return BattleSpeciesTable.draw_frames(species_id, action, frame, awakened)


static func draw_animation_frames(species_id: int, action: int, awakened := false) -> Dictionary:
	return BattleSpeciesTable.draw_animation_frames(species_id, action, awakened)


## `Battle_Monster_00NN_procSkill` 的返回值：技能附带的状态码（0 表示只结算伤害）。
static func status(species_id: int, awakened := false) -> int:
	return BattleSpeciesTable.status(species_id, awakened)


static func skill_code(hit: Dictionary) -> int:
	return BattleSpeciesTable.skill_code(hit)


## 该物种会用到的 ANI 动作号（本体分段 + 分身），供开战时预载与登记帧数。
static func clip_actions(species_id: int, awakened := false) -> Array[int]:
	return BattleSpeciesTable.clip_actions(species_id, awakened)


## 原生 `Battle_Monster_procTarget`：低位是目标阵营，0x20／0x40 为单体／全体。
static func skill_target_flags(species_id: int, awakened := false) -> int:
	return BattleSpeciesTable.skill_target_flags(species_id, awakened)
