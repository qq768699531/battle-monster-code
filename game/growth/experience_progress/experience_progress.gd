extends RefCounted
## 主角与流派共用的等级经验规则；不负责战斗结果的发放时序。

const MonsterAttribute = preload("res://game/monsters/monster_attribute/monster_attribute.gd")

## `Param_expINIT`：主角／队员阈值为 65 × 等级²；主角每升一级获得 3 点能力点。
const EXPERIENCE_PER_LEVEL := 65
const ABILITY_POINTS_PER_LEVEL := 3


static func hero_threshold(level: int) -> int:
	return EXPERIENCE_PER_LEVEL * level * level


## `Param_expSET` 逐级扣除阈值；99 级封顶并清零余数。
## 系数由调用方指定：主角 65，六格流派按其属性选择 120／130。
static func advance_levels(level: int, remainder: int, factor: int) -> Dictionary:
	var threshold := factor * level * level
	var levels := 0
	while level < MonsterAttribute.LEVEL_MAX and remainder >= threshold:
		remainder -= threshold
		level += 1
		threshold = factor * level * level
		levels += 1
	if level >= MonsterAttribute.LEVEL_MAX:
		remainder = 0
	return {"level": level, "threshold": threshold, "remainder": remainder, "levels": levels}


## `Item_stdAdd:93` 的组 25 伪道具直接为存档中的主角发放经验；
## 每升一级按 `Param_expSET:26-27` 增加能力点。
static func add_hero_experience(parameter: Dictionary, amount: int) -> bool:
	var development: Variant = parameter.get("development")
	if amount <= 0 or not development is Dictionary:
		return false
	var level := int(parameter["level"])
	var remainder := int(development["experience"]) + amount
	var outcome: Dictionary = advance_levels(level, remainder, EXPERIENCE_PER_LEVEL)
	parameter.level = int(outcome["level"])
	development.experience = int(outcome["remainder"])
	var levels := int(outcome["levels"])
	if levels > 0:
		development.points = int(development["points"]) + \
			levels * ABILITY_POINTS_PER_LEVEL
	return levels > 0


## 存档中的玩家流派，未经剧情初始化且缺键时返回 -1。
static func preferred_mastery(progress: Dictionary) -> int:
	var parameter: Variant = progress.get("parameter")
	if not parameter is Dictionary:
		return -1
	return int(parameter.get("preferredMastery", -1))


## `Battle_Win_mRun` → `Param_expSET`：六格属性各自累加经验并判定升级，
## 属性升级不加能力点，满级清零余数；旧存档字段由剧情初始化迁移。
static func add_mastery_experience(development: Dictionary, gains: Array[int],
		preferred_mastery := -1) -> Array[int]:
	var leveled: Array[int] = []
	var points: Array = development["masteryExperience"]
	var levels: Array = development["growth"]
	for index in MonsterAttribute.COUNT:
		# Battle_Win_mRun:142–170 只对本次获得经验的属性调用 Param_expSET。
		if gains[index] <= 0:
			continue
		var remainder := int(points[index]) + gains[index]
		var outcome: Dictionary = advance_levels(int(levels[index]), remainder,
			MonsterAttribute.threshold_factor(preferred_mastery, index))
		remainder = int(outcome["remainder"])
		levels[index] = int(outcome["level"])
		if int(outcome["levels"]) > 0:
			leveled.append(index)
		points[index] = remainder
	development["masteryExperience"] = points
	return leveled
