extends "res://tests/unit/gut_case.gd"

## 本地服务客户端：每个请求必须有且只有一次回包（Web 上浏览器把请求挂住时，
## 没有看门狗会让网络页的 `network_request_pending` 永远不落）。

const Client = preload("res://game/field/network/local_service_client/local_service_client.gd")


func test_watchdog_emits_one_timeout() -> void:
	var client: Node = Client.new()
	add_child_autofree(client)
	var received: Array = []
	client.response_received.connect(func(operation: String, status: int, payload: Variant) -> void:
		received.append([operation, status, payload]))
	client._requests[4242] = "probe"
	client._watch_timeout(4242, null, 0.01)
	await get_tree().create_timer(0.1, true, false, true).timeout
	assert_eq(received.size(), 1, "超时只回一次")
	assert_eq(str(received[0][0]), "probe", "回的是原请求的操作名")
	assert_eq(int(received[0][1]), 0, "超时的状态码是 0")
	assert_eq(str(received[0][2].get("error", "")), "request_timeout", "错误码是 request_timeout")
	assert_false(client._requests.has(4242), "看门狗把登记清掉了")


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
