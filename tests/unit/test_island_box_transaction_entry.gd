extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Transaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const BoxRuntime = preload("res://game/prime/network/island_box_transaction_runtime/island_box_transaction_runtime.gd")


class FixtureStore extends RefCounted:
	var progress: Dictionary
	var save_error := OK
	var saves := 0

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, value: Dictionary) -> int:
		saves += 1
		if save_error != OK:
			return save_error
		progress = value.duplicate(true)
		return OK


class FixtureClient extends Node:
	var token := "token"
	var base_url := "http://127.0.0.1:8765/api/v1"
	var requests: Array = []

	func request_json(operation: String, method: int, path: String, body: Dictionary = {},
			key: String = "", encoded: String = "", service_id: String = "") -> bool:
		requests.append({"operation": operation, "method": method, "path": path, "body": body,
			"key": key, "encoded": encoded, "service_id": service_id})
		return true


class FixtureStory extends RefCounted:
	var progress := {"slot": 0}


class FixtureField extends Node2D:
	var story := FixtureStory.new()
	var focused := true
	var completed := 0

	func set_island_box_pending(value: bool) -> void:
		focused = not value

	func prepare_island_box(saved: Dictionary, _map: int, _tile: Vector2i,
			_interior: bool) -> Dictionary:
		var rewarded := saved.duplicate(true)
		rewarded.inventory["1003"] = 5
		rewarded["openedBoxes"] = [97]
		return {"ok": true, "base": saved, "rewarded": rewarded,
			"item": {"id": 1003, "count": 5}, "added": true}

	func finish_island_box(_map: int, _tile: Vector2i, _item: Dictionary, _added: bool) -> bool:
		completed += 1
		return true


class FixtureEntry extends Entry:
	var returned_to_title := false

	func _return_to_title() -> void:
		returned_to_title = true
		_field = null


func _entry(store: FixtureStore, client: FixtureClient) -> Node:
	store.progress["networkId"] = "01123456789"
	if store.progress.has(Transaction.KEY):
		store.progress[Transaction.KEY].reward_progress["networkId"] = store.progress.networkId
	var entry := FixtureEntry.new()
	entry._save_store = store
	entry._local_service_client = client
	entry._local_service_id = store.progress.networkId
	entry._local_service_slot = 0
	entry._authenticated_id = store.progress.networkId
	entry._authenticated_service = client.base_url
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	return entry


func _prepared() -> Dictionary:
	var base: Dictionary = Story.initial_progress(0, 2)
	var rewarded := base.duplicate(true)
	rewarded.inventory["1003"] = 5
	var details := {"id": "a".repeat(32), "service_id": "b".repeat(32), "username": "01123456789",
		"island_id": "01123456789", "map": 97, "day": 10,
		"item": {"id": 1003, "count": 5}, "added": true}
	return BoxRuntime.prepare(base, rewarded, details).progress


func _health(entry: Node, service := "b".repeat(32)) -> void:
	entry._on_local_service_response("island-box-health", 200,
		{"island_box_transactions": true, "service_id": service})


func test_recovery_replays_exact_request_and_preserves_failed_save() -> void:
	var store := FixtureStore.new()
	store.progress = _prepared()
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var pending: Dictionary = store.progress[Transaction.KEY]
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	assert_eq(client.requests.back().operation, "island-box-health")
	_health(entry, "c".repeat(32))
	assert_true(store.progress.has(Transaction.KEY), "不向其他服务重放")
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	_health(entry)
	assert_eq(client.requests.back().key, pending.id)
	assert_eq(client.requests.back().body, {"map": 97, "day": 10})
	assert_eq(client.requests.back().service_id, pending.service_id)
	entry._on_local_service_response("island-box-transaction", 0, {"error": "timeout"})
	assert_true(store.progress.has(Transaction.KEY), "丢回包不得结算")
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	_health(entry)
	var receipt := {"transaction_id": pending.id, "service_id": pending.service_id,
		"result": {"island_id": pending.island_id, "map": 97, "day": 10, "boxes": 1}}
	store.save_error = ERR_FILE_CANT_WRITE
	entry._on_local_service_response("island-box-transaction", 200, receipt)
	assert_true(store.progress.has(Transaction.KEY), "写盘失败保留事务")
	store.save_error = OK
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	_health(entry)
	entry._on_local_service_response("island-box-transaction", 200, receipt)
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(int(store.progress.inventory["1003"]), 5)
	assert_eq(client.requests.back().operation, "network-time")
	var saves := store.saves
	entry._on_local_service_response("island-box-transaction", 200, receipt)
	assert_eq(store.saves, saves, "重复回包不重复发奖")
	entry.free()
	client.free()


func test_live_claim_persists_before_sending_and_before_awarding() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	entry._on_island_box_requested(97, Vector2i(1, 2), false)
	assert_false(field.focused)
	assert_true(store.progress.has(Transaction.KEY))
	assert_false(store.progress.inventory.has("1003"))
	assert_eq(field.completed, 0)
	var pending: Dictionary = store.progress[Transaction.KEY]
	assert_eq(client.requests.back().key, pending.id)
	assert_eq(client.requests.size(), 1, "开箱只发送一次领取请求，不额外探测")
	assert_eq(client.requests.back().service_id, entry._current_island_service_id)
	var receipt := {"transaction_id": pending.id, "service_id": pending.service_id,
		"result": {"island_id": pending.island_id, "map": 97, "day": 10, "boxes": 1}}
	entry._on_local_service_response("island-box-transaction", 200, receipt)
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(int(store.progress.inventory["1003"]), 5)
	assert_eq(field.completed, 1)
	assert_true(field.focused)
	entry._on_local_service_response("island-box-transaction", 200, receipt)
	assert_eq(field.completed, 1)
	field.free()
	entry.free()
	client.free()


func test_live_unknown_response_preserves_journal_and_leaves_field() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	entry._on_local_service_response("island-box-transaction", 0, {"error": "timeout"})
	assert_true(entry.returned_to_title)
	assert_true(store.progress.has(Transaction.KEY))
	assert_eq(field.completed, 0)
	field.free()
	entry.free()
	client.free()


func test_live_wrong_service_keeps_journal_for_recovery() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	entry._on_local_service_response("island-box-transaction", 409, {"error": "wrong_service"})
	assert_true(entry.returned_to_title)
	assert_true(store.progress.has(Transaction.KEY))
	assert_eq(field.completed, 0)
	field.free()
	entry.free()
	client.free()


func test_live_save_failures_never_award_or_send_an_unlogged_claim() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	store.save_error = ERR_FILE_CANT_WRITE
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	assert_true(field.focused)
	assert_false(store.progress.has(Transaction.KEY))
	assert_true(client.requests.is_empty())
	store.save_error = OK
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	var pending: Dictionary = store.progress[Transaction.KEY]
	store.save_error = ERR_FILE_CANT_WRITE
	entry._on_local_service_response("island-box-transaction", 200,
		{"transaction_id": pending.id, "service_id": pending.service_id,
			"result": {"island_id": pending.island_id, "map": 97, "day": 10, "boxes": 1}})
	assert_true(entry.returned_to_title)
	assert_true(store.progress.has(Transaction.KEY))
	assert_eq(field.completed, 0)
	field.free()
	entry.free()
	client.free()


func test_live_rejection_saves_without_reward_and_returns_to_title() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	var pending: Dictionary = store.progress[Transaction.KEY]
	entry._on_local_service_response("island-box-transaction", 409,
		{"transaction_id": pending.id, "service_id": pending.service_id,
			"result": {"error": "stale_island_day", "message": "day changed"}})
	assert_true(entry.returned_to_title)
	assert_false(store.progress.has(Transaction.KEY))
	assert_false(store.progress.inventory.has("1003"))
	assert_eq(field.completed, 0)
	field.free()
	entry.free()
	client.free()


func test_recovery_rejects_wrong_account_and_settles_recorded_rejection() -> void:
	var store := FixtureStore.new()
	store.progress = _prepared()
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var pending: Dictionary = store.progress[Transaction.KEY]
	store.progress.networkId = "01987654321"
	entry._authenticated_id = store.progress.networkId
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	_health(entry)
	assert_eq(client.requests.back().operation, "island-box-health", "账户不同不发送领取")
	assert_true(store.progress.has(Transaction.KEY))
	store.progress.networkId = "01123456789"
	entry._authenticated_id = store.progress.networkId
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	_health(entry)
	var receipt := {"transaction_id": pending.id, "service_id": pending.service_id,
		"result": {"error": "stale_island_day", "message": "day changed"}}
	entry._on_local_service_response("island-box-transaction", 409, receipt)
	assert_false(store.progress.has(Transaction.KEY))
	assert_false(store.progress.inventory.has("1003"), "日期不匹配时不发奖")
	assert_eq(client.requests.back().operation, "network-time")
	entry.free()
	client.free()
