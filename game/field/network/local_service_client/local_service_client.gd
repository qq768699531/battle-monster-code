class_name LocalServiceClient
extends Node
## 本地兼容服务的 HTTP 客户端；响应经信号交回调用方。
## 这是本机模拟服务，不代表原版在线协议。
## busy_changed 覆盖所有在途请求；回包交给宿主后才更新，认证／重试接续请求不会闪收提示框。

signal response_received(operation: String, status: int, payload: Variant)
signal busy_changed(active: bool)

const DEFAULT_BASE_URL := "http://127.0.0.1:8765/api/v1"
const MAX_RESPONSE_BYTES := 1_048_576
## Web 导出里 `HTTPRequest.timeout` 不一定生效（浏览器把请求挂住时不会回来），
## 所以每个请求另起一个 `SceneTreeTimer` 看门狗：到点取消并回一个超时错误，
## 否则 `network_request_pending` 永远挂着，网络页整页不再接受输入。
const HEALTH_TIMEOUT_SECONDS := 1.0
const REQUEST_TIMEOUT_SECONDS := 8.0

var base_url := DEFAULT_BASE_URL
var token := ""
var _requests: Dictionary = {}
var _busy := false


func _sync_busy() -> void:
	var active := not _requests.is_empty()
	if active != _busy:
		_busy = active
		busy_changed.emit(active)


func _exit_tree() -> void:
	_requests.clear()
	_sync_busy()


func request_json(operation: String, method: int, path: String,
		payload: Dictionary = {}, idempotency_key: String = "",
		encoded_payload: String = "", service_id: String = "") -> bool:
	var encoded_valid := true
	if not encoded_payload.is_empty():
		var parser := JSON.new()
		encoded_valid = method in [HTTPClient.METHOD_POST, HTTPClient.METHOD_PUT, HTTPClient.METHOD_PATCH] \
			and parser.parse(encoded_payload) == OK and parser.data is Dictionary
	if operation.is_empty() or not path.begins_with("/") or path.contains("..") or \
			(not idempotency_key.is_empty() and (idempotency_key.length() != 32 or \
			not idempotency_key.is_valid_hex_number(false) or \
			idempotency_key.to_lower() != idempotency_key)) or not encoded_valid or \
			(idempotency_key.is_empty() != service_id.is_empty()) or \
			(not service_id.is_empty() and (service_id.length() != 32 or \
			not service_id.is_valid_hex_number(false) or service_id.to_lower() != service_id)):
		push_error("Invalid local service operation or path.")
		response_received.emit(operation, 0, {
			"error": "invalid_request", "message": "本地服务请求参数无效。",
		})
		return false
	var request := HTTPRequest.new()
	var timeout := HEALTH_TIMEOUT_SECONDS if operation == "service-health" else REQUEST_TIMEOUT_SECONDS
	request.body_size_limit = MAX_RESPONSE_BYTES
	request.timeout = timeout
	add_child(request)
	var instance_id := request.get_instance_id()
	_requests[instance_id] = operation
	_sync_busy()
	request.request_completed.connect(_on_request_completed.bind(request),
		CONNECT_ONE_SHOT)
	_watch_timeout(instance_id, request, timeout)
	var headers := PackedStringArray(["Accept: application/json"])
	if not idempotency_key.is_empty():
		headers.append("Idempotency-Key: " + idempotency_key)
		headers.append("X-Service-Id: " + service_id)
	var body := ""
	if method in [HTTPClient.METHOD_POST, HTTPClient.METHOD_PUT, HTTPClient.METHOD_PATCH]:
		headers.append("Content-Type: application/json")
		body = encoded_payload if not encoded_payload.is_empty() else JSON.stringify(payload)
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	var error := request.request(base_url + path, headers, method, body)
	if error != OK:
		_requests.erase(instance_id)
		request.queue_free()
		push_error("Could not send local service request: %s" % error_string(error))
		# 发送失败也要回一次：否则宿主的 `network_request_pending` 永远不落（Web 上尤其致命）。
		response_received.emit(operation, 0, {
			"error": "request_failed",
			"message": "无法发送本地服务请求：%s" % error_string(error),
		})
		_sync_busy()
		return false
	return true


func register(username: String, password: String) -> bool:
	return request_json("register", HTTPClient.METHOD_POST, "/auth/register",
		{"username": username, "password": password})


func login(username: String, password: String) -> bool:
	return request_json("login", HTTPClient.METHOD_POST, "/auth/login",
		{"username": username, "password": password})


func logout() -> bool:
	return request_json("logout", HTTPClient.METHOD_POST, "/auth/logout")


func upload_save(slot: int, save: Dictionary) -> bool:
	if slot not in [0, 1]:
		push_error("Local service save slot must be 0 or 1.")
		response_received.emit("upload-save", 0, {
			"error": "invalid_request", "message": "本地存档槽编号无效。",
		})
		return false
	return request_json("upload-save", HTTPClient.METHOD_PUT, "/saves/%d" % slot,
		{"save": save})


func download_save(slot: int) -> bool:
	if slot not in [0, 1]:
		push_error("Local service save slot must be 0 or 1.")
		response_received.emit("download-save", 0, {
			"error": "invalid_request", "message": "本地存档槽编号无效。",
		})
		return false
	return request_json("download-save", HTTPClient.METHOD_GET, "/saves/%d" % slot)


## 看门狗：到点还没回就取消请求并回一个超时错误（每个请求只会回一次）。
func _watch_timeout(instance_id: int, request: HTTPRequest, timeout: float) -> void:
	if not is_inside_tree():
		return
	await get_tree().create_timer(timeout, true, false, true).timeout
	if not _requests.has(instance_id):
		return
	var operation: String = _requests[instance_id]
	_requests.erase(instance_id)
	if is_instance_valid(request):
		request.cancel_request()
		request.queue_free()
	response_received.emit(operation, 0, _timeout_payload(timeout))
	_sync_busy()


func _timeout_payload(timeout: float) -> Dictionary:
	return {
		"error": "request_timeout",
		"message": "本地服务请求超时（%d 秒）。" % int(timeout),
	}


func _on_request_completed(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray, request: HTTPRequest) -> void:
	var instance_id := request.get_instance_id()
	var operation: String = _requests.get(instance_id, "")
	# 看门狗已经回过超时（或请求被取消）：不要再回第二次。
	if operation.is_empty():
		request.queue_free()
		return
	_requests.erase(instance_id)
	if result != HTTPRequest.RESULT_SUCCESS:
		var failure := _timeout_payload(request.timeout) if result == HTTPRequest.RESULT_TIMEOUT else {
			"error": "connection_failed",
			"message": "本地服务连接失败；请先运行 python tools\\local_service\\local_server.py。",
		}
		response_received.emit(operation, 0, failure)
		_sync_busy()
		request.queue_free()
		return
	var json := JSON.new()
	var parse_error := json.parse(body.get_string_from_utf8())
	if parse_error != OK or not json.data is Dictionary:
		response_received.emit(operation, 0, {
			"error": "invalid_response",
			"message": "本地服务返回了无效的 JSON 对象。",
		})
	else:
		var payload: Variant = json.data
		response_received.emit(operation, response_code, payload)
	_sync_busy()
	request.queue_free()
