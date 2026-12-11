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
