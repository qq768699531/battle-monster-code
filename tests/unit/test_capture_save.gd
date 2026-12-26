extends "res://tests/unit/gut_case.gd"

const Battle = preload("res://game/battle/combat/battle.gd")
const Field = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Driver = preload("res://game/field/runtime/story_battle/story_battle.gd")
const World = preload("res://game/field/world_resources/world_resources.gd")


class MemorySlot extends RefCounted:
	var saved := Story.initial_progress(0, 2)
	var actions := []
	var read_error := false

	func load_slot(_slot: int) -> Dictionary:
		if read_error:
			return {"status": "error", "error": ERR_FILE_CORRUPT}
		return {"status": "ready", "progress": saved.duplicate(true)}

	func save(slot: int, snapshot: Dictionary) -> int:
		actions.append("save")
		if slot != 0 or not Story.validate_progress(snapshot, slot):
			return ERR_INVALID_DATA
		saved = snapshot.duplicate(true)
		return OK


func _capture(store: MemorySlot, item_id: int, success: bool, island := false, visiting := false) -> void:
	var world := World.new()
	assert_true(world.initialize(AssetCatalog))
	var field := Field.new()
	field._store = store
	field._visiting_island = visiting
	field.story = Story.new(world, store.saved, Driver)
	var story := field.story
	story.notice_sink = func(_kind: String, _effect: Dictionary): pass
	story.progress.inventory[str(item_id)] = 2
	story.progress.eventId = 7
	if island:
		Story.place_hero(story.progress, 109, Vector2i(15, 13))
		story.progress.openedBoxes = [109]
		story.progress.questProgress = 9
	var enemy := Battle.make_ball(world.load_gameplay(), [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	enemy.grade = 0 if success and item_id != 7030 else 5
	var random := func(limit: int) -> int:
		if limit == 1000:
			store.actions.append("catch")
			return 0 if success and item_id != 7030 else 999
		if limit == 100 and store.actions.has("catch"):
			store.actions.append("escape")
		return limit - 1
	var battle := Battle.new([enemy, {}, {}], [enemy.duplicate(true), {}, {}], random)
	battle.actor = 3
	battle.allow_flee = true
	battle.hero_level = 10
	story.combat = battle
	battle.capture_save_requested.connect(field._save_special_capture)
	var outcome := battle.capture({"id": item_id, "type": item_id / 1000, "index": item_id % 1000},
		0, story.consume_item)
	assert_eq(outcome.caught, success)
	if success:
		assert_false(store.actions.has("save"))
		field._battle_capture_monster(outcome.record)
	assert_eq(story.progress.inventory[str(item_id)], 1)
	story.dispose()
	field.free()


## C079 · Battle_Capture_Action_IsCapture:99–128，Battle_Capture_Action_mRun:117–119。
func test_special_capture_failure_saves_before_escape() -> void:
	for id in [7006, 7007, 5000, 5001]:
		var store := MemorySlot.new()
		_capture(store, id, false)
		if id in [7006, 7007]:
			assert_eq(store.actions, ["catch", "save", "escape"])
			assert_eq(store.saved.inventory.get(str(id), 0), 1)
		else:
			assert_eq(store.actions, ["catch", "escape"])


func test_special_capture_success_saves_after_grant() -> void:
	for id in [7006, 7007, 7030, 5000]:
		var store := MemorySlot.new()
		var count: int = store.saved.monsters.size()
		_capture(store, id, true)
		if id == 5000:
			assert_eq(store.actions, ["catch"])
		else:
			assert_eq(store.actions, ["catch", "save"])
			assert_eq(store.saved.inventory.get(str(id), 0), 1)
			assert_eq(store.saved.monsters.size(), count + 1)


func test_special_capture_island_context() -> void:
	for visiting in [true, false]:
		var store := MemorySlot.new()
		Story.place_hero(store.saved, 38, Vector2i(7, 9))
		store.saved.openedBoxes = [38]
		store.saved.questProgress = 2
		_capture(store, 7006, false, true, visiting)
		assert_eq(store.saved.mapId, 38)
		assert_eq(store.saved.openedBoxes, [38] if visiting else [109])
		assert_eq(store.saved.questProgress, 2 if visiting else 9)
		assert_eq(store.saved.inventory.get("7006", 0), 1)


func test_special_capture_corrupt_home_is_not_overwritten() -> void:
	var store := MemorySlot.new()
	var previous := store.saved.duplicate(true)
	store.read_error = true
	_capture(store, 7007, false, true, true)
	assert_push_error("特殊球自动存档失败")
	assert_eq(store.actions, ["catch", "escape"])
	assert_eq(store.saved, previous)
