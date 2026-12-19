extends "res://tests/unit/gut_case.gd"

## 服务客户端：每个请求必须有且只有一次回包（Web 上浏览器把请求挂住时，
## 没有看门狗会让网络页的 `network_request_pending` 永远不落）。

const Client = preload("res://game/field/network/service_client/service_client.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Entry = preload("res://game/prime/entry/entry.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")
const MarketRuntime = preload("res://game/prime/network/market_transaction_runtime/market_transaction_runtime.gd")
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const MailRuntime = preload("res://game/prime/network/mail_transaction_runtime/mail_transaction_runtime.gd")
const MailTransaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const IslandRuntime = preload("res://game/prime/network/island_box_transaction_runtime/island_box_transaction_runtime.gd")
const IslandTransaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const BattleRuntime = preload("res://game/prime/network/battle_transaction_runtime/battle_transaction_runtime.gd")
const BattleTransaction = preload("res://game/save/battle_transaction/battle_transaction.gd")
const BattleChallenge = preload("res://game/save/battle_challenge/battle_challenge.gd")


class StubAuthClient extends Node:
	var requests: Array[String] = []
	var token: String = ""
	var base_url: String = "https://one.example/api/v1"

	func connect_save_id(island_id: String) -> bool:
		requests.append(island_id)
		return true


class FixtureEntry extends "res://game/prime/entry/entry.gd":
	var auth_error: String = ""
	var responses: Array = []

	func _finish_service_error(code: String, _message: String) -> void:
		auth_error = code

	func _on_service_response(operation: String, status: int, payload: Variant) -> void:
		responses.append([operation, status, payload])


class RoutingEntry extends "res://game/prime/entry/entry.gd":
	var responses: Array = []

	func _on_service_response(operation: String, status: int, payload: Variant) -> void:
		responses.append([operation, status, payload])


class FailingRequestClient extends Node:
	var receiver: Callable
	var requests: int = 0

	func request_json(operation: String, _method: int, _path: String,
			_body: Dictionary = {}) -> bool:
		requests += 1
		receiver.call(operation, 0, {"error": "request_failed"})
		return false


class UnreadableStore extends RefCounted:
	func load_slot(_slot: int) -> Dictionary:
		return {"status": "error", "error": ERR_FILE_CANT_READ}


class BattleTeamStore extends RefCounted:
	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": {
			"monsters": [
				{"species": 1, "level": 5, "nativeArguments": [1, 5, 0, -1, 0]},
				{"species": 2, "level": 5, "nativeArguments": [2, 5, 0, -1, 0]},
				{"species": 3, "level": 5, "nativeArguments": [3, 5, 0, -1, 0]}],
			"partyOrder": [2, 0],
		}}


class RecordingClient extends Node:
	var calls: Array = []

	func request_json(operation: String, method: int, path: String, body: Dictionary = {}) -> bool:
		calls.append([operation, method, path, body])
		return true


func test_friend_actions_use_service_endpoints() -> void:
	var entry: Entry = Entry.new()
	var client: RecordingClient = RecordingClient.new()
	entry._service_client = client
	entry._pending_service_action = {"action": "battle-friend-add", "username": "01987654321"}
	entry._send_service_action()
	assert_eq(client.calls.back(), ["battle-friend-add", HTTPClient.METHOD_POST,
		"/friends", {"username": "01987654321"}])
	entry._pending_service_action = {"action": "battle-friend-delete", "username": "player_123"}
	entry._send_service_action()
	assert_eq(client.calls.back(), ["battle-friend-delete", HTTPClient.METHOD_DELETE,
		"/friends/player_123", {}])
	entry.free()
	client.free()


func test_service_url_requires_tls_for_remote_servers() -> void:
	assert_eq(Client.configured_base_url("https://GAME.example/api/v1/").url,
		"https://game.example/api/v1")
	assert_eq(Client.configured_base_url("https://api-bm.vorga.cn/api/v1").url,
		"https://api-bm.vorga.cn/api/v1")
	assert_true(Client.configured_base_url("http://localhost:8765/api/v1").ok)
	assert_true(Client.configured_base_url("http://192.168.1.1:8080/api/v1").ok)
	assert_true(Client.configured_base_url("https://192.168.1.1:8443/api/v1").ok)
	for address: String in ["", "http://example.com/api/v1", "https://user@example.com/api/v1",
			"https://example.com/api/v1?redirect=x", "https://example.com:65536/api/v1",
			"http://172.32.0.1/api/v1",
			"https://example.com/other"]:
		assert_false(Client.configured_base_url(address).ok, address)


func test_service_config_loads_resource_and_rejects_bad_values() -> void:
	var path: String = "user://service-config-test-%s.tres" % Time.get_ticks_usec()
	var default_path: String = Entry.DEFAULT_SERVICE_CONFIG_PATH
	assert_eq(Client.load_service_config(path, default_path).url, "https://api-bm.vorga.cn/api/v1")
	var config: Resource = Resource.new()
	config.set_meta("service_url", "https://game.example/api/v1")
	assert_eq(ResourceSaver.save(config, path), OK)
	assert_eq(Client.load_service_config(path, default_path).url, "https://game.example/api/v1")
	config.set_meta("service_url", "http://game.example/api/v1")
	assert_eq(ResourceSaver.save(config, path), OK)
	assert_false(Client.load_service_config(path, default_path).ok)
	config.set_meta("service_url", 42)
	assert_eq(ResourceSaver.save(config, path), OK)
	assert_false(Client.load_service_config(path, default_path).ok)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK)


func test_service_config_default_preserves_overrides() -> void:
	var path: String = "user://service-config-test-%s.tres" % Time.get_ticks_usec()
	var default_path: String = Entry.DEFAULT_SERVICE_CONFIG_PATH
	assert_eq(Client.load_service_config(path, default_path).url,
		"https://api-bm.vorga.cn/api/v1")
	var config: Resource = Resource.new()
	config.set_meta("service_url", "https://custom.example/api/v1")
	assert_eq(ResourceSaver.save(config, path), OK)
	assert_eq(Client.load_service_config(path, default_path).url,
		"https://custom.example/api/v1")
	config.set_meta("service_url", "")
	assert_eq(ResourceSaver.save(config, path), OK)
	assert_false(Client.load_service_config(path, default_path).ok)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK)
	assert_false(Client.load_service_config(path, path).ok)


class UnwritableStore extends RefCounted:
	var save_attempts: int = 0

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": Story.initial_progress(0, 2)}

	func save(_slot: int, _progress: Dictionary) -> int:
		save_attempts += 1
		return ERR_FILE_CANT_WRITE


class IdentityStore extends RefCounted:
	var slots: Array = [Story.initial_progress(0, 2), Story.initial_progress(1, 2)]
	var save_error: int = OK
	var save_attempts := 0

	func load_slot(slot: int) -> Dictionary:
		if slot not in [0, 1]:
			return {"status": "error"}
		return {"status": "ready", "progress": slots[slot].duplicate(true)}

	func save(slot: int, progress: Dictionary) -> int:
		save_attempts += 1
		if save_error != OK:
			return save_error
		slots[slot] = progress.duplicate(true)
		return OK


class IdentityEntry extends "res://game/prime/entry/entry.gd":
	var auth_error: String = ""
	var actions: int = 0

	func _finish_service_error(code: String, _message: String) -> void:
		auth_error = code

	func _send_service_action() -> void:
		actions += 1


class DownloadEntry extends IdentityEntry:
	var refreshes := 0

	func _refresh_slots() -> void:
		refreshes += 1


class RealIdentityEntry extends "res://game/prime/entry/entry.gd":
	var auth_error: String = ""
	var actions: int = 0

	func _finish_service_error(code: String, _message: String) -> void:
		auth_error = code

	func _send_service_action() -> void:
		actions += 1


func _next_response(queue: Array) -> Array:
	for _frame: int in 600:
		if not queue.is_empty():
			return queue.pop_front()
		await get_tree().process_frame
	return []


func test_real_service_assigns_distinct_ids_to_slots() -> void:
	if not OS.has_environment("BM_TEST_SERVICE_URL"):
		pending("此集成用例需要独立的临时服务")
		return
	var folder: String = "user://network-identity-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(folder), OK)
	var store: SaveStore = SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var old_save: Dictionary = Story.initial_progress(0, 2)
	old_save.monsters = [{"species": 2, "level": 5, "nativeArguments": [2, 5, 0, 0, 0]}]
	var legacy: TransactionPreparation = MarketRuntime.prepare(old_save, "market-create",
		{"index": 0, "price": 25}, "a".repeat(32), "old_user", "b".repeat(32))
	assert_eq(legacy.status, TransactionPreparation.Status.PREPARED)
	assert_eq(store.save(0, legacy.progress), OK)
	assert_eq(store.save(1, Story.initial_progress(1, 2)), OK)
	var client: Client = Client.new()
	add_child_autofree(client)
	client.base_url = OS.get_environment("BM_TEST_SERVICE_URL")
	var responses: Array = []
	client.response_received.connect(func(operation: String, status: int, payload: Variant) -> void:
		responses.append([operation, status, payload]))
	var entry: RealIdentityEntry = RealIdentityEntry.new()
	autofree(entry)
	entry._save_store = store
	entry._service_client = client
	entry._runtime = Prime.new()
	var ids: Array[String] = []
	for slot: int in 2:
		entry._begin_service_action({"action": "network-time", "slot": slot})
		if slot == 0:
			assert_eq(store.load_slot(0).progress.monsters, old_save.monsters)
		var response: Array = await _next_response(responses)
		assert_eq(response.size(), 3)
		if response.size() != 3:
			break
		assert_eq(response[0], "save-id")
		assert_eq(response[1], 200)
		entry._on_service_response(response[0], response[1], response[2])
		client.request_json("island", HTTPClient.METHOD_GET, "/island")
		response = await _next_response(responses)
		assert_eq(response.size(), 3)
		if response.size() != 3:
			break
		assert_eq(response[1], 200)
		ids.append(response[2].id)
		assert_eq(response[2].id, store.load_slot(slot).progress.networkId)
	if ids.size() == 2:
		assert_ne(ids[0], ids[1])
		entry._begin_service_action({"action": "network-time", "slot": 0})
		var response: Array = await _next_response(responses)
		assert_eq(response.size(), 3)
		if response.size() == 3:
			assert_eq(response[0], "save-id")
			entry._on_service_response(response[0], response[1], response[2])
			client.request_json("island", HTTPClient.METHOD_GET, "/island")
			response = await _next_response(responses)
			assert_eq(response.size(), 3)
			if response.size() == 3:
				assert_eq(response[2].id, ids[0])
		var changed: Dictionary = store.load_slot(0).progress
		changed.networkId = ids[1]
		assert_eq(store.save(0, changed), OK)
		entry._begin_service_action({"action": "network-time", "slot": 0})
		response = await _next_response(responses)
		assert_eq(response.size(), 3)
		if response.size() == 3:
			assert_eq(response[0], "save-id")
			assert_eq(response[2].user.island_id, ids[1])
			entry._on_service_response(response[0], response[1], response[2])
			client.request_json("island", HTTPClient.METHOD_GET, "/island")
			response = await _next_response(responses)
			assert_eq(response.size(), 3)
			if response.size() == 3:
				assert_eq(response[2].id, ids[1])
		assert_eq(store.delete_slot(0), OK)
		assert_eq(store.save(0, Story.initial_progress(0, 2)), OK)
		entry._begin_service_action({"action": "network-time", "slot": 0})
		var replacement: String = store.load_slot(0).progress.networkId
		assert_ne(ids[0], replacement)
		var registration: Array = await _next_response(responses)
		assert_eq(registration.size(), 3)
		if registration.size() == 3:
			assert_eq(registration[1], 200)
			entry._on_service_response(registration[0], registration[1], registration[2])
			client.request_json("island", HTTPClient.METHOD_GET, "/island")
			var replacement_island: Array = await _next_response(responses)
			assert_eq(replacement_island.size(), 3)
			if replacement_island.size() == 3:
				assert_ne(replacement_island[2].id, ids[0])
	for slot: int in 2:
		assert_eq(store.delete_slot(slot), OK)
	assert_eq(DirAccess.remove_absolute(folder), OK)


func test_auth_isolated_by_save_server_and_new_save_lifetime() -> void:
	var store: IdentityStore = IdentityStore.new()
	var client: StubAuthClient = StubAuthClient.new()
	var entry: IdentityEntry = IdentityEntry.new()
	entry._save_store = store
	entry._service_client = client
	entry._pending_service_action = {"action": "network-time", "slot": 0}
	entry._begin_service_auth()
	var first_id: String = store.slots[0].networkId
	assert_eq(client.requests[0], first_id)
	entry._on_service_response("save-id", 200,
		{"token": "first", "user": {"island_id": first_id}})
	assert_eq(entry.actions, 1)
	entry._pending_service_action.slot = 1
	entry._begin_service_auth()
	assert_eq(client.token, "", "切换槽位不能沿用旧会话")
	assert_ne(client.requests[1], first_id)
	assert_ne(store.slots[1].networkId, first_id)
	entry._pending_service_action.slot = 0
	entry._begin_service_auth()
	assert_eq(client.requests.back(), first_id)
	client.base_url = "https://two.example/api/v1"
	entry._begin_service_auth()
	assert_eq(client.requests.back(), first_id)
	var replacement_id: String = "01987654321"
	if first_id != "01123456789":
		replacement_id = "01123456789"
	store.slots[0]["networkId"] = replacement_id
	entry._begin_service_auth()
	assert_eq(client.requests.back(), store.slots[0].networkId)
	store.slots[0] = Story.initial_progress(0, 2)
	client.base_url = "https://one.example/api/v1"
	entry._begin_service_auth()
	assert_ne(store.slots[0].networkId, first_id)
	client.free()
	entry.free()


func test_old_binding_is_removed_before_connecting() -> void:
	var store: IdentityStore = IdentityStore.new()
	var client: StubAuthClient = StubAuthClient.new()
	var entry: IdentityEntry = IdentityEntry.new()
	entry._save_store = store
	entry._service_client = client
	entry._runtime = Prime.new()
	store.slots[0]["networkIdentities"] = {client.base_url.sha256_text(): "a".repeat(32)}
	store.slots[0]["networkId"] = "01255993228"
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_false(store.slots[0].has("networkIdentities"))
	assert_eq(client.requests, ["01255993228"])
	client.free()
	entry.free()


func test_old_save_id_is_persisted_and_download_keeps_selected_id() -> void:
	var store: IdentityStore = IdentityStore.new()
	var entry: DownloadEntry = DownloadEntry.new()
	entry._save_store = store
	entry._runtime = Prime.new()
	var result: Dictionary = entry._ensure_save_network_id(0)
	assert_true(result.ok)
	assert_eq(store.load_slot(0).progress.networkId, result.id)
	assert_eq(entry._ensure_save_network_id(0).id, result.id)
	var downloaded: Dictionary = store.load_slot(0).progress
	downloaded.parameter.moneyBalance = 321
	downloaded["networkIdentities"] = {"old": "binding"}
	entry._service_island_id = result.id
	var other_id: String = "01987654321"
	if result.id != "01123456789":
		other_id = "01123456789"
	for supplied_id in [null, other_id, "bad"]:
		if supplied_id == null:
			downloaded.erase("networkId")
		else:
			downloaded.networkId = supplied_id
		entry._pending_service_action = {"action": "download-save", "slot": 0}
		entry._on_service_response("download-save", 200, {"save": {"data": downloaded}})
		assert_eq(store.slots[0].networkId, result.id)
		assert_eq(store.slots[0].parameter.moneyBalance, 321)
		assert_false(store.slots[0].has("networkIdentities"))
	entry._pending_service_action = {"action": "download-save", "slot": 0}
	entry._on_service_response("download-save", 200, {"save": "invalid"})
	assert_push_error("服务器存档格式无效")
	assert_eq(store.slots[0].parameter.moneyBalance, 321)
	store.slots[0].networkId = other_id
	downloaded.parameter.moneyBalance = 999
	entry._pending_service_action = {"action": "download-save", "slot": 0}
	entry._on_service_response("download-save", 200, {"save": {"data": downloaded}})
	assert_push_error("所选存档已更换")
	assert_eq(store.slots[0].parameter.moneyBalance, 321, "请求期间切换存档不能覆盖新存档")
	entry.free()


func test_download_rechecks_slot_and_progress_before_writing() -> void:
	var store := IdentityStore.new()
	var entry := DownloadEntry.new()
	entry._save_store = store
	entry._runtime = Prime.new()
	entry._service_island_id = "01123456789"
	store.slots[0].networkId = entry._service_island_id
	store.slots[1].networkId = "01987654321"
	var before := store.slots.duplicate(true)
	var downloaded := Story.initial_progress(0, 2)
	downloaded.parameter.moneyBalance = 321.0
	var payload := {"save": {"data": downloaded}}
	entry._pending_service_action = {"action": "download-save", "slot": 1}
	entry._on_service_response("download-save", 200, payload)
	assert_push_error("所选存档已更换")
	entry._pending_service_action.slot = 0
	downloaded.slot = 1
	entry._on_service_response("download-save", 200, payload)
	assert_push_error("服务器存档格式无效")
	downloaded.slot = 0
	downloaded.parameter.moneyBalance = 321.5
	entry._on_service_response("download-save", 200, payload)
	assert_push_error("服务器存档格式无效")
	assert_eq([store.save_attempts, entry.refreshes, store.slots], [0, 0, before])
	assert_eq(entry._pending_service_action, {"action": "download-save", "slot": 0})
	entry.free()


func test_download_refreshes_only_after_successful_write() -> void:
	var store := IdentityStore.new()
	var entry := DownloadEntry.new()
	entry._save_store = store
	entry._runtime = Prime.new()
	entry._service_island_id = "01123456789"
	store.slots[1].networkId = entry._service_island_id
	var before := store.slots.duplicate(true)
	var downloaded := Story.initial_progress(1, 2)
	downloaded.parameter.moneyBalance = 321.0
	var payload := {"save": {"data": downloaded}}
	entry._pending_service_action = {"action": "download-save", "slot": 1}
	store.save_error = ERR_FILE_CANT_WRITE
	entry._on_service_response("download-save", 200, payload)
	assert_push_error("写入本地存档失败")
	assert_eq([store.save_attempts, entry.refreshes, store.slots], [1, 0, before])
	assert_eq(entry._pending_service_action, {"action": "download-save", "slot": 1})
	store.save_error = OK
	entry._on_service_response("download-save", 200, payload)
	assert_eq([store.save_attempts, entry.refreshes, entry._pending_service_action], [2, 1, {}])
	assert_eq([store.slots[0], store.slots[1].parameter.moneyBalance], [before[0], 321])
	assert_true(store.slots[1].parameter.moneyBalance is int and downloaded.parameter.moneyBalance is float)
	entry.free()


func test_auth_rejects_server_id_mismatch() -> void:
	var store: IdentityStore = IdentityStore.new()
	var client: StubAuthClient = StubAuthClient.new()
	var entry: IdentityEntry = IdentityEntry.new()
	entry._save_store = store
	entry._service_client = client
	entry._pending_service_action = {"action": "network-time", "slot": 0}
	entry._begin_service_auth()
	entry._on_service_response("save-id", 200,
		{"token": "wrong", "user": {"island_id": "01123456789"}})
	assert_push_error("服务器账户编号与存档不一致")
	assert_eq(entry.auth_error, "")
	assert_eq(client.token, "")
	assert_eq(entry.actions, 0)
	client.free()
	entry.free()


func test_expired_session_does_not_reconnect_or_resend() -> void:
	var store: IdentityStore = IdentityStore.new()
	store.slots[0]["networkId"] = "01255993228"
	var client: StubAuthClient = StubAuthClient.new()
	var entry: IdentityEntry = IdentityEntry.new()
	entry._save_store = store
	entry._service_client = client
	entry._runtime = Prime.new()
	entry._pending_service_action = {"action": "profile", "slot": 0}
	client.token = "expired"
	entry._on_service_response("profile", 401, {"error": "unauthorized"})
	assert_push_error("服务操作 profile 认证失败")
	assert_true(client.requests.is_empty())
	assert_eq(client.token, "expired")
	assert_eq(entry.actions, 0)
	client.free()
	entry.free()


func test_failed_identity_save_does_not_register() -> void:
	var store: UnwritableStore = UnwritableStore.new()
	var client: StubAuthClient = StubAuthClient.new()
	var entry: IdentityEntry = IdentityEntry.new()
	entry._save_store = store
	entry._service_client = client
	entry._pending_service_action = {"action": "network-time", "slot": 0}
	entry._begin_service_auth()
	assert_push_error("无法保存存档编号")
	assert_eq(entry.auth_error, "")
	assert_true(client.requests.is_empty())
	assert_eq(store.save_attempts, 1)
	client.free()
	entry.free()


func test_legacy_market_reservation_is_preserved_without_registration() -> void:
	var store: IdentityStore = IdentityStore.new()
	var original: Dictionary = store.slots[0]
	original.monsters = [
		{"species": 1, "level": 5, "nativeArguments": [1, 5, 0, 0, 0]},
		{"species": 2, "level": 5, "nativeArguments": [2, 5, 0, 0, 0]},
		{"species": 3, "level": 5, "nativeArguments": [3, 5, 0, 0, 0]}]
	original.partyOrder = [0, 2]
	var prepared: TransactionPreparation = MarketRuntime.prepare(original, "market-create",
		{"index": 1, "price": 25}, "a".repeat(32), "old_user", "b".repeat(32))
	assert_eq(prepared.status, TransactionPreparation.Status.PREPARED)
	prepared.progress["networkId"] = "01255993228"
	prepared.progress["networkIdentities"] = {"old": "binding"}
	store.slots[0] = prepared.progress
	var client: StubAuthClient = StubAuthClient.new()
	var entry: IdentityEntry = IdentityEntry.new()
	entry._save_store = store
	entry._service_client = client
	entry._runtime = Prime.new()
	var retained: Dictionary = store.slots[0].duplicate(true)
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的市场交易")
	assert_eq(store.slots[0], retained)
	assert_true(client.requests.is_empty())
	assert_eq(entry._runtime.warning_kind, 0)
	client.free()
	entry.free()


func test_legacy_unconfirmed_snapshots_and_challenge_are_discarded() -> void:
	var store: IdentityStore = IdentityStore.new()
	var entry: IdentityEntry = IdentityEntry.new()
	entry._save_store = store
	var base: Dictionary = Story.initial_progress(0, 2)
	base.parameter.moneyBalance = 100
	var mail: TransactionPreparation = MailRuntime.prepare(base, "mail-send",
		{"recipient_id": "01212345678", "gift": {"kind": "money", "amount": 30}},
		"a".repeat(32), "old_user", "b".repeat(32))
	var rewarded: Dictionary = base.duplicate(true)
	rewarded.inventory["1003"] = 5
	var island: TransactionPreparation = IslandRuntime.prepare(base, rewarded,
		{"id": "b".repeat(32), "service_id": "a".repeat(32), "username": "old_user",
		"island_id": "01123456789", "map": 97, "day": 10,
		"item": {"id": 1003, "count": 5}, "added": true})
	var battle: Dictionary = BattleRuntime.prepare(base, "a".repeat(32), "old_user", "b".repeat(32),
		"opponent", "challenge", 2000000000)
	assert_eq(mail.status, TransactionPreparation.Status.PREPARED)
	assert_eq(island.status, TransactionPreparation.Status.PREPARED)
	assert_true(battle.ok, str(battle.get("error", "")))
	var pending_progresses: Array[Dictionary] = [mail.progress, island.progress, battle.progress]
	for pending_progress: Dictionary in pending_progresses:
		store.slots[0] = pending_progress
		var discarded: TransactionSettlement = entry._discard_legacy_network_state(0,
			pending_progress)
		assert_eq(discarded.status, TransactionSettlement.Status.SETTLED)
		assert_false(discarded.progress.has(MailTransaction.KEY))
		assert_false(discarded.progress.has(IslandTransaction.KEY))
		assert_false(discarded.progress.has(BattleTransaction.KEY))
		assert_false(discarded.progress.has(BattleChallenge.KEY))
		assert_eq(discarded.progress.parameter.moneyBalance, 100)
		assert_false(discarded.progress.inventory.has("1003"))
	entry.free()


func test_pending_legacy_transaction_never_attempts_discard() -> void:
	var store: IdentityStore = IdentityStore.new()
	var original: Dictionary = store.slots[0]
	original.monsters = [{"species": 1, "level": 5, "nativeArguments": [1, 5, 0, 0, 0]}]
	var prepared: TransactionPreparation = MarketRuntime.prepare(original, "market-create",
		{"index": 0, "price": 25}, "a".repeat(32), "old_user", "b".repeat(32))
	assert_eq(prepared.status, TransactionPreparation.Status.PREPARED)
	store.slots[0] = prepared.progress
	store.save_error = ERR_FILE_CANT_WRITE
	var client: StubAuthClient = StubAuthClient.new()
	var entry: IdentityEntry = IdentityEntry.new()
	entry._save_store = store
	entry._service_client = client
	entry._runtime = Prime.new()
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的市场交易")
	assert_true(store.slots[0].has(MarketTransaction.KEY))
	assert_true(client.requests.is_empty())
	assert_eq(entry.auth_error, "")
	client.free()
	entry.free()


func test_invalid_request_emits_one_failure() -> void:
	var client: Node = Client.new()
	var received: Array = []
	client.response_received.connect(func(operation: String, status: int, payload: Variant) -> void:
		received.append([operation, status, payload]))
	assert_false(client.request_json("probe", HTTPClient.METHOD_GET, "invalid"))
	assert_push_error("Invalid service operation or path.")
	assert_eq(received.size(), 1)
	assert_eq(received[0][2]["error"], "invalid_request")
	received.clear()
	assert_false(client.request_json("cancel", HTTPClient.METHOD_DELETE, "/market/123", {}, "bad"))
	assert_push_error("Invalid service operation or path.")
	assert_eq(received.size(), 1)
	assert_eq(received[0][0], "cancel")
	assert_eq(received[0][2]["error"], "invalid_request")
	client.free()


func test_send_only_never_shows_busy_or_delivers_response() -> void:
	var client := Client.new()
	client.base_url = "http://127.0.0.1:1"
	add_child_autofree(client)
	var activity: Array = []
	var responses: Array = []
	client.busy_changed.connect(func(active: bool) -> void: activity.append(active))
	client.response_received.connect(func(operation: String, _status: int, _payload: Variant) -> void:
		responses.append(operation))
	for result: int in [HTTPRequest.RESULT_SUCCESS, HTTPRequest.RESULT_TIMEOUT]:
		assert_true(client.request_json("island-progress", HTTPClient.METHOD_POST,
			"/island/progress", {}, "a".repeat(32), "", "b".repeat(32), true))
		var request: HTTPRequest = client.get_child(-1)
		request.cancel_request()
		request.request_completed.emit(result, 200, PackedStringArray(), "invalid".to_utf8_buffer())
		assert_true(request.is_queued_for_deletion())
	assert_true(activity.is_empty())
	assert_true(responses.is_empty())


func test_request_activity_stays_busy_across_chained_responses() -> void:
	var client: Client = Client.new()
	client.base_url = Client.load_service_config("user://absent-service-config.tres", Entry.DEFAULT_SERVICE_CONFIG_PATH).url
	add_child_autofree(client)
	var activity: Array = []
	client.busy_changed.connect(func(active: bool) -> void: activity.append(active))
	client.response_received.connect(func(operation: String, _status: int, _payload: Variant) -> void:
		if operation == "login":
			client.request_json("mail", HTTPClient.METHOD_GET, "/mail"))
	assert_true(client.request_json("login", HTTPClient.METHOD_GET, "/profile"))
	var first: HTTPRequest = client.get_child(0)
	assert_eq(first.max_redirects, 0)
	first.cancel_request()
	client._on_request_completed(HTTPRequest.RESULT_SUCCESS, 200,
		PackedStringArray(), "{}".to_utf8_buffer(), first)
	assert_eq(activity, [true], "认证后接续业务请求时提示框不闪收")
	var second: HTTPRequest = client.get_child(1)
	second.cancel_request()
	client._on_request_completed(HTTPRequest.RESULT_SUCCESS, 200,
		PackedStringArray(), "{}".to_utf8_buffer(), second)
	assert_eq(activity, [true, false])


func test_freeing_client_clears_request_activity() -> void:
	var client: Client = Client.new()
	client.base_url = Client.load_service_config("user://absent-service-config.tres", Entry.DEFAULT_SERVICE_CONFIG_PATH).url
	add_child(client)
	var activity: Array = []
	client.busy_changed.connect(func(active: bool) -> void: activity.append(active))
	assert_true(client.request_json("mail", HTTPClient.METHOD_GET, "/mail"))
	client.free()
	assert_eq(activity, [true, false], "客户端释放不能遗留等待框")


## 槽号无效是调用方编程错误：只原生报错并返回 false，不伪造状态 0 回包。
func test_invalid_save_slot_reports_natively_without_response() -> void:
	var client: Node = Client.new()
	var received: Array = []
	client.response_received.connect(func(operation: String, _status: int, _payload: Variant) -> void:
		received.append(operation))
	assert_false(client.upload_save(2, {}))
	assert_push_error("Service save slot must be 0 or 1.")
	assert_false(client.download_save(-1))
	assert_push_error("Service save slot must be 0 or 1.")
	assert_eq(received, [])
	client.free()


func test_synchronous_request_failure_is_not_delivered_twice() -> void:
	var entry: FixtureEntry = FixtureEntry.new()
	var client: FailingRequestClient = FailingRequestClient.new()
	client.receiver = entry._on_service_response
	entry._service_client = client
	entry._pending_service_action = {"action": "network-time"}
	entry._send_service_action()
	assert_eq(entry.responses.size(), 1)
	client.free()
	entry.free()


func test_battle_zone_registers_selected_party_before_loading_records() -> void:
	var entry: Entry = Entry.new()
	var client: RecordingClient = RecordingClient.new()
	entry._runtime = Prime.new()
	entry._save_store = BattleTeamStore.new()
	entry._service_client = client
	entry._pending_service_action = {"action": "battle-records", "slot": 0}
	entry._send_service_action()
	assert_eq(client.calls[0], ["battle-team-register", HTTPClient.METHOD_PUT,
		"/battles/team", {"team": [
			{"species": 3, "level": 5, "nativeArguments": [3, 5, 0, -1, 0]},
			{"species": 1, "level": 5, "nativeArguments": [1, 5, 0, -1, 0]}]}])
	entry._on_service_response("battle-team-register", 200, {"registered": true})
	assert_eq(client.calls[1][0], "battle-records")
	entry._pending_service_action.clear()
	entry._on_service_response("battle-team-register", 200, {"registered": true})
	assert_eq(client.calls.size(), 2)
	entry._pending_service_action = {"action": "battle-records", "slot": 0}
	entry._on_service_response("battle-team-register", 400, {"error": "invalid_battle_team"})
	assert_true(entry._pending_service_action.is_empty())
	assert_eq(client.calls.size(), 2, "登记失败不能继续请求战绩")
	client.free()
	entry.free()


func test_auth_failure_preserves_pending_operation() -> void:
	var entry: RoutingEntry = RoutingEntry.new()
	entry._pending_service_action = {"action": "market-create"}
	entry._finish_service_error("credentials_unavailable", "凭据不可用")
	assert_eq(entry.responses[0][0], "market-create")
	assert_eq(entry.responses[0][1], 0)
	entry._pending_service_action = {"action": "island-random"}
	entry._finish_service_error("credentials_unavailable", "凭据不可用")
	assert_eq(entry.responses[1][0], "island-random-list")
	entry.free()


func test_island_entry_does_not_upload_unreadable_save() -> void:
	var entry: FixtureEntry = FixtureEntry.new()
	var client: FailingRequestClient = FailingRequestClient.new()
	entry._service_client = client
	entry._save_store = UnreadableStore.new()
	entry._send_island_entry(0)
	assert_push_error("本地存档无法读取")
	assert_eq(entry.auth_error, "")
	assert_eq(client.requests, 0)
	client.free()
	entry.free()


func test_island_entry_does_not_upload_unsaved_refresh() -> void:
	var entry: FixtureEntry = FixtureEntry.new()
	var client: FailingRequestClient = FailingRequestClient.new()
	var store: UnwritableStore = UnwritableStore.new()
	entry._service_client = client
	entry._save_store = store
	entry._runtime = Prime.new()
	entry._send_island_entry(0)
	assert_push_error("未知岛每日刷新后写盘失败")
	assert_eq(store.save_attempts, 1)
	assert_eq(entry.auth_error, "")
	assert_eq(client.requests, 0)
	client.free()
	entry.free()


func test_island_entry_preserves_save_when_item_catalog_is_empty() -> void:
	var entry: FixtureEntry = FixtureEntry.new()
	var client: FailingRequestClient = FailingRequestClient.new()
	var store: UnwritableStore = UnwritableStore.new()
	entry._service_client = client
	entry._save_store = store
	entry._runtime = Prime.new()
	var previous: GameplayData = AssetCatalog._gameplay_data
	AssetCatalog._gameplay_data = GameplayData.new()
	entry._send_island_entry(0)
	AssetCatalog._gameplay_data = previous
	assert_push_error("未知岛道具数据不可用")
	assert_eq(store.save_attempts, 0)
	assert_eq(entry.auth_error, "")
	assert_eq(client.requests, 0)
	client.free()
	entry.free()


func test_watchdog_emits_one_timeout() -> void:
	var client: Node = Client.new()
	add_child_autofree(client)
	var received: Array = []
	client.response_received.connect(func(operation: String, status: int, payload: Variant) -> void:
		received.append([operation, status, payload]))
	client._requests[4242] = "probe"
	var activity: Array = []
	client.busy_changed.connect(func(active: bool) -> void: activity.append(active))
	client._sync_busy()
	client._watch_timeout(4242, null, 0.01)
	await get_tree().create_timer(0.1, true, false, true).timeout
	assert_eq(received.size(), 1, "超时只回一次")
	assert_eq(str(received[0][0]), "probe", "回的是原请求的操作名")
	assert_eq(int(received[0][1]), 0, "超时的状态码是 0")
	assert_eq(str(received[0][2].get("error", "")), "request_timeout", "错误码是 request_timeout")
	assert_false(client._requests.has(4242), "看门狗把登记清掉了")
	assert_eq(activity, [true, false], "超时后必须收起等待提示")


func test_completed_after_timeout_does_not_emit_again() -> void:
	var client: Node = Client.new()
	add_child_autofree(client)
	var received: Array = []
	client.response_received.connect(func(_operation: String, _status: int, _payload: Variant) -> void:
		received.append(1))
	var request: HTTPRequest = HTTPRequest.new()
	client.add_child(request)
	# 没有登记 = 看门狗已经回过（或被取消），迟到的完成回调不能再回一次。
	client._on_request_completed(HTTPRequest.RESULT_CANT_CONNECT, 0,
		PackedStringArray(), PackedByteArray(), request)
	assert_eq(received.size(), 0, "迟到/取消的完成回调不重复回包")


func test_http_request_timeout_preserves_the_timeout_error() -> void:
	var client: Client = Client.new()
	add_child_autofree(client)
	var received: Array = []
	var activity: Array = []
	client.response_received.connect(func(_operation: String, _status: int, payload: Variant) -> void:
		received.append(payload))
	client.busy_changed.connect(func(active: bool) -> void: activity.append(active))
	var request: HTTPRequest = HTTPRequest.new()
	request.timeout = Client.REQUEST_TIMEOUT_SECONDS
	client.add_child(request)
	client._requests[request.get_instance_id()] = "mail"
	client._sync_busy()
	client._on_request_completed(HTTPRequest.RESULT_TIMEOUT, 0,
		PackedStringArray(), PackedByteArray(), request)
	assert_eq(received[0].error, "request_timeout", "引擎先超时也必须触发超时确认")
	assert_true(str(received[0].message).contains("8"))
	assert_eq(activity, [true, false])


func test_invalid_success_response_is_not_reported_as_success() -> void:
	var client: Node = Client.new()
	add_child_autofree(client)
	var received: Array = []
	client.response_received.connect(func(operation: String, status: int, payload: Variant) -> void:
		received.append([operation, status, payload]))
	for body: String in ["{", "[]", "null"]:
		var request: HTTPRequest = HTTPRequest.new()
		client.add_child(request)
		client._requests[request.get_instance_id()] = "market-prices"
		client._on_request_completed(HTTPRequest.RESULT_SUCCESS, 200,
			PackedStringArray(), body.to_utf8_buffer(), request)
	assert_eq(received.size(), 3)
	for response: Array in received:
		assert_eq(response[1], 0, "无效响应不能保留 HTTP 成功状态")
		assert_eq(response[2].error, "invalid_response")
