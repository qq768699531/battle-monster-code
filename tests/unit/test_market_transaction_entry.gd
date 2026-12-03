extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")
const SERVICE := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const USER := "player_test"
const LISTING := "cccccccccccccccc"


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
	var requests: Array = []

	func request_json(operation: String, method: int, path: String, body: Dictionary = {},
			key: String = "", encoded: String = "", service_id: String = "") -> bool:
		requests.append({"operation": operation, "method": method, "path": path,
			"body": body, "key": key, "encoded": encoded, "service_id": service_id})
		return true


class MissingCredentialsEntry extends "res://game/prime/entry/entry.gd":
	var registered := false

	func _load_local_service_credentials(_config: ConfigFile) -> Error:
		return ERR_FILE_NOT_FOUND

	func _register_new_local_account() -> void:
		registered = true


func _monster(species: int) -> Dictionary:
	return {"species": species, "level": 5, "nativeArguments": [species, 5, 0, 0, 0]}


func _entry(store: FixtureStore, client: FixtureClient) -> Node:
	var entry := Entry.new()
	entry._save_store = store
	entry._local_service_client = client
	entry._local_service_credentials = {"username": USER, "password": "unused"}
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	return entry


func _health(entry: Node, service := SERVICE) -> void:
	entry._on_local_service_response("market-service-health", 200,
		{"market_transactions": true, "service_id": service})


func _receipt(pending: Dictionary, result: Dictionary) -> Dictionary:
	return {"transaction_id": pending.id, "service_id": SERVICE, "result": result}


func test_lost_reply_and_failed_save_recover_the_same_transaction() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.monsters = [_monster(1), _monster(2)]
	store.progress.partyOrder = [0]
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	entry._begin_local_service_action({"action": "market-create", "slot": 0, "index": 1, "price": 25})
	assert_eq(client.requests.back().operation, "market-service-health")
	_health(entry)
	assert_eq(client.requests.back().operation, "market-create")
	var pending: Dictionary = store.progress[Transaction.KEY]
	var sent: Dictionary = client.requests.back()
	assert_eq(sent.key, pending.id)
	assert_eq(sent.encoded, pending.body_json)
	assert_eq(store.progress.monsters.size(), 1, "先保存事务再发送")
	entry._on_local_service_response("market-create", 0, {"error": "request_timeout"})
	assert_true(store.progress.has(Transaction.KEY), "不确定回包不能回滚")
	entry.free()

	var resumed := _entry(store, client)
	resumed._begin_local_service_action({"action": "network-time", "slot": 0})
	_health(resumed, "d".repeat(32))
	assert_true(store.progress.has(Transaction.KEY), "错误服务不得接收重放")
	resumed._begin_local_service_action({"action": "network-time", "slot": 0})
	_health(resumed)
	assert_eq(client.requests.back().key, pending.id)
	assert_eq(client.requests.back().encoded, pending.body_json)
	var listing := {"id": LISTING, "status": "active", "seller": USER, "price": 25,
		"monster": _monster(2)}
	store.save_error = ERR_FILE_CANT_WRITE
	resumed._on_local_service_response("market-create", 201, _receipt(pending, {"listing": listing}))
	assert_true(store.progress.has(Transaction.KEY), "结算写盘失败保留事务")
	store.save_error = OK
	resumed._begin_local_service_action({"action": "network-time", "slot": 0})
	_health(resumed)
	resumed._on_local_service_response("market-create", 201, _receipt(pending, {"listing": listing}))
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(store.progress.monsters.size(), 1)
	var saves := store.saves
	resumed._on_local_service_response("market-create", 201, _receipt(pending, {"listing": listing}))
	assert_eq(store.saves, saves, "重复回包不能重复结算")
	assert_eq(client.requests.back().operation, "network-time")
	resumed.free()
	client.free()


func test_failed_initial_save_never_sends_market_request() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.monsters = [_monster(1)]
	store.save_error = ERR_FILE_CANT_WRITE
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	entry._begin_local_service_action({"action": "market-create", "slot": 0, "index": 0, "price": 25})
	_health(entry)
	assert_eq(client.requests.size(), 1, "事务不能持久化时不发送交易")
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(store.progress.monsters.size(), 1)
	entry.free()
	client.free()


func test_recovery_does_not_replace_missing_account() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress[Transaction.KEY] = {"version": 1, "id": "b".repeat(32),
		"service_id": SERVICE, "username": USER, "action": "market-buy", "listing_id": LISTING,
		"body_json": "{\"expected_price\":25}", "removed_index": -1, "removed_monster": {}}
	var client := FixtureClient.new()
	client.token = ""
	var entry := MissingCredentialsEntry.new()
	entry._save_store = store
	entry._local_service_client = client
	entry._runtime = Prime.new()
	entry._pending_local_action = {"action": "market-buy", "slot": 0}
	entry._market_recovering = true
	entry._begin_local_service_auth()
	assert_false(entry.registered)
	assert_true(store.progress.has(Transaction.KEY))
	assert_true(client.requests.is_empty())
	entry.free()
	client.free()


func test_buy_cancel_and_collect_save_only_verified_results() -> void:
	for action in ["market-buy", "market-cancel", "market-collect"]:
		var store := FixtureStore.new()
		store.progress = Story.initial_progress(0, 2)
		store.progress.parameter.moneyBalance = 100
		var client := FixtureClient.new()
		var entry := _entry(store, client)
		entry._begin_local_service_action({"action": action, "slot": 0, "id": LISTING, "price": 25})
		_health(entry)
		var pending: Dictionary = store.progress[Transaction.KEY]
		assert_eq(client.requests.back().key, pending.id)
		var listing := {"id": LISTING, "status": "sold", "seller": USER, "buyer": USER,
			"price": 25, "monster": _monster(2), "collected": true}
		if action == "market-cancel":
			listing.status = "cancelled"
		entry._on_local_service_response(action, 200, _receipt(pending, {"listing": listing}))
		assert_false(store.progress.has(Transaction.KEY))
		if action == "market-buy":
			assert_eq(Story.money_of(store.progress), 75)
			assert_eq(store.progress.monsters.size(), 1)
		elif action == "market-cancel":
			assert_eq(store.progress.monsters.size(), 1)
		else:
			assert_eq(Story.money_of(store.progress), 125)
		entry.free()
		client.free()
