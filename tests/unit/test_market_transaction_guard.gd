extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")


class FixtureStore extends RefCounted:
	var progress: Dictionary = {}
	var saves := 0
	var deletes := 0
	var status := "ready"

	func load_slot(_slot: int) -> Dictionary:
		return {"status": status, "error": ERR_FILE_CANT_READ, "progress": progress}

	func save(_slot: int, _progress: Dictionary) -> int:
		saves += 1
		return OK

	func delete_slot(_slot: int) -> int:
		deletes += 1
		return OK


class FixtureEntry extends "res://game/prime/entry/entry.gd":
	var failure := ""

	func _finish_local_service_error(_code: String, message: String) -> void:
		failure = message


class FixtureAudio extends Node:
	func apply_settings(_host: Node, _settings: Dictionary) -> void:
		pass


func _pending() -> Dictionary:
	return {"version": 1, "id": "a".repeat(32), "service_id": "b".repeat(32),
		"username": "player_123", "action": "market-buy", "listing_id": "c".repeat(16),
		"body_json": "{\"expected_price\":25}", "removed_index": -1, "removed_monster": {}}


func test_pending_transaction_blocks_game_and_remote_operations() -> void:
	var entry := FixtureEntry.new()
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress[Transaction.KEY] = _pending()
	entry._save_store = store
	entry._runtime = Prime.new()
	assert_false(entry._start_field(0), "事务未确认时不能进入野外")
	entry._begin_local_service_action({"action": "upload-save", "slot": 0})
	assert_true(entry.failure.contains("市场交易"), "不能上传未完成交易的存档")
	entry.failure = ""
	entry._begin_local_service_action({"action": "download-save", "slot": 0})
	assert_true(entry.failure.contains("市场交易"), "不能覆盖未完成交易的存档")
	var audio := FixtureAudio.new()
	entry._audio = audio
	entry._runtime.slot_runtime.deletion_pending = true
	entry._apply_effects([{"kind": "save-slot-delete", "slot": 0}])
	assert_push_error("Prime slot deletion failed")
	assert_eq(store.deletes, 0, "不能删除未完成交易的存档")
	audio.free()
	store.status = "error"
	assert_true(entry._market_slot_error(0).contains("无法读取存档"))
	entry.free()


func test_download_never_overwrites_or_imports_pending_transaction() -> void:
	var entry := Entry.new()
	var store := FixtureStore.new()
	entry._save_store = store
	entry._runtime = Prime.new()
	var downloaded: Dictionary = Story.initial_progress(0, 2)
	downloaded[Transaction.KEY] = _pending()
	entry._pending_local_action = {"slot": 0}
	entry._on_local_service_response("download-save", 200, {"save": {"data": downloaded}})
	assert_eq(store.saves, 0, "不可导入其他存档的待确认事务")
	store.progress = Story.initial_progress(0, 2)
	store.progress[Transaction.KEY] = _pending()
	entry._pending_local_action = {"slot": 0}
	entry._on_local_service_response("download-save", 200,
		{"save": {"data": Story.initial_progress(0, 2)}})
	assert_eq(store.saves, 0, "回包到达前已产生的待确认事务不能被覆盖")
	entry.free()
