class_name LocalServiceClient
extends Node
## 兼容服务的 HTTP 客户端；远程服务必须使用 HTTPS，不代表原版在线协议。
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
var trusted_ca: X509Certificate
var _requests: Dictionary = {}
var _busy := false


static func load_service_config(path: String, local_port: String) -> Dictionary:
	if not ResourceLoader.exists(path):
		if FileAccess.file_exists(path):
			return {"ok": false, "error": "无法读取服务器配置。"}
		return configured_base_url("", local_port)
	var config := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if config == null or not config.has_meta("service_url") or \
			not config.get_meta("service_url") is String:
		return {"ok": false, "error": "服务器配置缺少有效的 service_url。"}
	var configured := configured_base_url(config.get_meta("service_url"), local_port)
	if not configured.ok:
		return configured
	var pem: Variant = config.get_meta("trusted_certificate", "")
	if not pem is String:
		return {"ok": false, "error": "服务器证书配置无效。"}
	if not pem.is_empty():
		if not configured.url.begins_with("https://"):
			return {"ok": false, "error": "自定义服务器证书只能用于 HTTPS。"}
		var certificate := X509Certificate.new()
		if certificate.load_from_string(pem) != OK:
			return {"ok": false, "error": "无法读取服务器证书。"}
		configured["trusted_ca"] = certificate
	return configured


static func configured_base_url(configured: String, local_port: String) -> Dictionary:
	var url := configured.strip_edges().trim_suffix("/")
	if url.is_empty():
		var port := 8765
		if not local_port.is_empty():
			if not local_port.is_valid_int() or local_port.to_int() < 1024 or local_port.to_int() > 65535:
				return {"ok": false, "error": "本地服务端口必须在 1024 到 65535 之间。"}
			port = local_port.to_int()
		return {"ok": true, "url": "http://127.0.0.1:%d/api/v1" % port}
	var expression := RegEx.new()
	expression.compile("^(?:https://(?:[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?|\\[[0-9A-Fa-f:]+\\])|http://(?:127\\.0\\.0\\.1|localhost))(?::([0-9]{1,5}))?/api/v1$")
	var matched := expression.search(url)
	if matched == null:
		return {"ok": false, "error": "服务地址必须是 HTTPS，或使用本机 HTTP，并以 /api/v1 结尾。"}
	var port_text := matched.get_string(1)
	if not port_text.is_empty() and (port_text.to_int() < 1 or port_text.to_int() > 65535):
		return {"ok": false, "error": "服务地址端口无效。"}
	return {"ok": true, "url": url.to_lower()}


static func credentials_path(base: String) -> String:
	if base.begins_with("http://127.0.0.1:") or base.begins_with("http://localhost:") or \
			base.begins_with("http://127.0.0.1/") or base.begins_with("http://localhost/"):
		return "user://local-prime-account.cfg"
	return "user://prime-account-%s.cfg" % base.sha256_text()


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
	if trusted_ca != null:
		request.set_tls_options(TLSOptions.client(trusted_ca))
	var timeout := HEALTH_TIMEOUT_SECONDS if operation == "service-health" and \
		base_url.begins_with("http://") else REQUEST_TIMEOUT_SECONDS
	request.body_size_limit = MAX_RESPONSE_BYTES
	request.timeout = timeout
	request.max_redirects = 0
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
		"message": "服务器请求超时（%d 秒）。" % int(timeout),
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
			"message": "服务器连接失败；请检查地址、网络及 HTTPS 证书。",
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
			"message": "服务器返回了无效的 JSON 对象。",
		})
	else:
		var payload: Variant = json.data
		response_received.emit(operation, response_code, payload)
	_sync_busy()
	request.queue_free()
