extends RefCounted

## 联网对局的请求顺序与存档日志。开始对局和上报战果都先确认服务，
## 挑战赛还须校时。只接受当前步骤对应的回执，重复登记不能再创建一次对局。
## 画面交接与场内战斗由入口和 BattleSession 负责。
const SaveData = preload("res://game/save/save_data/save_data.gd")
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const BattleTransaction = preload("res://game/save/battle_transaction/battle_transaction.gd")
const BattleTransactionRuntime = preload("res://game/prime/network/battle_transaction_runtime/battle_transaction_runtime.gd")

const PrimeTitleRuntime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")

enum Phase { IDLE, HEALTH, TIME, AUTH, TEAM, RECEIPT, OPENING }
enum Next { WAIT, AUTHENTICATE, OPEN, RECORDS }

var phase := Phase.IDLE
var slot := -1
var _request: Dictionary
var _store: RefCounted
var _slots: Array[Dictionary]
var _client: Node
var _service_id := ""
var _username := ""


func begin(request: Dictionary, store: RefCounted, slots: Array[Dictionary], client: Node) -> void:
	_request = request.duplicate(true)
	slot = int(request.get("slot", -1))
	_store = store
	_slots = slots
	_client = client
	phase = Phase.HEALTH
	_client.request_json("battle-service-health", HTTPClient.METHOD_GET, "/health")


func busy() -> bool:
	return phase != Phase.IDLE


func view_started() -> void:
	phase = Phase.IDLE


func receive(operation: String, status: int, payload: Variant, runtime: PrimeTitleRuntime) -> Next:
	match operation:
		"battle-service-health":
			if phase == Phase.HEALTH:
				return _check_health(status, payload)
		"battle-service-time":
			if phase == Phase.TIME:
				return _check_time(status, payload, runtime)
		"battle-create-team":
			if phase == Phase.TEAM:
				if status != 200 or not payload is Dictionary or payload.get("registered") != true:
					push_error("出战队伍登记失败；对局日志已保留。")
					return Next.WAIT
				_send_create()
		"battle-recovery":
			if phase == Phase.RECEIPT:
				return _settle(status, payload)
	return Next.WAIT


func _check_health(status: int, payload: Variant) -> Next:
	var saved: Dictionary = _store.load_slot(slot)
	var progress: Variant = saved.get("progress")
	if status != 200 or not payload is Dictionary or payload.get("battle_encounters") != true or \
			not MarketTransaction._hex(payload.get("service_id"), 32) or \
			saved.get("status") != "ready" or not progress is Dictionary:
		push_error("无法确认对局所属的服务，存档未更改。")
		return Next.WAIT
	if _request.action != "battle-start" and (not BattleTransaction.valid(progress.get(BattleTransaction.KEY)) or \
			progress[BattleTransaction.KEY].service_id != payload.service_id):
		push_error("对局所属的服务不匹配，存档未更改。")
		return Next.WAIT
	_service_id = payload.service_id
	var pending: Variant = progress.get(BattleTransaction.KEY)
	if _request.get("mode") == "challenge" or \
			(BattleTransaction.valid(pending) and pending.mode == "challenge"):
		phase = Phase.TIME
		_client.request_json("battle-service-time", HTTPClient.METHOD_GET, "/time")
		return Next.WAIT
	phase = Phase.AUTH
	return Next.AUTHENTICATE


func _check_time(status: int, payload: Variant, runtime: PrimeTitleRuntime) -> Next:
	var timestamp: Variant = null
	if payload is Dictionary:
		timestamp = payload.get("server_time")
	if status != 200 or not (timestamp is int or timestamp is float) or \
			not is_finite(float(timestamp)) or timestamp != int(timestamp) or \
			timestamp <= 0 or timestamp > 2147483647:
		push_error("无法确认服务器时间，挑战赛进度未更改。")
		return Next.WAIT
	runtime.network_server_time_delta_seconds = int(timestamp) - int(Time.get_unix_time_from_system())
	phase = Phase.AUTH
	return Next.AUTHENTICATE


func send(username: String, time_delta: int) -> void:
	if phase != Phase.AUTH:
		return
	_username = username
	var saved: Dictionary = _store.load_slot(slot)
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary:
		push_error("无法读取待确认的对局。")
		return
	if _request.action == "battle-start" and not progress.has(BattleTransaction.KEY):
		var prepared := BattleTransactionRuntime.prepare(progress, _service_id,
			_username,
			Crypto.new().generate_random_bytes(16).hex_encode(),
			str(_request.get("opponent", "")), str(_request.get("mode", "")),
			int(Time.get_unix_time_from_system()) + time_delta)
		if not prepared.ok:
			push_error(str(prepared.error))
			return
		var error: int = _store.save(slot, prepared.progress)
		if error != OK:
			push_error("无法保存对局日志：%s；未发送对局请求。" % error_string(error))
			return
		progress = prepared.progress
		if slot >= 0 and slot < _slots.size():
			_slots[slot] = progress
	if not BattleTransaction.valid(progress.get(BattleTransaction.KEY)):
		push_error("无法读取待确认的对局。")
		return
	var pending: Dictionary = progress[BattleTransaction.KEY]
	if pending.service_id != _service_id or \
			pending.username != _username:
		push_error("对局的账户或服务身份不匹配。")
		return
	if pending.phase == "create":
		phase = Phase.TEAM
		_client.request_json("battle-create-team", HTTPClient.METHOD_PUT,
			"/battles/team", {"team": SaveData.party_monsters(progress)})
		return
	var method: int = HTTPClient.METHOD_GET
	var body := {}
	if pending.phase == "result":
		method = HTTPClient.METHOD_POST
		body = {"username": pending.username, "result": pending.result}
	phase = Phase.RECEIPT
	_client.request_json("battle-recovery", method,
		"/battles/encounters/" + pending.id, body,
		pending.id, "", pending.service_id)


func _send_create() -> void:
	var saved: Dictionary = _store.load_slot(slot)
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary or \
			not BattleTransaction.valid(progress.get(BattleTransaction.KEY)):
		push_error("无法读取待创建的对局。")
		return
	var pending: Dictionary = progress[BattleTransaction.KEY]
	if pending.phase != "create" or pending.service_id != _service_id or \
			pending.username != _username:
		push_error("待创建对局的账户或服务身份不匹配。")
		return
	phase = Phase.RECEIPT
	_client.request_json("battle-recovery", HTTPClient.METHOD_PUT,
		"/battles/encounters/" + pending.id,
		{"username": pending.username, "opponent": pending.opponent, "mode": pending.mode},
		pending.id, "", pending.service_id)


func _settle(status: int, payload: Variant) -> Next:
	var saved: Dictionary = _store.load_slot(slot)
	if saved.get("status") != "ready":
		push_error("无法读取待确认的对局。")
		return Next.WAIT
	var pending: Variant = saved.progress.get(BattleTransaction.KEY)
	if not BattleTransaction.valid(pending):
		push_error("对局日志无效。")
		return Next.WAIT
	if pending.phase == "active":
		if not BattleTransactionRuntime.matches_active(saved.progress, status, payload):
			push_error("服务器对局快照不匹配，存档未更改。")
			return Next.WAIT
		phase = Phase.OPENING
		return Next.OPEN
	var confirmed: Dictionary
	if pending.phase == "create":
		confirmed = BattleTransactionRuntime.activate(saved.progress, status, payload)
	else:
		confirmed = BattleTransactionRuntime.acknowledge(saved.progress, status, payload)
	if not confirmed.ok:
		push_error(str(confirmed.error))
		return Next.WAIT
	var save_error: int = _store.save(slot, confirmed.progress)
	if save_error != OK:
		push_error("对局回执已确认，但存档写入失败：%s。" % error_string(save_error))
		return Next.WAIT
	if slot >= 0 and slot < _slots.size():
		_slots[slot] = confirmed.progress
	if pending.phase == "create":
		phase = Phase.OPENING
		return Next.OPEN
	phase = Phase.IDLE
	return Next.RECORDS


## 进入区域先登记队伍，战果提交后则直接刷新战绩。登记错误沿用战绩页的失败处理。
static func request_records(client: Node) -> void:
	client.request_json("battle-records", HTTPClient.METHOD_GET, "/battles/records")


static func handle_registration(client: Node, status: int, payload: Variant) -> Dictionary:
	if status == 200 and payload is Dictionary and payload.get("registered") == true:
		request_records(client)
		return {}
	if status == 200:
		return {"status": 0, "payload": {"error": "invalid_response", "message": "出战队伍登记响应无效。"}}
	return {"status": status, "payload": payload}


static func query(request: Dictionary, store: RefCounted, client: Node) -> void:
	var action := str(request.action)
	match action:
		"battle-records":
			_register_team(int(request.get("slot", 0)), store, client)
		"battle-ranking":
			client.request_json(action, HTTPClient.METHOD_GET, "/ranking")
		"battle-friend-add":
			client.request_json(action, HTTPClient.METHOD_POST,
				"/friends", {"username": str(request.get("username", ""))})
		"battle-friend-delete":
			client.request_json(action, HTTPClient.METHOD_DELETE,
				"/friends/" + str(request.get("username", "")).uri_encode())
		"battle-quick", "battle-ranked", "battle-friendly", "battle-challenge":
			client.request_json(action, HTTPClient.METHOD_GET,
				"/battles/opponents?mode=" + action.trim_prefix("battle-"))
		"battle-target":
			client.request_json(action, HTTPClient.METHOD_GET,
				"/battles/teams/" + str(request.get("username", "")).uri_encode())
		"battle-log":
			client.request_json(action, HTTPClient.METHOD_GET, "/battles/records")


## 原版进入战斗区域前上传出战三格；这里先保存原始存档记录，战斗初始化另负责恢复能力值。
static func _register_team(slot: int, store: RefCounted, client: Node) -> void:
	var saved: Dictionary = store.load_slot(slot)
	if saved.get("status") != "ready":
		push_error("无法读取出战队伍的存档。")
		return
	var team := SaveData.party_monsters(saved.progress)
	client.request_json("battle-team-register", HTTPClient.METHOD_PUT,
		"/battles/team", {"team": team})
