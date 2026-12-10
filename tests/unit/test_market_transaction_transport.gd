extends "res://tests/unit/gut_case.gd"

const Client = preload("res://game/field/network/service_client/service_client.gd")


func test_invalid_transaction_identifier_reports_failure() -> void:
	var client := Client.new()
	var received: Array = []
	client.response_received.connect(func(_operation: String, status: int, payload: Variant) -> void:
		received.append([status, payload]))
	assert_false(client.request_json("cancel", HTTPClient.METHOD_DELETE, "/market/123", {}, "bad"))
	assert_push_error("Invalid service operation or path.")
	assert_eq(received.size(), 1)
	assert_eq(received[0][1].error, "invalid_request")
	client.free()
