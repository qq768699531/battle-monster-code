extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Client = preload("res://game/field/network/service_client/service_client.gd")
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
	entry.services.client = client
	entry.services.account_id = username
	entry.services.authenticated_slot = 0
	entry.services.authenticated_id = store.progress.networkId
	entry.services.authenticated_service = client.base_url
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	return entry


func test_service_deduplicates_identical_listing_requests() -> void:
	if not OS.has_environment("BM_TEST_SERVICE_URL"):
		pending("此集成用例需要独立的临时服务")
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
	entry._begin_service_action({"action": "market-create", "slot": 0, "index": 0, "price": 25})
	response = await _next(responses)
	assert_eq(response[0], "market-service-health")
	entry.services.receive(response[0], response[1], response[2])
	response = await _next(responses)
	assert_eq(response[0], "market-create")
	assert_eq(response[1], 201)
	var pending: Dictionary = store.progress[Transaction.KEY]
	entry.services.receive(response[0], response[1], response[2])
	assert_false(store.progress.has(Transaction.KEY))
	assert_true(store.progress.monsters.is_empty())
	# 单独验证服务端幂等性。客户端不会在超时后自动重发。
	client.request_json("market-create", HTTPClient.METHOD_POST, "/market", {}, pending.id,
		pending.body_json, pending.service_id)
	response = await _next(responses)
	assert_eq(response.size(), 3)
	if response.size() != 3:
		entry.free()
		client.free()
		return
	assert_eq(response[1], 201)
	assert_eq(response[2].transaction_id, pending.id)
	client.request_json("market-mine", HTTPClient.METHOD_GET, "/market/mine")
	response = await _next(responses)
	assert_eq(response[1], 200)
	assert_eq(int(response[2].total), 1, "服务端只生成一条挂单")
	entry.free()
	client.free()


## 本机只答健康检查，接受交易后保持连接静默。让 HTTPRequest 和看门狗实际竞争，
## 真实网络层只允许一次终态；重建入口不能把未确认的挂单当作一笔新交易。
func test_market_timeout_keeps_journal_without_replay() -> void:
	var server := TCPServer.new()
	assert_eq(server.listen(0, "127.0.0.1"), OK)
	if not server.is_listening():
		return
	var client := Client.new()
	add_child_autofree(client)
	client.base_url = "http://127.0.0.1:%d" % server.get_local_port()
	client.token = "test"
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.networkId = Story.generate_network_id()
	store.progress.monsters = [{"species": 2, "level": 5, "nativeArguments": [2, 5, 0, 0, 0]}]
	var entry := _entry(store, client, store.progress.networkId)
	autofree(entry)
	var outcomes := []
	client.response_received.connect(func(op: String, status: int, body: Variant) -> void:
		if op == "market-create":
			outcomes.append([status, body.get("error")])
		entry.services.receive(op, status, body))
	entry._begin_service_action({"action": "market-create", "slot": 0, "index": 0, "price": 25})
	var peer: StreamPeerTCP
	var request := ""
	var deadline := Time.get_ticks_msec() + int((Client.REQUEST_TIMEOUT_SECONDS + 3) * 1000)
	while outcomes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if peer == null and server.is_connection_available():
			peer = server.take_connection()
		if peer == null:
			continue
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			continue
		if peer.get_available_bytes() > 0:
			request += peer.get_utf8_string(peer.get_available_bytes())
		if request.begins_with("GET /health ") and request.contains("\r\n\r\n"):
			var data := JSON.stringify({"market_transactions": true, "service_id": "a".repeat(32)})
			var reply := "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s"
			peer.put_data((reply % [data.length(), data]).to_utf8_buffer())
			peer.disconnect_from_host()
			peer = null
			request = ""
	await get_tree().create_timer(0.15, true, false, true).timeout
	assert_push_error("市场事务回执无法确认")
	assert_eq([request.begins_with("POST /market "), outcomes], [true, [[0, "request_timeout"]]])
	var before := store.progress.duplicate(true)
	var restarted := _entry(store, client, store.progress.networkId)
	autofree(restarted)
	restarted._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的市场交易")
	assert_true(before.has(Transaction.KEY) and store.progress == before and client._requests.is_empty())
	server.stop()
