extends "res://tests/unit/gut_case.gd"

const Client = preload("res://game/field/network/local_service_client/local_service_client.gd")


func test_transaction_identifier_is_sent_on_delete() -> void:
	var server := TCPServer.new()
	assert_eq(server.listen(0, "127.0.0.1"), OK)
	var client := Client.new()
	add_child(client)
	client.base_url = "http://127.0.0.1:%d/api/v1" % server.get_local_port()
	var key := "0123456789abcdef0123456789abcdef"
	assert_true(client.request_json("cancel", HTTPClient.METHOD_DELETE, "/market/123", {}, key))
	var peer: StreamPeerTCP
	for _frame in 120:
		await get_tree().process_frame
		if server.is_connection_available():
			peer = server.take_connection()
			break
	assert_not_null(peer, "请求必须连接到服务端")
	if peer != null:
		var request := ""
		for _frame in 120:
			peer.poll()
			var available := peer.get_available_bytes()
			if available > 0:
				request += peer.get_utf8_string(available)
				if request.contains("\r\n\r\n"):
					break
			await get_tree().process_frame
		assert_true(request.contains("Idempotency-Key: " + key), "取消请求携带原事务标识")
		peer.disconnect_from_host()
	server.stop()
	client.free()


func test_invalid_transaction_identifier_reports_failure() -> void:
	var client := Client.new()
	var received: Array = []
	client.response_received.connect(func(_operation: String, status: int, payload: Variant) -> void:
		received.append([status, payload]))
	assert_false(client.request_json("cancel", HTTPClient.METHOD_DELETE, "/market/123", {}, "bad"))
	assert_push_error("Invalid local service operation or path.")
	assert_eq(received.size(), 1)
	assert_eq(received[0][1].error, "invalid_request")
	client.free()
