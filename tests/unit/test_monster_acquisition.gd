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
	assert_eq(MonsterAcquisition.obtain(progress, record, catalog, sink), "")
	assert_eq(effects[0].grade, 7)
	assert_eq(progress.book.monsters, [1001])


func test_high_species_id_survives_save_validation() -> void:
	var progress := Story.initial_progress(0)
	progress.monsters.append({"species": 100001, "level": 1,
		"nativeArguments": [100001, 1, 1, -1, 0]})
	assert_true(BookRecords.discover_monster(progress, 100001))
	assert_true(Story.validate_progress(progress, 0))
	var restored: Dictionary = Story.normalize_integer_types(JSON.parse_string(JSON.stringify(progress)))
	assert_true(Story.validate_progress(restored, 0))
	assert_eq(BookRecords.records(restored).monsters, [100001])
