extends "res://tests/unit/gut_case.gd"

const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")


class InterruptedStore extends "res://engine/data/save_store/save_store.gd":
	func _commit_save(_pending: String, path: String) -> int:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return ERR_FILE_CANT_WRITE


func test_pending_transaction_survives_save_and_invalid_records_are_rejected() -> void:
	var folder := "user://market-transaction-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(folder), OK)
	var store := SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var progress: Dictionary = Story.initial_progress(0, 2)
	assert_true(Story.validate_progress(progress, 0), "旧存档无需事务字段")
	var record := {"species": 7}
	var transaction := {
		"version": 1, "id": "a".repeat(32), "service_id": "b".repeat(32),
		"username": "player_123", "action": "market-create", "listing_id": "",
		"body_json": JSON.stringify({"monster": record, "price": 25}),
		"removed_index": 3, "removed_monster": record,
	}
	progress[Transaction.KEY] = transaction
	assert_eq(store.save(0, progress), OK)
	var loaded: Dictionary = store.load_slot(0)
	assert_eq(loaded.status, "ready")
	assert_eq(loaded.progress[Transaction.KEY], transaction)
	transaction["removed_monster"] = {"species": 8}
	assert_false(Story.validate_progress(progress, 0), "回滚精灵必须与请求中的精灵一致")
	transaction["removed_monster"] = record
	transaction["id"] = "broken"
	assert_false(Story.validate_progress(progress, 0), "损坏的事务不能被当成普通存档")
	assert_eq(store.save(0, progress), ERR_INVALID_DATA)
	assert_eq(store.load_slot(0).progress[Transaction.KEY].id, "a".repeat(32))
	DirAccess.remove_absolute(store.slot_path(0))
	DirAccess.remove_absolute(folder)


func test_other_transaction_requires_exact_request_identity() -> void:
	var pending := {
		"version": 1, "id": "a".repeat(32), "service_id": "b".repeat(32),
		"username": "player_123", "action": "market-buy", "listing_id": "c".repeat(16),
		"body_json": "{\"expected_price\":25}", "removed_index": -1, "removed_monster": {},
	}
	assert_true(Transaction.valid(pending))
	pending.listing_id = ""
	assert_false(Transaction.valid(pending))


func test_interrupted_settlement_preserves_pending_transaction_for_replay() -> void:
	var folder := "user://market-recovery-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(folder), OK)
	var store := SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var progress: Dictionary = Story.initial_progress(0, 0)
	var pending := {
		"version": 1, "id": "a".repeat(32), "service_id": "b".repeat(32),
		"username": "player_123", "action": "market-buy", "listing_id": "c".repeat(16),
		"body_json": "{\"expected_price\":25}", "removed_index": -1, "removed_monster": {},
	}
	progress[Transaction.KEY] = pending
	assert_eq(store.save(0, progress), OK)
	var interrupted := InterruptedStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var settled := progress.duplicate(true)
	settled.erase(Transaction.KEY)
	assert_eq(interrupted.save(0, settled), ERR_FILE_CANT_WRITE)
	var restarted := SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var recovered: Dictionary = restarted.load_slot(0)
	assert_true(recovered.recovered_from_backup)
	assert_eq(recovered.progress[Transaction.KEY], pending)
	assert_eq(restarted.delete_slot(0), OK)
	assert_eq(DirAccess.remove_absolute(folder), OK)
