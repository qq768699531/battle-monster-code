extends "res://tests/unit/gut_case.gd"

## 本地服务客户端：每个请求必须有且只有一次回包（Web 上浏览器把请求挂住时，
## 没有看门狗会让网络页的 `network_request_pending` 永远不落）。

const Client = preload("res://game/field/network/local_service_client/local_service_client.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")


class StubAuthClient extends Node:
	var registrations: Array = []

	func register(username: String, password: String) -> bool:
		registrations.append({"username": username, "password": password})
		return true


class FixtureEntry extends "res://game/prime/entry/entry.gd":
	var save_result: Error = OK
	var saved_credentials: Dictionary = {}
	var auth_error := ""
	var responses: Array = []

	func _save_local_service_credentials() -> Error:
		if save_result == OK:
			saved_credentials = _local_service_credentials.duplicate()
		return save_result

	func _finish_local_service_error(code: String, _message: String) -> void:
		auth_error = code

	func _on_local_service_response(operation: String, status: int, payload: Variant) -> void:
		responses.append([operation, status, payload])


class RoutingEntry extends "res://game/prime/entry/entry.gd":
	var responses: Array = []

	func _on_local_service_response(operation: String, status: int, payload: Variant) -> void:
		responses.append([operation, status, payload])


class FailingRequestClient extends Node:
	var receiver: Callable
	var requests := 0

	func request_json(operation: String, _method: int, _path: String,
			_body: Dictionary = {}) -> bool:
		requests += 1
		receiver.call(operation, 0, {"error": "request_failed"})
		return false


class UnreadableStore extends RefCounted:
	func load_slot(_slot: int) -> Dictionary:
		return {"status": "error", "error": ERR_FILE_CANT_READ}


class UnwritableStore extends RefCounted:
	var save_attempts := 0

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": Story.initial_progress(0, 2)}

	func save(_slot: int, _progress: Dictionary) -> int:
		save_attempts += 1
		return ERR_FILE_CANT_WRITE


func test_registration_requires_saved_credentials() -> void:
	var entry := FixtureEntry.new()
	var client := StubAuthClient.new()
	entry._local_service_client = client
	entry.save_result = ERR_CANT_CREATE
	entry._register_new_local_account()
	assert_eq(entry.auth_error, "credentials_unavailable")
	assert_true(client.registrations.is_empty(), "保存失败时不创建无法恢复的远端账号")
	assert_true(entry._local_service_credentials.is_empty())
	entry.save_result = OK
	entry._register_new_local_account()
	assert_eq(client.registrations.size(), 1)
	assert_eq(client.registrations[0], entry.saved_credentials, "先保存的凭据与注册使用的一致")
	client.free()
	entry.free()


func test_invalid_request_emits_one_failure() -> void:
	var client: Node = Client.new()
	var received := []
	client.response_received.connect(func(operation: String, status: int, payload: Variant) -> void:
		received.append([operation, status, payload]))
	assert_false(client.request_json("probe", HTTPClient.METHOD_GET, "invalid"))
	assert_push_error("Invalid local service operation or path.")
	assert_eq(received.size(), 1)
	assert_eq(received[0][2]["error"], "invalid_request")
	client.free()


func test_request_activity_stays_busy_across_chained_responses() -> void:
	var client := Client.new()
	add_child_autofree(client)
	var activity: Array = []
	client.busy_changed.connect(func(active: bool) -> void: activity.append(active))
	client.response_received.connect(func(operation: String, _status: int, _payload: Variant) -> void:
		if operation == "login":
			client.request_json("mail", HTTPClient.METHOD_GET, "/mail"))
	assert_true(client.request_json("login", HTTPClient.METHOD_GET, "/profile"))
	var first: HTTPRequest = client.get_child(0)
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
	var client := Client.new()
	add_child(client)
	var activity: Array = []
	client.busy_changed.connect(func(active: bool) -> void: activity.append(active))
	assert_true(client.request_json("mail", HTTPClient.METHOD_GET, "/mail"))
	client.free()
	assert_eq(activity, [true, false], "客户端释放不能遗留等待框")


func test_invalid_save_slot_completes_request() -> void:
	var client: Node = Client.new()
	var received := []
	client.response_received.connect(func(operation: String, _status: int, _payload: Variant) -> void:
		received.append(operation))
	assert_false(client.upload_save(2, {}))
	assert_push_error("Local service save slot must be 0 or 1.")
	assert_false(client.download_save(-1))
	assert_push_error("Local service save slot must be 0 or 1.")
	assert_eq(received, ["upload-save", "download-save"])
	client.free()


func test_synchronous_request_failure_is_not_delivered_twice() -> void:
	var entry := FixtureEntry.new()
	var client := FailingRequestClient.new()
	client.receiver = entry._on_local_service_response
	entry._local_service_client = client
	entry._pending_local_action = {"action": "network-time"}
	entry._send_local_service_action()
	assert_eq(entry.responses.size(), 1)
	client.free()
	entry.free()


func test_auth_failure_preserves_pending_operation() -> void:
	var entry := RoutingEntry.new()
	entry._pending_local_action = {"action": "market-create"}
	entry._finish_local_service_error("credentials_unavailable", "凭据不可用")
	assert_eq(entry.responses[0][0], "market-create")
	assert_eq(entry.responses[0][1], 0)
	entry._pending_local_action = {"action": "island-random"}
	entry._finish_local_service_error("credentials_unavailable", "凭据不可用")
	assert_eq(entry.responses[1][0], "island-random-list")
	entry.free()


func test_island_entry_does_not_upload_unreadable_save() -> void:
	var entry := FixtureEntry.new()
	var client := FailingRequestClient.new()
	entry._local_service_client = client
	entry._save_store = UnreadableStore.new()
	entry._send_island_entry(0)
	assert_eq(entry.auth_error, "local_save_error")
	assert_eq(client.requests, 0)
	client.free()
	entry.free()


func test_island_entry_does_not_upload_unsaved_refresh() -> void:
	var entry := FixtureEntry.new()
	var client := FailingRequestClient.new()
	var store := UnwritableStore.new()
	entry._local_service_client = client
	entry._save_store = store
	entry._runtime = Prime.new()
	entry._send_island_entry(0)
	assert_eq(store.save_attempts, 1)
	assert_eq(entry.auth_error, "local_save_error")
	assert_eq(client.requests, 0)
	client.free()
	entry.free()


func test_island_entry_preserves_save_when_item_catalog_is_empty() -> void:
	var entry := FixtureEntry.new()
	var client := FailingRequestClient.new()
	var store := UnwritableStore.new()
	entry._local_service_client = client
	entry._save_store = store
	entry._runtime = Prime.new()
	var previous: GameplayData = AssetCatalog._gameplay_data
	AssetCatalog._gameplay_data = GameplayData.new()
	entry._send_island_entry(0)
	AssetCatalog._gameplay_data = previous
	assert_eq(store.save_attempts, 0)
	assert_eq(entry.auth_error, "island_content_error")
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
	var request := HTTPRequest.new()
	client.add_child(request)
	# 没有登记 = 看门狗已经回过（或被取消），迟到的完成回调不能再回一次。
	client._on_request_completed(HTTPRequest.RESULT_CANT_CONNECT, 0,
		PackedStringArray(), PackedByteArray(), request)
	assert_eq(received.size(), 0, "迟到/取消的完成回调不重复回包")


func test_http_request_timeout_preserves_the_timeout_error() -> void:
	var client := Client.new()
	add_child_autofree(client)
	var received: Array = []
	var activity: Array = []
	client.response_received.connect(func(_operation: String, _status: int, payload: Variant) -> void:
		received.append(payload))
	client.busy_changed.connect(func(active: bool) -> void: activity.append(active))
	var request := HTTPRequest.new()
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
		var request := HTTPRequest.new()
		client.add_child(request)
		client._requests[request.get_instance_id()] = "market-prices"
		client._on_request_completed(HTTPRequest.RESULT_SUCCESS, 200,
			PackedStringArray(), body.to_utf8_buffer(), request)
	assert_eq(received.size(), 3)
	for response: Array in received:
		assert_eq(response[1], 0, "无效响应不能保留 HTTP 成功状态")
		assert_eq(response[2].error, "invalid_response")
