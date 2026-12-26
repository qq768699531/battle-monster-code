extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Client = preload("res://game/field/network/service_client/service_client.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Journal = preload("res://game/save/battle_transaction/battle_transaction.gd")
const Session = preload("res://game/prime/network/battle_session/battle_session.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const Settlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")


class FixtureStore extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, value: Dictionary) -> int:
		progress = value.duplicate(true)
		return OK


class FixtureEntry extends Entry:
	var opened_slot := -1

	func _open_network_battle(slot: int) -> void:
		opened_slot = slot


func _next(queue: Array) -> Array:
	for _frame in 600:
		if not queue.is_empty():
			return queue.pop_front()
		await get_tree().process_frame
	return []


func test_real_service_battle_result_and_replay() -> void:
	if not OS.has_environment("BM_TEST_SERVICE_URL"):
		pending("此集成用例需要独立的临时服务")
		return
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0}
	var client := Client.new()
	if OS.has_environment("BM_TEST_SERVICE_CA"):
		client.trusted_ca = X509Certificate.new()
		assert_eq(client.trusted_ca.load(OS.get_environment("BM_TEST_SERVICE_CA")), OK)
	add_child_autofree(client)
	client.base_url = OS.get_environment("BM_TEST_SERVICE_URL")
	var responses: Array = []
	client.response_received.connect(func(operation: String, status: int, payload: Variant) -> void:
		responses.append([operation, status, payload]))
	var opponent: String = Story.generate_network_id()
	var username: String = Story.generate_network_id()
	client.connect_save_id(opponent)
	var response: Array = await _next(responses)
	assert_eq(response.size(), 3)
	if response.size() == 3:
		assert_eq(response[1], 200, str(response))
	if response.size() != 3 or response[1] != 200:
		return
	client.token = response[2].token
	client.request_json("team", HTTPClient.METHOD_PUT, "/battles/team", {"team": [member]})
	response = await _next(responses)
	assert_eq(response.size(), 3)
	if response.size() == 3:
		assert_eq(response[1], 200, str(response))
	if response.size() != 3 or response[1] != 200:
		return
	client.connect_save_id(username)
	response = await _next(responses)
	assert_eq(response.size(), 3)
	if response.size() == 3:
		assert_eq(response[1], 200, str(response))
	if response.size() != 3 or response[1] != 200:
		return
	client.token = response[2].token
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress["networkId"] = response[2].user.island_id
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	var entry := FixtureEntry.new()
	autofree(entry)
	entry._save_store = store
	entry.services.client = client
	entry.services.account_id = username
	entry.services.authenticated_slot = 0
	entry.services.authenticated_id = store.progress.networkId
	entry.services.authenticated_service = client.base_url
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	entry._begin_service_action({"action": "battle-start", "slot": 0,
		"opponent": opponent, "mode": "ranked"})
	for operation in ["battle-service-health", "battle-create-team", "battle-recovery"]:
		response = await _next(responses)
		assert_eq(response.size(), 3, operation)
		if response.size() != 3:
			return
		assert_eq(response[0], operation)
		var expected_status := 200
		if operation == "battle-recovery":
			expected_status = 201
		assert_eq(response[1], expected_status)
		entry.services.receive(response[0], response[1], response[2])
	assert_eq(entry.opened_slot, 0)
	if entry.opened_slot != 0:
		return
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var session := Session.new()
	add_child_autofree(session)
	assert_true(session.start(store, 0, resources, AssetCatalog))
	if session.story == null:
		return
	session.story.combat.result = "won"
	var settlement: BattleSettlement = Settlement.create(session.story.combat, session.story.progress,
		AssetCatalog.load_gameplay_catalog(), func(_limit: int) -> int: return 0)
	session._settlement_ready(settlement)
	var pending: Dictionary = store.progress[Journal.KEY].duplicate(true)
	# 普通联网入口不能重发待确认日志。正常战斗结束后由原会话上报战果。
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的联网对局")
	entry._report_battle_result(0)
	for operation in ["battle-service-health", "battle-recovery"]:
		response = await _next(responses)
		assert_eq(response.size(), 3, operation)
		if response.size() != 3:
			return
		assert_eq(response[0], operation)
		assert_eq(response[1], 200)
		entry.services.receive(response[0], response[1], response[2])
	assert_false(store.progress.has(Journal.KEY))
	# 战果确认后刷新战绩。
	response = await _next(responses)
	assert_eq(response.size(), 3)
	if response.size() != 3:
		return
	assert_eq(response[0], "battle-records")
	client.request_json("replay", HTTPClient.METHOD_POST,
		"/battles/encounters/" + pending.id, {"username": username, "result": "win"},
		pending.id, "", pending.service_id)
	response = await _next(responses)
	assert_eq(response.size(), 3)
	if response.size() != 3:
		return
	assert_eq(response[1], 200)
	client.request_json("records", HTTPClient.METHOD_GET, "/battles/records")
	response = await _next(responses)
	assert_eq(response.size(), 3)
	if response.size() != 3:
		return
	assert_eq(response[1], 200)
	if response[1] == 200:
		assert_eq(response[2].wins, 1)
