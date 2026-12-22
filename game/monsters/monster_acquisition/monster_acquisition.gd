extends RefCounted
## 精灵入包、图鉴、获得提示与持有任务清点的统一入口。
## sink 仅供预演或事务暂存提示；正常入包立即推送。

const Book = preload("res://game/collection/book_records/book_records.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const QuestLog = preload("res://game/field/quests/quest_rules/quest_log.gd")
const QuestGoals = preload("res://game/field/quests/quest_rules/quest_goals.gd")
const QuestNotice = preload("res://game/field/quests/quest_notice/quest_notice.gd")


## 入包结果：`BAG_FULL` 是原生 `Ball_stdAdd` 满包返回空指针的正常业务拒绝；
## `INVALID_DATA` 是物种定义、存档或任务槽损坏，已在 `check` 处原生报错。
enum Outcome { OBTAINED, BAG_FULL, INVALID_DATA }


## Ball_bagFindEmpty:19–123。显式槽表仅含已开放的格，空字典表示空格。
## 正常存档沿用紧凑数组，新增精灵仍走 obtain 的图鉴、任务和提示流程。
static func first_empty_slot(rows: Array) -> int:
	for index in rows.size():
		if rows[index] is Dictionary and rows[index].is_empty():
			return index
	return -1


## Ball_stdAdd:11–15、121–128 的不排序转移，只有成功后才清空来源。
static func transfer_to_slots(rows: Array, source: Variant) -> int:
	if not source is Dictionary or not source.get("species") is int or source.species < 0:
		return -1
	for row: Variant in rows:
		if is_same(row, source):
			return -1
	var index := first_empty_slot(rows)
	if index >= 0:
		rows[index] = source.duplicate(true)
		source.clear()
	return index


## 不改存档的入包前检查；调用方可在产生其他副作用前先确认能入包。
static func check(progress: Dictionary, record: Dictionary, catalog: GameplayData) -> Outcome:
	if not record.get("species") is int:
		push_error("入包精灵缺少整数物种：%s" % record)
		return Outcome.INVALID_DATA
	var species: int = record["species"]
	if catalog == null or catalog.monster(species) == null:
		push_error("入包精灵缺少物种定义：%d" % species)
		return Outcome.INVALID_DATA
	if not progress.get("monsters") is Array:
		push_error("存档缺少 monsters，无法入包")
		return Outcome.INVALID_DATA
	var capacity: int = SaveData.monster_capacity(progress)
	if capacity <= 0:
		return Outcome.INVALID_DATA
	if progress.has("quests") and not QuestLog.validate(progress["quests"]):
		push_error("任务槽数据损坏，无法获得精灵")
		return Outcome.INVALID_DATA
	var monsters: Array = progress["monsters"]
	if monsters.size() >= capacity:
		return Outcome.BAG_FULL
	return Outcome.OBTAINED


static func obtain(progress: Dictionary, record: Dictionary, catalog: GameplayData,
		sink: Callable = Callable(), grade_override: int = -1) -> Outcome:
	var outcome: Outcome = check(progress, record, catalog)
	if outcome != Outcome.OBTAINED:
		return outcome
	var species: int = record["species"]
	var definition: MonsterDefinition = catalog.monster(species)
	var monsters: Array = progress["monsters"]
	monsters.append(record)
	Book.discover_monster(progress, species)
	RewardGrant.announce(effect(record, definition, grade_override), sink)
	if progress.has("quests"):
		var count: int = QuestGoals.bag_monster_count(progress, species)
		var log: QuestLog = QuestLog.new(progress["quests"])
		for report: Dictionary in log.advance(QuestTable.GOAL_MONSTER, species, count):
			QuestNotice.progress(int(report["quest"]), int(report["count"]), false, sink)
	return Outcome.OBTAINED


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
