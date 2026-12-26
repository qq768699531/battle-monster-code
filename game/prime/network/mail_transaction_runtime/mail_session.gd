extends RefCounted

const TransactionSlot = preload("res://game/save/transaction_slot/transaction_slot.gd")

## 单次邮箱交易。ServiceRouter 处理账户认证，邮箱负责先落盘再发请求、
## 确认回执后再发布奖励。超时保留日志，由 ServiceRouter 的槽位检查阻止重发。
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const MailTransaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const MailTransactionRuntime = preload("res://game/prime/network/mail_transaction_runtime/mail_transaction_runtime.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")

var inflight := false
var _service_id := ""
var _action: Dictionary
var _slot: TransactionSlot
var event_scripts: EventScripts


func begin(action: Dictionary, target: TransactionSlot, scripts: EventScripts,
		client: Node) -> void:
	_action = action
	_slot = target
	event_scripts = scripts
	client.request_json("mail-service-health", HTTPClient.METHOD_GET, "/health")


func check_health(status: int, payload: Variant) -> bool:
	if _action.is_empty() or not _service_id.is_empty():
		return false
	if status != 200 or not payload is Dictionary or payload.get("mail_transactions") != true or \
			not MarketTransaction._hex(payload.get("service_id"), 32):
		push_error("无法确认支持事务恢复的邮箱服务，未发送交易。")
		return false
	_service_id = payload.service_id
	var paid_required := int(_action.get("price", 0)) > 0
	if paid_required and payload.get("mail_paid_gifts") != true:
		push_error("服务不支持要求付款的邮件交易，未发送请求。")
		return false
	return true


func send(username: String, client: Node, runtime: Object) -> void:
	var saved: Dictionary = _slot.read()
	if saved.get("status") != "ready":
		push_error("无法读取邮箱事务的存档。")
		return
	var progress: Dictionary = saved.progress
	var action := str(_action.get("action", ""))
	var pending: Variant = progress.get(MailTransaction.KEY)
	if pending == null:
		var resources: Object = null
		var gift: Variant = _action.get("gift")
		if gift is Dictionary and (action == "mail-claim" and gift.get("kind") != "money" or \
				action == "mail-send" and gift.get("kind") == "monster"):
			resources = WorldResources.new()
			if not resources.initialize(AssetCatalog, event_scripts):
				return
		var id := Crypto.new().generate_random_bytes(16).hex_encode()
		var prepared: TransactionPreparation = MailTransactionRuntime.prepare(progress, action,
			_action, _service_id, username, id, resources)
		if prepared.status == TransactionPreparation.Status.TECHNICAL_ERROR:
			return
		if prepared.status == TransactionPreparation.Status.REJECTED:
			runtime.network_request_pending = false
			runtime.set_warning(1, prepared.rejection)
			_action.clear()
			return
		progress = _slot.write_journal(prepared.progress, "邮箱")
		if progress.is_empty():
			return
		pending = progress.get(MailTransaction.KEY)
	if not MailTransaction.valid(pending) or pending.action != action or \
			pending.service_id != _service_id or \
			pending.username != username:
		push_error("邮箱事务的账户或服务身份不匹配，未发送请求。")
		return
	_slot.publish(progress)
	var path := "/mailbox"
	if action != "mail-send":
		var endpoint := "delete"
		if action == "mail-claim":
			endpoint = "claim"
		path += "/%s/%s" % [pending.mail_id, endpoint]
	inflight = true
	client.request_json(action, HTTPClient.METHOD_POST, path, {}, pending.id,
		pending.body_json, pending.service_id)


func receive(operation: String, status: int, payload: Variant, confirmed: Callable) -> Variant:
	if not inflight or operation != _action.get("action"):
		return null
	var saved: Dictionary = _slot.read()
	if saved.get("status") != "ready":
		push_error("无法读取邮箱事务存档。")
		return null
	var claim_resources: Object = null
	var pending_mail: Variant = saved.progress.get(MailTransaction.KEY)
	if _mail_claim_needs_resources(status, pending_mail):
		claim_resources = WorldResources.new()
		if not claim_resources.initialize(AssetCatalog, event_scripts):
			return null
	if not payload is Dictionary:
		push_error("邮箱事务回执不是对象。")
		return null
	var settled: TransactionSettlement = MailTransactionRuntime.settle(saved.progress, status,
		payload, claim_resources)
	if not _slot.commit_receipt(settled, confirmed, "邮箱"):
		return null
	inflight = false
	RewardGrant.present_effects(settled.gain_effects)
	return settled.result


static func _mail_claim_needs_resources(status: int, pending_mail: Variant) -> bool:
	if status != 200 or not pending_mail is Dictionary or not pending_mail.get("deferred_claim", false):
		return false
	var body: Variant = JSON.parse_string(str(pending_mail.get("body_json", "")))
	return body is Dictionary and body.get("gift") is Dictionary and body.gift.get("kind") != "money"
