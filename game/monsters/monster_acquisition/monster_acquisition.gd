extends RefCounted
## 精灵入包、图鉴、获得提示与持有任务清点的统一入口。
## sink 仅供预演或事务暂存提示；正常入包立即推送。

const Book = preload("res://game/collection/book_records/book_records.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const QuestLog = preload("res://game/field/quests/quest_rules/quest_log.gd")
const QuestGoals = preload("res://game/field/quests/quest_rules/quest_goals.gd")
const QuestNotice = preload("res://game/field/quests/quest_notice/quest_notice.gd")


static func obtain(progress: Dictionary, record: Dictionary, catalog: GameplayData,
		sink: Callable = Callable(), grade_override := -1) -> String:
	var species := int(record.get("species", -1))
	var definition: MonsterDefinition = null
	if catalog != null:
		definition = catalog.monster(species)
	if definition == null:
		return "缺少原物种 %d" % species
	if not progress.get("monsters") is Array or \
			progress.monsters.size() >= SaveData.monster_capacity(progress):
		return "怪物背包已满，捕获到的精灵没有入包"
	if progress.has("quests") and not QuestLog.validate(progress["quests"]):
		return "任务槽数据损坏，无法获得精灵"
	progress.monsters.append(record)
	Book.discover_monster(progress, species)
	RewardGrant.announce(effect(record, definition, grade_override), sink)
	if progress.has("quests"):
		var count := QuestGoals.bag_monster_count(progress, species)
		var log := QuestLog.new(progress["quests"])
		for report: Dictionary in log.advance(QuestTable.GOAL_MONSTER, species, count):
			QuestNotice.progress(int(report["quest"]), int(report["count"]), false, sink)
	return ""


static func effect(record: Dictionary, definition: MonsterDefinition,
		grade_override := -1) -> Dictionary:
	var species := int(record["species"])
	var grade := grade_override
	if grade_override < 0:
		grade = int(definition.attribute_entry)
	return {"kind": "monster-obtained", "species": species,
		"grade": grade,
		"nickname": int(record.get("nickname", 0)),
		"attribute": int(definition.attribute_group) - 1}
