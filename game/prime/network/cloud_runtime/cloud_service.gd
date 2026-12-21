extends RefCounted
## 在线存档的请求编排。与普通网络协议共用 HTTP 客户端和存档 ID 分配器，
## 转移凭据与本地提交由 CloudTransfer 管理，页面仅接收结果。

const CloudTransfer = preload("res://game/prime/network/cloud_runtime/cloud_transfer.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")

var _transfer := CloudTransfer.new()
signal receipt_loaded(id: String)
signal completed(outcome: int, id: String)
signal failed(reason: String)
var _save_store: RefCounted
var _service_client: Node
var _configuration_error: String
var _ensure_id: Callable
var _refresh: Callable


func bind(store: RefCounted, client: Node, error: String,
		ensure_id: Callable, refresh: Callable) -> void:
	_save_store = store
	_service_client = client
	_configuration_error = error
	_ensure_id = ensure_id
	_refresh = refresh


func handle(effect: Dictionary) -> void:
	match effect.kind:
		"cloud-open":
			_load_receipt()
		"cloud-receipt-read":
			DirAccess.remove_absolute(CloudTransfer.receipt_path(_save_store.directory, _service_client.base_url))
		"cloud-transfer":
			begin(effect.slot, effect.id)


func receive(operation: String, status: int, payload: Variant) -> void:
	if operation == "cloud-" + _transfer.operation:
		_advance(_transfer.receive(status, payload))


func begin(slot: int, id: String) -> void:
	if not _configuration_error.is_empty():
		failed.emit(_configuration_error)
		return
	var local: Dictionary = _save_store.load_slot(slot)
	if local.status == "error" or not Story.pending_transaction_key(local.progress).is_empty() or \
			(Story.has_network_records(local.progress) and \
			(local.progress.has("networkIdentities") or not local.progress.has("networkId"))):
		completed.emit(CloudTransfer.Outcome.BLOCKED, "")
		return
	var upload := id.is_empty()
	if upload:
		var result: Dictionary = _ensure_id.call(slot)
		if not result.ok:
			failed.emit(result.error)
			return
		id = result.id
	_advance(_transfer.begin(_save_store, _service_client.base_url, slot, id, upload))


func _load_receipt() -> void:
	receipt_loaded.emit(CloudTransfer.pending_id(_save_store.directory, _service_client.base_url))


func _advance(step: Dictionary) -> void:
	if step.has("outcome"):
		_load_receipt()
		_refresh.call()
		completed.emit(step.outcome, step.id)
		return
	_service_client.request_json("cloud-" + step.operation, HTTPClient.METHOD_POST,
		"/cloud/" + step.operation, step.body)
