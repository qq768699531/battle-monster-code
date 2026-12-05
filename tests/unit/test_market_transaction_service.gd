extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Client = preload("res://game/field/network/local_service_client/local_service_client.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")


class FixtureStore extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, value: Dictionary) -> int:
		progress = value.duplicate(true)
		return OK


func _next(queue: Array) -> Array:
	for _frame in 600:
		if not queue.is_empty():
			return queue.pop_front()
		await get_tree().process_frame
	return []


func _entry(store: FixtureStore, client: Node, username: String) -> Node:
	var entry := Entry.new()
	entry._save_store = store
	entry._local_service_client = client
	entry._local_service_id = username
	entry._local_service_slot = 0
	entry._authenticated_id = store.progress.networkId
	entry._authenticated_service = client.base_url
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	return entry


func test_service_replays_a_committed_listing_after_lost_reply() -> void:
	if not OS.has_environment("BM_TEST_SERVICE_URL"):
		pending("此集成用例需要独立的临时本地服务")
		return
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.monsters = [{"species": 2, "level": 5, "nativeArguments": [2, 5, 0, 0, 0]}]
	var client := Client.new()
	add_child(client)
	client.base_url = OS.get_environment("BM_TEST_SERVICE_URL")
	var responses: Array = []
	client.response_received.connect(func(operation: String, status: int, payload: Variant) -> void:
		responses.append([operation, status, payload]))
	var username: String = Story.generate_network_id()
	client.connect_save_id(username)
	var response: Array = await _next(responses)
	assert_eq(response.size(), 3, "注册必须在有限帧数内回包")
	if response.size() != 3:
		client.free()
		return
	assert_eq(response[1], 200)
	client.token = response[2].token
	store.progress["networkId"] = response[2].user.island_id
	var entry := _entry(store, client, username)
	entry._begin_local_service_action({"action": "market-create", "slot": 0, "index": 0, "price": 25})
	response = await _next(responses)
	assert_eq(response[0], "market-service-health")
	entry._on_local_service_response(response[0], response[1], response[2])
	response = await _next(responses)
	assert_eq(response[0], "market-create")
	assert_eq(response[1], 201)
	var pending: Dictionary = store.progress[Transaction.KEY]
	entry._on_local_service_response("market-create", 0, {"error": "request_timeout"})
	assert_true(store.progress.has(Transaction.KEY))
	entry.free()
	entry = _entry(store, client, username)
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	response = await _next(responses)
	entry._on_local_service_response(response[0], response[1], response[2])
	response = await _next(responses)
	assert_eq(response[1], 201)
	assert_eq(response[2].transaction_id, pending.id)
	entry._on_local_service_response(response[0], response[1], response[2])
	assert_false(store.progress.has(Transaction.KEY))
	assert_true(store.progress.monsters.is_empty(), "重发不能重复上架或返还精灵")
	response = await _next(responses)
	assert_eq(response[0], "network-time")
	client.request_json("market-mine", HTTPClient.METHOD_GET, "/market/mine")
	response = await _next(responses)
	assert_eq(response[1], 200)
	assert_eq(int(response[2].total), 1, "服务端只生成一条挂单")
	entry.free()
	client.free()
