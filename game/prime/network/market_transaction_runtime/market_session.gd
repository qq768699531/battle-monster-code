extends RefCounted

## 市场查询不动存档。写交易先核实服务能力、保存并回读日志，再发送原始请求。
## 只有已确认且成功写盘的回执能刷新槽位和发出获得提示。超时不自动重发。
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const MarketTransactionRuntime = preload("res://game/prime/network/market_transaction_runtime/market_transaction_runtime.gd")

var inflight := false
var _service_id := ""
var _request: Dictionary
var _store: RefCounted
var _slots: Array[Dictionary]


func begin(request: Dictionary, store: RefCounted, slots: Array[Dictionary], client: Node) -> void:
	_request = request
	_store = store
	_slots = slots
	client.request_json("market-service-health", HTTPClient.METHOD_GET, "/health")


func check_health(status: int, payload: Variant) -> bool:
	if _request.is_empty() or not _service_id.is_empty():
		return false
	if status != 200 or not payload is Dictionary or payload.get("market_transactions") != true or \
			not MarketTransaction._hex(payload.get("service_id"), 32):
		push_error("无法确认支持事务恢复的服务，未发送市场交易。")
		return false
	_service_id = payload.service_id
	return true


static func query(request: Dictionary, client: Node) -> void:
	var action := str(request.action)
	match action:
		"market":
			client.request_json("market", HTTPClient.METHOD_GET, "/market")
		"market-prices":
			client.request_json(action, HTTPClient.METHOD_GET,
				"/market/prices?attr=%d" % int(request.get("attr", 1)))
		"market-list":
			client.request_json(action, HTTPClient.METHOD_GET, "/market?%s" %
				_query_string(request))
		"market-mine":
			client.request_json(action, HTTPClient.METHOD_GET, "/market/mine?%s" %
				_query_string(request))


static func _query_string(request: Dictionary) -> String:
	return "page=%d&limit=%d&sort=%d&attr=%d&species=%d" % [
		maxi(1, int(request.get("page", 1))),
		maxi(1, int(request.get("limit", 5))),
		int(request.get("sort", 2)),
		int(request.get("attr", 0)),
		int(request.get("species", -1))]


func send(username: String, client: Node, runtime: Object) -> void:
	if inflight or _service_id.is_empty():
		return
	var slot := int(_request.get("slot", -1))
	var saved: Dictionary = _store.load_slot(slot)
	if saved.get("status") != "ready":
		push_error("无法读取市场交易的存档。")
		return
	var progress: Dictionary = saved.progress
	var action := str(_request.get("action", ""))
	var pending: Variant = progress.get(MarketTransaction.KEY)
	if pending == null:
		var id := Crypto.new().generate_random_bytes(16).hex_encode()
		var prepared: TransactionPreparation = MarketTransactionRuntime.prepare(progress, action,
			_request, _service_id, username, id)
		if prepared.status == TransactionPreparation.Status.TECHNICAL_ERROR:
			return
		if prepared.status == TransactionPreparation.Status.REJECTED:
			runtime.market_runtime.waiting = false
			runtime.network_request_pending = false
			runtime.set_warning(1, prepared.rejection)
			_request.clear()
			return
		var error: int = _store.save(slot, prepared.progress)
		if error != OK:
			push_error("无法保存市场事务：%s；未发送请求。" % error_string(error))
			return
		saved = _store.load_slot(slot)
		if saved.get("status") != "ready":
			push_error("市场事务已写入，但无法重新读取。")
			return
		progress = saved.progress
		pending = progress.get(MarketTransaction.KEY)
	if not MarketTransaction.valid(pending) or pending.action != action or \
			pending.service_id != _service_id or \
			pending.username != username:
		push_error("市场事务的账户或服务身份不匹配，未发送请求。")
		return
	if slot >= 0 and slot < _slots.size():
		_slots[slot] = progress
	var identifier: String = pending.listing_id
	var method := HTTPClient.METHOD_POST
	var path := "/market"
	match action:
		"market-buy":
			path = "/market/%s:buy" % identifier
		"market-collect":
			path = "/market/%s:collect" % identifier
		"market-cancel":
			method = HTTPClient.METHOD_DELETE
			path = "/market/%s" % identifier
	inflight = true
	client.request_json(action, method, path, {}, pending.id,
		pending.body_json, pending.service_id)


func receive(operation: String, status: int, payload: Variant, confirmed: Callable) -> Variant:
	if not inflight or operation != _request.get("action"):
		return null
	var slot := int(_request.get("slot", -1))
	var saved: Dictionary = _store.load_slot(slot)
	if saved.get("status") != "ready":
		push_error("无法读取待确认交易。")
		return null
	if not payload is Dictionary:
		push_error("市场事务回执不是对象。")
		return null
	var settled: TransactionSettlement = MarketTransactionRuntime.settle(saved.progress, status,
		payload)
	if not confirmed.call(settled):
		return null
	var save_error: int = _store.save(slot, settled.progress)
	if save_error != OK:
		push_error("市场回执已确认，但存档写入失败：%s。" % error_string(save_error))
		return null
	inflight = false
	if slot >= 0 and slot < _slots.size():
		_slots[slot] = settled.progress
	RewardGrant.present_effects(settled.gain_effects)
	return settled.result
