extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")
const IslandBoxTransaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const IslandBoxRuntime = preload("res://game/prime/network/island_box_transaction_runtime/island_box_transaction_runtime.gd")


class FixtureStore extends RefCounted:
	var progress: Dictionary = {}
	var saves: int = 0
	var deletes: int = 0
	var status: String = "ready"

	func load_slot(_slot: int) -> Dictionary:
		return {"status": status, "error": ERR_FILE_CANT_READ, "progress": progress}

	func save(_slot: int, _progress: Dictionary) -> int:
		saves += 1
		return OK

	func delete_slot(_slot: int) -> int:
		deletes += 1
		return OK


class FixtureEntry extends "res://game/prime/entry/entry.gd":
	pass


class FixtureAudio extends Node:
	func apply_settings(_host: Node, _settings: Dictionary) -> void:
		pass


func _pending() -> Dictionary:
	return {"version": 1, "id": "a".repeat(32), "service_id": "b".repeat(32),
		"username": "player_123", "action": "market-buy", "listing_id": "c".repeat(16),
		"body_json": "{\"expected_price\":25}", "removed_index": -1, "removed_monster": {}}


func test_pending_transaction_blocks_game_and_remote_operations() -> void:
	var entry: FixtureEntry = FixtureEntry.new()
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress["networkId"] = "01123456789"
	store.progress[Transaction.KEY] = _pending()
	entry._save_store = store
	entry._runtime = Prime.new()
	assert_false(entry._start_field(0), "事务未确认时不能进入野外")
	assert_push_error("待确认的市场交易")
	entry._begin_service_action({"action": "upload-save", "slot": 0})
	assert_push_error("待确认的市场交易")
	entry._begin_service_action({"action": "download-save", "slot": 0})
	assert_push_error("待确认的市场交易")
	var audio: FixtureAudio = FixtureAudio.new()
	entry._audio = audio
	entry._runtime.slot_runtime.deletion_pending = true
	entry._apply_effects([{"kind": "save-slot-delete", "slot": 0}])
	assert_push_error("待确认的市场交易")
	assert_eq(store.deletes, 0, "不能删除未完成交易的存档")
	audio.free()
	store.status = "error"
	assert_true(entry._slot_network_blocked(0))
	assert_push_error("无法读取存档")
	entry.free()


func test_download_never_overwrites_or_imports_pending_transaction() -> void:
	var entry: Entry = Entry.new()
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress["networkId"] = "01123456789"
	entry._save_store = store
	entry._service_island_id = "01123456789"
	entry._runtime = Prime.new()
	var downloaded: Dictionary = Story.initial_progress(0, 2)
	downloaded[Transaction.KEY] = _pending()
	entry._pending_service_action = {"slot": 0}
	entry._on_service_response("download-save", 200, {"save": {"data": downloaded}})
	assert_push_error("服务器存档格式无效")
	assert_eq(store.saves, 0, "不可导入其他存档的待确认事务")
	store.progress = Story.initial_progress(0, 2)
	store.progress["networkId"] = "01123456789"
	store.progress[Transaction.KEY] = _pending()
	entry._pending_service_action = {"slot": 0}
	entry._on_service_response("download-save", 200,
		{"save": {"data": Story.initial_progress(0, 2)}})
	assert_push_error("待确认的市场交易")
	assert_eq(store.saves, 0, "回包到达前已产生的待确认事务不能被覆盖")
	store.progress = Story.initial_progress(0, 2)
	store.progress["networkId"] = "01123456789"
	var details: Dictionary = {"id": "a".repeat(32), "service_id": "b".repeat(32), "username": "player",
		"island_id": "01123456789", "map": 97, "day": 10,
		"item": {"id": 1003, "count": 5}, "added": true}
	var island_pending: TransactionPreparation = IslandBoxRuntime.prepare(store.progress,
		store.progress, details)
	assert_eq(island_pending.status, TransactionPreparation.Status.PREPARED)
	entry._on_service_response("download-save", 200,
		{"save": {"data": island_pending.progress}})
	assert_push_error("服务器存档格式无效")
	assert_eq(store.saves, 0, "不可导入其他存档的宝箱待确认事务")
	entry.free()


func test_pending_island_box_blocks_slot_operations() -> void:
	var entry: FixtureEntry = FixtureEntry.new()
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress["networkId"] = "01123456789"
	store.progress[IslandBoxTransaction.KEY] = {}
	entry._save_store = store
	entry._runtime = Prime.new()
	assert_false(entry._start_field(0), "宝箱待确认时不能进入野外")
	assert_push_error("待确认的未知岛宝箱")
	entry._begin_service_action({"action": "upload-save", "slot": 0})
	assert_push_error("待确认的未知岛宝箱")
	entry._begin_service_action({"action": "download-save", "slot": 0})
	assert_push_error("待确认的未知岛宝箱")
	var audio: FixtureAudio = FixtureAudio.new()
	entry._audio = audio
	entry._runtime.slot_runtime.deletion_pending = true
	entry._apply_effects([{"kind": "save-slot-delete", "slot": 0}])
	assert_push_error("待确认的未知岛宝箱")
	assert_eq(store.deletes, 0)
	audio.free()
	entry.free()
