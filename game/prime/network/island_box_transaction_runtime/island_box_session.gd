extends RefCounted

## 一次野外开箱。锁定触发时的地图、格位、访问日期与账户，认证返回后不能
## 换岛或换槽。已有日志一律保留，不以新的开箱请求覆盖或重发。
const IslandBoxTransaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const IslandBoxRuntime = preload("res://game/prime/network/island_box_transaction_runtime/island_box_transaction_runtime.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")

var live := false
var inflight := false
var slot := -1
var _field: Node2D
var _map_id: int
var _tile: Vector2i
var _interior: bool
var _service_id: String
var _island_id: String
var _day: int
var _username: String


func begin(field: Node2D, map_id: int, tile: Vector2i, interior: bool,
		island_id: String, day: int, service_id: String, username: String) -> bool:
	if field == null or live:
		return false
	live = true
	field.set_island_box_pending(true)
	_field = field
	slot = field.story.progress.slot
	_map_id = map_id
	_tile = tile
	_interior = interior
	_island_id = island_id
	_day = day
	_service_id = service_id
	_username = username
	if island_id.is_empty() or day < 0 or not IslandBoxTransaction._hex(service_id, 32):
		push_error("缺少未知岛的身份、访问日期或服务标识，未领取宝箱。")
		return false
	return true


func send(store: RefCounted, slots: Array[Dictionary], username: String, client: Node) -> void:
	if not live or inflight:
		return
	var saved: Dictionary = store.load_slot(slot)
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary:
		push_error("无法读取待确认的宝箱事务。")
		return
	if progress.has(IslandBoxTransaction.KEY):
		push_error("存档已有待确认的宝箱事务；未发送请求或修改事务。")
		return
	if _username.is_empty() or \
			_username != username:
		push_error("当前账户与访问未知岛的账户不匹配。")
		return
	var preview: Dictionary = _field.prepare_island_box(progress, _map_id,
		_tile, _interior)
	if not preview.get("ok", false):
		push_error(str(preview.error))
		return
	var details := {"id": Crypto.new().generate_random_bytes(16).hex_encode(),
		"service_id": _service_id,
		"username": username,
		"island_id": _island_id, "map": _map_id, "day": _day,
		"item": preview.item, "added": preview.added, "deferred_grant": true}
	var prepared: TransactionPreparation = IslandBoxRuntime.prepare(preview.base, preview.rewarded,
		details)
	if prepared.status != TransactionPreparation.Status.PREPARED:
		return
	var save_error: int = store.save(slot, prepared.progress)
	if save_error != OK:
		push_error("无法保存宝箱事务：%s；未发送领取请求。" % error_string(save_error))
		return
	progress = prepared.progress
	if slot >= 0 and slot < slots.size():
		slots[slot] = progress
	if not IslandBoxTransaction.valid(progress.get(IslandBoxTransaction.KEY)):
		push_error("无法读取待确认的宝箱事务。")
		return
	var pending: Dictionary = progress[IslandBoxTransaction.KEY]
	if pending.service_id != _service_id or \
			pending.username != username:
		push_error("宝箱事务的账户或服务身份不匹配。")
		return
	inflight = true
	client.request_json("island-box-transaction", HTTPClient.METHOD_POST,
		"/islands/%s/box-claim" % pending.island_id.uri_encode(),
		{"map": pending.map, "day": pending.day}, pending.id, "", pending.service_id)


## null 表示没有可提交的回执。结算完成后返回空串，或需返回标题显示的原因。
func receive(status: int, payload: Variant, store: RefCounted, slots: Array[Dictionary],
		event_scripts: EventScripts, confirmed: Callable) -> Variant:
	if not inflight:
		return null
	var saved: Dictionary = store.load_slot(slot)
	if saved.get("status") != "ready":
		push_error("无法读取待确认的宝箱事务存档。")
		return null
	var pending: Dictionary = saved.progress.get(IslandBoxTransaction.KEY, {})
	var box_resources: Object = null
	if status == 200 and pending.get("deferred_grant", false):
		box_resources = WorldResources.new()
		if not box_resources.initialize(AssetCatalog, event_scripts):
			return null
	if not payload is Dictionary:
		push_error("宝箱事务回执不是对象。")
		return null
	var settled: TransactionSettlement = IslandBoxRuntime.settle(saved.progress, status,
		payload, box_resources)
	if not confirmed.call(settled):
		return null
	var save_error: int = store.save(slot, settled.progress)
	if save_error != OK:
		push_error("宝箱回执已确认，但存档写入失败：%s。" % error_string(save_error))
		return null
	inflight = false
	if slot >= 0 and slot < slots.size():
		slots[slot] = settled.progress
	live = false
	var field := _field
	_field = null
	if status >= 400:
		return "宝箱未领取：%s。请重新进入未知岛。" % str(settled.result.get("message", ""))
	if not is_instance_valid(field) or not field.finish_island_box(_map_id, _tile, pending.item, pending.added):
		return "宝箱奖励已保存，但野外状态不一致；已返回标题。"
	field.set_island_box_pending(false)
	return ""
