extends "res://tests/unit/gut_case.gd"

const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const BookRecords = preload("res://game/collection/book_records/book_records.gd")


func test_obtain_uses_the_complete_species_id() -> void:
	var catalog := GameplayData.new()
	var original := MonsterDefinition.new()
	original.id = 1
	original.attribute_entry = 1
	var added := MonsterDefinition.new()
	added.id = 1001
	added.attribute_entry = 7
	catalog.monsters = [original, added]
	var progress := {"monsters": [], "monsterCapacity": 2}
	var effects: Array = []
	var sink := func(_kind: String, effect: Dictionary) -> void: effects.append(effect)
	var record := {"species": 1001, "nativeArguments": [1001, 1, 0, -1, 0]}
	assert_eq(MonsterAcquisition.obtain(progress, record, catalog, sink),
		MonsterAcquisition.Outcome.OBTAINED)
	assert_eq(effects[0].grade, 7)
	assert_eq(progress.book.monsters, [1001])


func test_missing_species_is_invalid_data_without_mutation() -> void:
	var catalog: GameplayData = GameplayData.new()
	var progress: Dictionary = {"monsters": [], "monsterCapacity": 2}
	var record: Dictionary = {"species": 77, "nativeArguments": [77, 1, 0, -1, 0]}
	var sink: Callable = func(_kind: String, _effect: Dictionary) -> void: pass
	assert_eq(MonsterAcquisition.obtain(progress, record, catalog, sink),
		MonsterAcquisition.Outcome.INVALID_DATA)
	assert_push_error("入包精灵缺少物种定义")
	assert_eq(progress.monsters, [])


func test_full_bag_is_business_rejection() -> void:
	var catalog: GameplayData = GameplayData.new()
	var definition: MonsterDefinition = MonsterDefinition.new()
	definition.id = 1
	catalog.monsters = [definition]
	var held: Dictionary = {"species": 1, "nativeArguments": [1, 1, 0, -1, 0]}
	var progress: Dictionary = {"monsters": [held], "monsterCapacity": 1}
	var record: Dictionary = {"species": 1, "nativeArguments": [1, 1, 0, -1, 0]}
	assert_eq(MonsterAcquisition.check(progress, record, catalog),
		MonsterAcquisition.Outcome.BAG_FULL)
	assert_eq(progress.monsters.size(), 1)


func test_high_species_id_survives_save_validation() -> void:
	var progress := Story.initial_progress(0)
	progress.monsters.append({"species": 100001, "level": 1,
		"nativeArguments": [100001, 1, 1, -1, 0]})
	assert_true(BookRecords.discover_monster(progress, 100001))
	assert_true(Story.validate_progress(progress, 0))
	var restored: Dictionary = Story.normalize_integer_types(JSON.parse_string(JSON.stringify(progress)))
	assert_true(Story.validate_progress(restored, 0))
	assert_eq(BookRecords.records(restored).monsters, [100001])


func test_m035_m036_reject_without_mutating_source_or_book() -> void:
	var catalog := AssetCatalog.load_gameplay_catalog()
	var progress := {"monsters": [{"species": 1}], "monsterCapacity": 1}
	var source := {"species": 49, "nativeArguments": [49, 1, 0, -1, 0]}
	var before := source.duplicate(true)
	assert_eq(MonsterAcquisition.obtain(progress, source, catalog), MonsterAcquisition.Outcome.BAG_FULL)
	assert_eq(source, before)
	progress.monsters.clear()
	assert_eq(MonsterAcquisition.obtain(progress, {}, catalog), MonsterAcquisition.Outcome.INVALID_DATA)
	assert_push_error("入包精灵缺少整数物种")
	assert_eq(progress.monsters, [])
	assert_false(BookRecords.is_discovered(progress, "monsters", 49))


func test_m039_awakened_species_shares_book_entry() -> void:
	var catalog := AssetCatalog.load_gameplay_catalog()
	var progress := {"monsters": [], "monsterCapacity": 2}
	for awakened in [0, 1]:
		var source := {"species": 49, "nativeArguments": [49, 1, awakened, -1, 0]}
		assert_eq(MonsterAcquisition.obtain(progress, source, catalog, func(_kind, _effect): pass),
			MonsterAcquisition.Outcome.OBTAINED)
		assert_eq(progress.book.monsters, [49])
	assert_eq(progress.monsters.size(), 2)


func test_m040_m041_book_records_are_independent() -> void:
	var progress := {}
	for id in [7,8,8]:
		BookRecords.discover_monster(progress, id)
	for id in [4007,4008,4007]:
		BookRecords.discover_item(progress, id)
	var records := BookRecords.records(progress)
	assert_eq(records.monsters, [7,8])
	assert_eq(records.skills, [7,8])
	records.monsters.erase(7)
	records.skills.erase(8)
	assert_true(BookRecords.set_records(progress, records))
	assert_eq(BookRecords.records(progress), {"monsters": [8], "skills": [7]})


func test_m038_quest_counts_successful_transfers_only() -> void:
	var progress := Story.initial_progress(0, 0)
	progress.monsterCapacity = 1
	progress.quests.slots[QuestLog.SLOT_FIRST_NORMAL] = {
		"marker": QuestLog.CONTEXT_NPC, "npc": 1, "quest": 1,
		"goal_kind": QuestTable.GOAL_MONSTER, "goal_target": 49, "goal_count": 3, "progress": 0}
	var source := {"species": 49, "nativeArguments": [49, 1, 0, -1, 0]}
	var notices := []
	var sink := func(kind, effect): notices.append([kind, effect.get("count", 0)])
	var catalog := AssetCatalog.load_gameplay_catalog()
	assert_eq(MonsterAcquisition.obtain(progress, source, catalog, sink), MonsterAcquisition.Outcome.OBTAINED)
	assert_eq(notices.count(["quest-progress", 1]), 1)
	notices.clear()
	assert_eq(MonsterAcquisition.obtain(progress, source, catalog, sink), MonsterAcquisition.Outcome.BAG_FULL)
	assert_eq(progress.monsters.size(), 1)
	assert_eq(notices, [])


func test_m147_m148_count_held_monsters() -> void:
	var data := preload("res://game/save/save_data/save_data.gd")
	for v in [[9,3], [20,0], [20,20]]:
		var progress := {"monsterCapacity": v[0], "monsters": []}
		for i in v[1]:
			progress.monsters.append({"species":49, "nativeArguments":[49,1,0,-1,0]})
		assert_eq(data.monster_count(progress), v[1])


func test_m033_m034_next_free_compact_slot() -> void:
	var catalog := AssetCatalog.load_gameplay_catalog()
	for occupied in [0,2,4]:
		var progress := {"monsters": [], "monsterCapacity": 4}
		for i in occupied:
			progress.monsters.append({"species":49, "nickname": i, "nativeArguments":[49,1,0,-1,0]})
		var source := {"species":49, "nickname": 5, "nativeArguments":[49,1,0,-1,0]}
		var result := MonsterAcquisition.obtain(progress, source, catalog, func(_kind, _effect): pass)
		assert_eq(result, MonsterAcquisition.Outcome.BAG_FULL if occupied == 4 else MonsterAcquisition.Outcome.OBTAINED)
		assert_eq(progress.monsters.find(source), -1 if occupied == 4 else occupied)
		for i in occupied:
			assert_eq(progress.monsters[i].nickname, i)


func test_m033_m034_transfer_to_first_empty_monster_slot() -> void:
	var first := {"species":1, "nickname":1}
	var third := {"species":3, "nickname":3}
	var rows := [{}, first, {}, third]
	assert_eq(MonsterAcquisition.first_empty_slot(rows), 0)
	assert_eq(MonsterAcquisition.first_empty_slot([first, third, {}, {}]), 2)
	assert_eq(MonsterAcquisition.first_empty_slot([first, third, first, third]), -1)
	rows = [first, {}, third, {}]
	var source := {"species":2, "nickname":2, "passiveSlots":[[1,2]]}
	var expected := source.duplicate(true)
	assert_eq(MonsterAcquisition.transfer_to_slots(rows, source), 1)
	assert_eq(rows, [first, expected, third, {}])
	assert_true(source.is_empty())
	assert_eq(MonsterAcquisition.transfer_to_slots(rows, first), -1)
	assert_eq(rows, [first, expected, third, {}])


func test_m035_m036_transfer_rejects_empty_or_full() -> void:
	var source := {"species":49}
	var rows := [{"species":1}]
	assert_eq(MonsterAcquisition.transfer_to_slots(rows, source), -1)
	assert_eq(source, {"species":49})
	assert_eq(rows, [{"species":1}])
	for empty in [null, {}, {"species":-1}]:
		var available := [{}]
		assert_eq(MonsterAcquisition.transfer_to_slots(available, empty), -1)
		assert_eq(available, [{}])
