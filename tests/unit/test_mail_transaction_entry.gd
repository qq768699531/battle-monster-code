extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Client = preload("res://game/field/network/service_client/service_client.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Transaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const SERVICE := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"


class FixtureStore extends RefCounted:
	var progress: Dictionary
	var save_error := OK

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, value: Dictionary) -> int:
		if save_error != OK:
			return save_error
		progress = value.duplicate(true)
		return OK


class FixtureClient extends Node:
	var token := "token"
	var base_url := "https://service.example/api/v1"
	var requests: Array = []

	func request_json(operation: String, method: int, path: String, body: Dictionary = {},
			key: String = "", encoded: String = "", service_id: String = "") -> bool:
		requests.append({"operation": operation, "method": method, "path": path,
			"body": body, "key": key, "encoded": encoded, "service_id": service_id})
		return true


class FixtureMessages extends Control:
	var pushed: Array = []

	func push(icon_frame: int, text: String) -> void:
		pushed.append([icon_frame, text])


func _entry(store: FixtureStore, client: Node, username: String) -> Node:
	if not store.progress.has("networkId"):
		store.progress["networkId"] = username
	if store.progress.has(Transaction.KEY):
		store.progress[Transaction.KEY].success_progress["networkId"] = store.progress.networkId
	var entry := Entry.new()
	entry._save_store = store
	entry._service_client = client
	entry._service_island_id = username
	entry._service_slot = 0
	entry._authenticated_id = store.progress.networkId
	entry._authenticated_service = client.base_url
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	return entry


func _next(queue: Array) -> Array:
	for _frame in 600:
		if not queue.is_empty():
			return queue.pop_front()
		await get_tree().process_frame
	return []


func test_failed_save_does_not_send_and_lost_reply_is_preserved() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.parameter.moneyBalance = 100
	var client := FixtureClient.new()
	var entry := _entry(store, client, "01123456789")
	store.save_error = ERR_FILE_CANT_WRITE
	var action := {"action": "mail-send", "slot": 0, "recipient_id": "01212345678",
		"gift": {"kind": "money", "amount": 30}}
	entry._begin_service_action(action)
	entry._on_service_response("mail-service-health", 200,
		{"mail_transactions": true, "service_id": SERVICE})
	assert_push_error("无法保存邮箱事务")
	assert_eq(entry._runtime.warning_kind, 0)
	assert_eq(client.requests.size(), 1)
	assert_false(store.progress.has(Transaction.KEY))
	store.save_error = OK
	entry._begin_service_action(action)
	entry._on_service_response("mail-service-health", 200,
		{"mail_transactions": true, "service_id": SERVICE})
	var pending: Dictionary = store.progress[Transaction.KEY]
	assert_eq(client.requests.back().key, pending.id)
	entry._on_service_response("mail-send", 0, {"error": "request_timeout"})
	assert_push_error("邮箱事务回执无法确认")
	assert_true(entry._mail_request_inflight)
	assert_eq(entry._runtime.warning_kind, 0)
	assert_true(store.progress.has(Transaction.KEY))
	var request_count: int = client.requests.size()
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的邮箱交易")
	assert_eq(client.requests.size(), request_count)
	assert_eq(store.progress[Transaction.KEY], pending)
	entry.free()
	client.free()


func test_paid_request_requires_service_capability() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client, "01123456789")
	entry._begin_service_action({"action": "mail-send", "slot": 0, "price": 1})
	entry._on_service_response("mail-service-health", 200,
		{"mail_transactions": true, "service_id": SERVICE})
	assert_push_error("服务不支持要求付款的邮件交易")
	assert_eq(client.requests.size(), 1)
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(entry._pending_service_action.action, "mail-send")
	assert_eq(entry._runtime.warning_kind, 0)
	entry.free()
	client.free()


func test_mail_preparation_distinguishes_invalid_gift_from_insufficient_money() -> void:
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.parameter.moneyBalance = 0
	var client: FixtureClient = FixtureClient.new()
	var entry: Node = _entry(store, client, "01123456789")
	entry._runtime.network_request_pending = true
	entry._begin_service_action({"action": "mail-send", "slot": 0,
		"recipient_id": "01212345678", "gift": "bad"})
	entry._on_service_response("mail-service-health", 200,
		{"mail_transactions": true, "service_id": SERVICE})
	assert_push_error("赠送内容无效")
	assert_true(entry._runtime.network_request_pending)
	assert_eq(entry._pending_service_action.action, "mail-send")
	assert_eq(entry._runtime.warning_kind, 0)
	assert_false(store.progress.has(Transaction.KEY))
	entry.free()
	client.free()

	store = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.parameter.moneyBalance = 0
	client = FixtureClient.new()
	entry = _entry(store, client, "01123456789")
	entry._runtime.network_request_pending = true
	entry._begin_service_action({"action": "mail-send", "slot": 0,
		"recipient_id": "01212345678", "gift": {"kind": "money", "amount": 30}})
	entry._on_service_response("mail-service-health", 200,
		{"mail_transactions": true, "service_id": SERVICE})
	assert_false(entry._runtime.network_request_pending)
	assert_true(entry._pending_service_action.is_empty())
	assert_eq(entry._runtime.warning_kind, 1)
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(client.requests.size(), 1)
	entry.free()
	client.free()


func test_money_claim_does_not_announce_or_replay_after_failed_save() -> void:
	var previous: Control = MessageStack.active
	var messages := FixtureMessages.new()
	MessageStack.active = messages
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client, "01123456789")
	var mail_id := "bbbbbbbbbbbbbbbb"
	var gift := {"kind": "money", "amount": 30}
	entry._begin_service_action({"action": "mail-claim", "slot": 0, "mail_id": mail_id, "gift": gift})
	entry._on_service_response("mail-service-health", 200,
		{"mail_transactions": true, "service_id": SERVICE})
	var pending: Dictionary = store.progress[Transaction.KEY]
	var receipt := {"transaction_id": pending.id, "service_id": SERVICE, "result": {
		"message": {"id": mail_id, "from": "01212345678", "gift": gift, "price": 0}}}
	assert_eq(messages.pushed.size(), 0, "准备快照时不提示")
	store.save_error = ERR_FILE_CANT_WRITE
	entry._on_service_response("mail-claim", 200, receipt)
	assert_push_error("邮箱回执已确认，但存档写入失败")
	assert_eq(messages.pushed.size(), 0, "写盘失败不提示")
	store.save_error = OK
	var request_count: int = client.requests.size()
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的邮箱交易")
	assert_eq(client.requests.size(), request_count)
	assert_eq(store.progress[Transaction.KEY], pending)
	assert_eq(Story.money_of(store.progress), 0)
	assert_eq(messages.pushed.size(), 0)
	entry.free()
	client.free()
	MessageStack.active = previous
	messages.free()


func test_item_and_monster_claim_use_local_grants_after_receipt() -> void:
	var previous: Control = MessageStack.active
	var messages := FixtureMessages.new()
	MessageStack.active = messages
	var gifts := [
		{"kind": "item", "id": 1003, "quantity": 5},
		{"kind": "monster", "monster": {"species": 1, "level": 5,
			"nativeArguments": [1, 5, 0, 0, 0]}},
	]
	for gift: Dictionary in gifts:
		messages.pushed.clear()
		var store := FixtureStore.new()
		store.progress = Story.initial_progress(0, 2)
		var client := FixtureClient.new()
		var entry := _entry(store, client, "01123456789")
		var mail_id := "bbbbbbbbbbbbbbbb"
		entry._begin_service_action({"action": "mail-claim", "slot": 0,
			"mail_id": mail_id, "gift": gift})
		entry._on_service_response("mail-service-health", 200,
			{"mail_transactions": true, "service_id": SERVICE})
		var pending: Dictionary = store.progress[Transaction.KEY]
		assert_true(pending.deferred_claim)
		assert_true(pending.success_progress.inventory.is_empty() and
			pending.success_progress.monsters.is_empty(), "回执前不提交奖励")
		var receipt := {"transaction_id": pending.id, "service_id": SERVICE, "result": {
			"message": {"id": mail_id, "from": "01212345678", "gift": gift, "price": 0}}}
		entry._on_service_response("mail-claim", 200, receipt)
		assert_false(store.progress.has(Transaction.KEY))
		if gift.kind == "item":
			assert_eq(store.progress.inventory.get("1003", 0), 5)
		else:
			assert_eq(store.progress.monsters.size(), 1)
		assert_eq(messages.pushed.size(), 1)
		entry._on_service_response("mail-claim", 200, receipt)
		assert_eq(messages.pushed.size(), 1, "重复回执不重复提示")
		entry.free()
		client.free()
	MessageStack.active = previous
	messages.free()


func test_real_service_send_recovery_and_claim() -> void:
	if not OS.has_environment("BM_TEST_SERVICE_URL"):
		pending("此集成用例需要独立的临时服务")
		return
	var clients: Array[Node] = []
	var queues := [[], []]
	var account_ids: Array[String] = []
	var usernames := [Story.generate_network_id(), Story.generate_network_id()]
	for index in 2:
		var client := Client.new()
		add_child(client)
		clients.append(client)
		client.base_url = OS.get_environment("BM_TEST_SERVICE_URL")
		var queue: Array = queues[index]
		client.response_received.connect(func(operation: String, status: int, payload: Variant) -> void:
			queue.append([operation, status, payload]))
		client.connect_save_id(usernames[index])
		var response: Array = await _next(queue)
		assert_eq(response.size(), 3)
		if response.size() != 3:
			return
		assert_eq(response[1], 200)
		client.token = response[2].token
		account_ids.append(response[2].user.island_id)
	clients[1].request_json("island", HTTPClient.METHOD_GET, "/island")
	var response: Array = await _next(queues[1])
	assert_eq(response.size(), 3)
	if response.size() != 3:
		return
	var recipient: String = response[2].id
	var sender_store := FixtureStore.new()
	sender_store.progress = Story.initial_progress(0, 2)
	sender_store.progress["networkId"] = account_ids[0]
	sender_store.progress.parameter.moneyBalance = 100
	var sender := _entry(sender_store, clients[0], usernames[0])
	sender._begin_service_action({"action": "mail-send", "slot": 0,
		"recipient_id": recipient, "gift": {"kind": "money", "amount": 30}})
	response = await _next(queues[0])
	assert_eq(response[0], "mail-service-health")
	sender._on_service_response(response[0], response[1], response[2])
	response = await _next(queues[0])
	assert_eq(response[1], 201)
	var pending: Dictionary = sender_store.progress[Transaction.KEY]
	sender._on_service_response("mail-send", 0, {"error": "request_timeout"})
	assert_push_error("邮箱事务回执无法确认")
	assert_true(sender_store.progress.has(Transaction.KEY))
	sender._begin_service_action({"action": "network-time", "slot": 0})
	response = await _next(queues[0])
	sender._on_service_response(response[0], response[1], response[2])
	response = await _next(queues[0])
	assert_eq(response[2].transaction_id, pending.id)
	sender._on_service_response(response[0], response[1], response[2])
	assert_eq(sender_store.progress.parameter.moneyBalance, 70)
	assert_false(sender_store.progress.has(Transaction.KEY))
	await _next(queues[0])
	clients[1].request_json("mail-list", HTTPClient.METHOD_GET, "/mailbox")
	response = await _next(queues[1])
	assert_eq(response[2].messages.size(), 1)
	var message: Dictionary = Story.normalize_integer_types(response[2].messages[0])
	var recipient_store := FixtureStore.new()
	recipient_store.progress = Story.initial_progress(0, 2)
	recipient_store.progress["networkId"] = account_ids[1]
	var receiver := _entry(recipient_store, clients[1], usernames[1])
	receiver._begin_service_action({"action": "mail-claim", "slot": 0,
		"mail_id": message.id, "gift": message.gift})
	response = await _next(queues[1])
	receiver._on_service_response(response[0], response[1], response[2])
	response = await _next(queues[1])
	assert_eq(response[1], 200)
	receiver._on_service_response(response[0], response[1], response[2])
	assert_eq(recipient_store.progress.parameter.moneyBalance, 30)
	clients[1].request_json("mail-list", HTTPClient.METHOD_GET, "/mailbox")
	response = await _next(queues[1])
	assert_eq(response[2].messages.size(), 0)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var species := -1
	for definition: MonsterDefinition in catalog.monsters:
		if definition.attribute_entry > 3:
			species = definition.id
			break
	assert_gte(species, 0)
	if species >= 0:
		var monster := {"species": species, "level": 5, "nativeArguments": [species, 5, 0, 0, 0]}
		sender_store.progress.monsters = [monster]
		sender_store.progress.inventory["7022"] = 1
		sender._begin_service_action({"action": "mail-send", "slot": 0,
			"recipient_id": recipient, "gift": {"kind": "monster", "monster": monster},
			"index": 0, "price": 20})
		response = await _next(queues[0])
		sender._on_service_response(response[0], response[1], response[2])
		response = await _next(queues[0])
		assert_eq(response[1], 201)
		sender._on_service_response(response[0], response[1], response[2])
		assert_true(sender_store.progress.monsters.is_empty())
		assert_false(sender_store.progress.inventory.has("7022"))
		clients[1].request_json("mail-list", HTTPClient.METHOD_GET, "/mailbox")
		response = await _next(queues[1])
		message = Story.normalize_integer_types(response[2].messages[0])
		receiver._begin_service_action({"action": "mail-claim", "slot": 0,
			"mail_id": message.id, "gift": message.gift, "price": message.price})
		response = await _next(queues[1])
		receiver._on_service_response(response[0], response[1], response[2])
		response = await _next(queues[1])
		assert_eq(response[1], 200)
		receiver._on_service_response("mail-claim", 0, {"error": "request_timeout"})
		assert_push_error("邮箱事务回执无法确认")
		assert_true(recipient_store.progress.has(Transaction.KEY))
		receiver._begin_service_action({"action": "network-time", "slot": 0})
		response = await _next(queues[1])
		receiver._on_service_response(response[0], response[1], response[2])
		response = await _next(queues[1])
		receiver._on_service_response(response[0], response[1], response[2])
		assert_eq(recipient_store.progress.monsters.size(), 1)
		assert_eq(recipient_store.progress.parameter.moneyBalance, 10)
		await _next(queues[1])
		clients[0].request_json("mail-list", HTTPClient.METHOD_GET, "/mailbox")
		response = await _next(queues[0])
		assert_eq(response[2].messages.size(), 1)
		assert_eq(int(response[2].messages[0].gift.amount), 20)
	clients[0].request_json("mail-present", HTTPClient.METHOD_GET, "/mailbox/present")
	response = await _next(queues[0])
	var daily: Dictionary = Story.normalize_integer_types(response[2])
	assert_true(daily.available)
	sender._begin_service_action({"action": "mail-send", "slot": 0,
		"recipient_id": recipient, "gift": daily.gift, "present_day": daily.day})
	response = await _next(queues[0])
	sender._on_service_response(response[0], response[1], response[2])
	response = await _next(queues[0])
	assert_eq(response[1], 201)
	sender._on_service_response(response[0], response[1], response[2])
	clients[1].request_json("mail-list", HTTPClient.METHOD_GET, "/mailbox")
	response = await _next(queues[1])
	message = Story.normalize_integer_types(response[2].messages[0])
	receiver._begin_service_action({"action": "mail-claim", "slot": 0,
		"mail_id": message.id, "gift": message.gift})
	response = await _next(queues[1])
	receiver._on_service_response(response[0], response[1], response[2])
	response = await _next(queues[1])
	assert_eq(response[1], 200)
	receiver._on_service_response(response[0], response[1], response[2])
	clients[1].request_json("mail-list", HTTPClient.METHOD_GET, "/mailbox")
	response = await _next(queues[1])
	assert_true(response[2].messages.is_empty())
	sender.free()
	receiver.free()
	for client in clients:
		client.free()
