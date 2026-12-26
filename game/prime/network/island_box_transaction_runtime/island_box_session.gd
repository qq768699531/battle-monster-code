extends RefCounted

const ACTION := "island-box-transaction"
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const TransactionSlot = preload("res://game/save/transaction_slot/transaction_slot.gd")

## 一次野外开箱。锁定触发时的地图、格位、访问日期与账户，认证返回后不能
## 换岛或换槽。已有日志一律保留，不以新的开箱请求覆盖或重发。
const IslandBoxTransaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const IslandBoxRuntime = preload("res://game/prime/network/island_box_transaction_runtime/island_box_transaction_runtime.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")

var live := false
var inflight := false
var _journaled := false
var _request_id := ""
var _slot_index := -1
var _slot: TransactionSlot
var _field: Node2D
var _map_id: int
var _tile: Vector2i
var _interior: bool
var _service_id: String
var _island_id: String
var _day: int
var _username: String


## 服务身份来自进岛回包，不额外探测。通过检查后才锁定现场并请求认证。
func begin(field: Node2D, map_id: int, tile: Vector2i, interior: bool,
		island_id: String, day: int, service_id: String, username: String,
		_service_configuration_error: String) -> Dictionary:
	if field == null or live:
		return {}
	if island_id.is_empty() or day < 0 or not IslandBoxTransaction._hex(service_id, 32):
		push_error("缺少未知岛的身份、访问日期或服务标识，未领取宝箱。")
		return {}
	if not _service_configuration_error.is_empty():
		push_error(_service_configuration_error)
		MessageStack.say_record(Msg.Id.NETWORK_UNREACHABLE)
		return {}
	live = true
	field.set_island_box_pending(true)
	_field = field
	_slot_index = field.story.progress.slot
	_map_id = map_id
	_tile = tile
	_interior = interior
	_island_id = island_id
	_day = day
	_service_id = service_id
	_username = username
	return {"action": ACTION, "slot": _slot_index, "on_auth_failure": _auth_failed}


func _auth_failed(reported: bool) -> Dictionary:
	if not reported:
		push_error("宝箱事务账户认证失败，未创建新账户。")
	return _connection_failed()


## 连接失败不发奖，也不改岛上箱子。只撤销本次请求写入的意图，保留预演前的进度。
## 服务端独占领取；若断线前已被取走，下次领取将返回已开。
func _connection_failed() -> Dictionary:
	if _journaled:
		var saved := _slot.read()
		if saved.get("status") == "ready" and saved.progress.get(
				IslandBoxTransaction.KEY, {}).get("id") == _request_id:
			var base: Dictionary = saved.progress.duplicate(true)
			base.erase(IslandBoxTransaction.KEY)
			_journaled = _slot.commit(base) != OK
	MessageStack.say_record(Msg.Id.NETWORK_UNREACHABLE)
	return _finish()


## 有未确认的领取日志时必须离开现场，防止旧现场存档覆盖日志。
func _finish(warning := "") -> Dictionary:
	var leave_field := _journaled or not warning.is_empty()
	if not leave_field and is_instance_valid(_field):
		_field.set_island_box_pending(false)
	_field = null
	_slot = null
	_slot_index = -1
	_request_id = ""
	_journaled = false
	inflight = false
	live = false
	return {"return_to_title": leave_field, "warning": warning}


## 只有结束会话才返回结果。发送后由回包负责收尾，包括同步返回的传输错误。
func send(target: TransactionSlot, username: String, client: Node) -> Dictionary:
	if not live or inflight:
		return {}
	if target.index != _slot_index:
		return _finish()
	_slot = target
	var pending := _prepare(username)
	if pending.is_empty():
		return _finish()
	inflight = true
	_request_id = pending.id
	client.request_json(ACTION, HTTPClient.METHOD_POST,
		"/islands/%s/box-claim" % pending.island_id.uri_encode(),
		{"map": pending.map, "day": pending.day}, pending.id, "", pending.service_id)
	return {}


func _prepare(username: String) -> Dictionary:
	var saved: Dictionary = _slot.read()
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary:
		push_error("无法读取待确认的宝箱事务。")
		return {}
	if progress.has(IslandBoxTransaction.KEY):
		_journaled = true
		push_error("存档已有待确认的宝箱事务；未发送请求或修改事务。")
		return {}
	if _username.is_empty() or \
			_username != username:
		push_error("当前账户与访问未知岛的账户不匹配。")
		return {}
	var preview: Dictionary = _field.prepare_island_box(progress, _map_id,
		_tile, _interior)
	if not preview.get("ok", false):
		push_error(str(preview.error))
		return {}
	var details := {"id": Crypto.new().generate_random_bytes(16).hex_encode(),
		"service_id": _service_id,
		"username": username,
		"island_id": _island_id, "map": _map_id, "day": _day,
		"item": preview.item, "added": preview.added, "deferred_grant": true}
	var prepared: TransactionPreparation = IslandBoxRuntime.prepare(preview.base, preview.rewarded,
		details)
	if prepared.status != TransactionPreparation.Status.PREPARED:
		return {}
	var save_error: int = _slot.commit(prepared.progress)
	if save_error != OK:
		push_error("无法保存宝箱事务：%s；未发送领取请求。" % error_string(save_error))
		return {}
	_journaled = true
	progress = prepared.progress
	if not IslandBoxTransaction.valid(progress.get(IslandBoxTransaction.KEY)):
		push_error("无法读取待确认的宝箱事务。")
		return {}
	var pending: Dictionary = progress[IslandBoxTransaction.KEY]
	if pending.service_id != _service_id or \
			pending.username != username:
		push_error("宝箱事务的账户或服务身份不匹配。")
		return {}
	return pending


func receive(status: int, payload: Variant,
		event_scripts: EventScripts, confirmed: Callable) -> Dictionary:
	if not inflight:
		return {}
	var warning := _settle(status, payload, event_scripts, confirmed)
	if status == 0 or status >= 500:
		return _connection_failed()
	return _finish(warning)


## 只有回执成功落盘才解除日志保护。返回值只用于显示已有的结算提示。
func _settle(status: int, payload: Variant,
		event_scripts: EventScripts, confirmed: Callable) -> String:
	var saved: Dictionary = _slot.read()
	if saved.get("status") != "ready":
		push_error("无法读取待确认的宝箱事务存档。")
		return ""
	var pending: Dictionary = saved.progress.get(IslandBoxTransaction.KEY, {})
	var box_resources: Object = null
	if status == 200 and pending.get("deferred_grant", false):
		box_resources = WorldResources.new()
		if not box_resources.initialize(AssetCatalog, event_scripts):
			return ""
	if not payload is Dictionary:
		push_error("宝箱事务回执不是对象。")
		return ""
	var settled: TransactionSettlement = IslandBoxRuntime.settle(saved.progress, status,
		payload, box_resources)
	if not _slot.commit_receipt(settled, confirmed, "宝箱"):
		return ""
	_journaled = false
	if status == 409 and settled.result.get("error") == "box_already_opened":
		if is_instance_valid(_field):
			_field.mark_island_box_opened(_map_id, _tile)
		MessageStack.say_record(Msg.Id.ISLAND_BOX_ALREADY_OPENED)
		return ""
	if status >= 400:
		return "宝箱未领取：%s。请重新进入未知岛。" % str(settled.result.get("message", ""))
	if not is_instance_valid(_field) or not _field.finish_island_box(_map_id, _tile, pending.item, pending.added):
		return "宝箱奖励已保存，但野外状态不一致；已返回标题。"
	return ""
