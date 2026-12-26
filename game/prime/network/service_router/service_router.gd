extends RefCounted
## Prime 联网路由。ServiceClient 负责 HTTP；这里管理待办请求、存档身份、认证和响应分发。
## 交易由各会话结算。只有切场景、刷新选档和呈现页面时回调宿主，不依赖 Entry 或视图节点。

const CloudService = preload("res://game/prime/network/cloud_runtime/cloud_service.gd")
const ServiceClient = preload("res://game/field/network/service_client/service_client.gd")
## 发布者配置优先，否则使用游戏默认服务地址。
const SERVICE_CONFIG_PATH := "res://server-config.tres"
const DEFAULT_SERVICE_CONFIG_PATH := "res://game/prime/entry/default_service_config.tres"
const TransactionSlot = preload("res://game/save/transaction_slot/transaction_slot.gd")
const MarketSession = preload("res://game/prime/network/market_transaction_runtime/market_session.gd")
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const MailTransaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const MailSession = preload("res://game/prime/network/mail_transaction_runtime/mail_session.gd")
const IslandBoxTransaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const IslandProgressTransaction = preload("res://game/save/island_progress_transaction/island_progress_transaction.gd")
const BattleTransaction = preload("res://game/save/battle_transaction/battle_transaction.gd")
const BattleExchange = preload("res://game/prime/network/battle_transaction_runtime/battle_exchange.gd")
const ChallengeReward = preload("res://game/prime/network/battle_transaction_runtime/challenge_reward.gd")
const BattleChallenge = preload("res://game/save/battle_challenge/battle_challenge.gd")
const IslandBoxSession = preload("res://game/prime/network/island_box_transaction_runtime/island_box_session.gd")
const MarketTransactionRuntime = preload("res://game/prime/network/market_transaction_runtime/market_transaction_runtime.gd")
const PENDING_TRANSACTION_LABELS: Dictionary[String, String] = {
	MarketTransaction.KEY: "市场交易",
	IslandBoxTransaction.KEY: "未知岛宝箱",
	BattleTransaction.KEY: "联网对局",
	MailTransaction.KEY: "邮箱交易",
}
const PrimeTitleRuntime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const EventScripts = preload("res://engine/data/event_scripts/event_scripts.gd")

var runtime: PrimeTitleRuntime
var store: RefCounted
var slot_progress: Array[Dictionary] = []
var event_scripts: EventScripts
var active_slot := -1

var open_battle: Callable
var return_to_title: Callable
var refresh_slots: Callable
var page_completed: Callable

var cloud := CloudService.new()
var client: Node
var timeout_message := ""
var account_id := ""
var authenticated_id := ""
var authenticated_slot := -1
var authenticated_service := ""
var pending := {}

var market := MarketSession.new()
var mail := MailSession.new()
var exchange := BattleExchange.new()
var box := IslandBoxSession.new()
var configuration_error := ""

## 当前进的未知岛（岛主编号）：开箱要按它上报（原生包 293 的第一个参数）。
var visited_island := ""
var visit_day := -1
var visit_service := ""
var visit_account := ""


func configure() -> void:
	var service_config := ServiceClient.load_service_config(SERVICE_CONFIG_PATH, DEFAULT_SERVICE_CONFIG_PATH)
	client = ServiceClient.new()
	if service_config.ok:
		client.base_url = service_config.url
		client.trusted_ca = service_config.get("trusted_ca")
	else:
		configuration_error = str(service_config.error)
	runtime.cloud_runtime.bind_service(cloud, runtime)
	cloud.bind(store, client, configuration_error,
		ensure_save_network_id, refresh_slots)
	client.response_received.connect(receive)


func transaction_slot(slot: int) -> TransactionSlot:
	return TransactionSlot.new(store, slot_progress, slot)


## 页面只描述玩家操作，具体请求和所用存档槽由路由层确定。
func action_for_effect(effect: Dictionary) -> Dictionary:
	match effect.kind:
		"local-account":
			return {"action": "profile", "slot": runtime.save_slot_selected}
		"service-detail-action":
			if effect.action.get("kind") == "market-buy":
				return {"action": "market-buy", "slot": runtime.save_slot_selected,
					"id": effect.action.get("id", ""), "price": effect.action.get("price", 0),
					"detail": true}
			return {"action": "detail-action", "slot": runtime.save_slot_selected, "detail": effect.action}
	return effect


func begin(action: Dictionary) -> void:
	if action.has("slot"):
		if slot_network_blocked(int(action.slot)):
			return
	pending = action.duplicate(true)
	mail = MailSession.new()
	market = MarketSession.new()
	exchange = BattleExchange.new()
	if not configuration_error.is_empty():
		push_error(configuration_error)
		return
	if action.get("action") == "battle-challenge":
		var saved: Dictionary = store.load_slot(int(action.get("slot", -1)))
		var progress: Variant = saved.get("progress")
		if progress is Dictionary and progress.has(BattleChallenge.KEY):
			if _handle_existing_challenge(action, progress):
				return
	if action.get("action") == "battle-start":
		exchange.begin(pending, transaction_slot(int(action.get("slot", -1))), client)
		return
	if str(action.get("action", "")) in MarketTransaction.ACTIONS:
		market.begin(pending, transaction_slot(int(action.get("slot", -1))), client)
		return
	if str(action.get("action", "")) in MailTransaction.ACTIONS:
		mail.begin(pending, transaction_slot(int(action.get("slot", -1))), event_scripts, client)
		return
	# 不探 /health、也不尝试拉起服务：直接发请求，连不上就由客户端的看门狗回错误。
	authenticate()


func _discard_legacy_if_needed(slot: int, progress: Dictionary) -> TransactionSettlement:
	if not progress.has("networkIdentities") and \
			(progress.has("networkId") or not Story.has_network_records(progress)):
		var no_effects: Array[Dictionary] = []
		return TransactionSettlement.settled(progress, {}, 0, no_effects)
	var discarded: TransactionSettlement = discard_legacy_network_state(slot, progress)
	if discarded.status == TransactionSettlement.Status.SETTLED and \
			Story.has_network_records(progress):
		runtime.set_warning(1, "旧账户及未确认联网记录已放弃；旧服务上的操作可能已经执行。")
	return discarded


## 旧账户不再接入：仅还原本地预留，未知的服务端结果不当作失败回执；任何不符都是已原生报告的技术错误。
func discard_legacy_network_state(slot: int, progress: Dictionary) -> TransactionSettlement:
	var next: Dictionary = progress.duplicate(true)
	if next.has(MarketTransaction.KEY):
		var abandoned: TransactionSettlement = MarketTransactionRuntime.abandon(next)
		if abandoned.status != TransactionSettlement.Status.SETTLED:
			return abandoned
		next = abandoned.progress
	for key: String in [MailTransaction.KEY, IslandBoxTransaction.KEY,
			BattleTransaction.KEY, BattleChallenge.KEY, "networkIdentities"]:
		next.erase(key)
	if not Story.validate_progress(next, slot):
		return TransactionSettlement.technical_error("无法放弃旧账户的联网记录：存档无效。")
	var error: int = store.save(slot, next)
	if error != OK:
		return TransactionSettlement.technical_error("无法保存旧账户的处理结果：%s。" % error_string(error))
	if slot >= 0 and slot < slot_progress.size():
		slot_progress[slot] = next
	var no_effects: Array[Dictionary] = []
	return TransactionSettlement.settled(next, {}, 0, no_effects)


func finish_error(code: String, message: String) -> void:
	var action := str(pending.get("action", "service"))
	if action == "island-random":
		action = "island-random-list"
	receive(action, 0, {
		"error": code, "message": message,
	})


func _handle_existing_challenge(action: Dictionary, progress: Dictionary) -> bool:
	var challenge: Variant = progress[BattleChallenge.KEY]
	var now := int(Time.get_unix_time_from_system()) + runtime.network_server_time_delta_seconds
	if ChallengeReward.should_show(challenge, now):
		pending.clear()
		runtime.network_request_pending = false
		finish_challenge_reward(int(action.slot), true)
		return true
	if BattleChallenge.valid(challenge) and challenge.completed_at > 0 and \
			Story.island_day(challenge.completed_at) == Story.island_day(now):
		var message := "今天已经完成挑战赛。"
		if not challenge.has("reward"):
			message += "旧记录未保存奖励明细，无法核实此前的发放结果。"
		finish_error("challenge_completed", message)
		return true
	return false


## 登录请求和业务请求都可能认证失败。只通知对应的发起方释放资源，不重发请求。
func _notify_auth_failure(operation: String, reported := true) -> bool:
	if operation != "save-id" and operation != pending.get("action"):
		return false
	var on_failure: Callable = pending.get("on_auth_failure", Callable())
	if not on_failure.is_valid():
		return false
	_apply_service_result(on_failure.call(reported))
	return true


func _apply_service_result(result: Dictionary) -> void:
	if result.is_empty():
		return
	# 会话已自行呈现结果，收起等待窗时不再叠加传输层的超时确认。
	timeout_message = ""
	pending.clear()
	if result.return_to_title:
		return_to_title.call()
	if not result.warning.is_empty():
		runtime.set_warning(1, result.warning)


## 使用所选存档的 ID 连接；切换 ID 或服务时不能复用旧令牌。
func authenticate() -> void:
	var slot := int(pending.get("slot", -1))
	var id_result := ensure_save_network_id(slot)
	if not id_result.ok:
		push_error(id_result.error)
		_notify_auth_failure("save-id")
		return
	account_id = id_result.id
	if slot == authenticated_slot and authenticated_id == account_id and \
			authenticated_service == client.base_url and \
			not client.token.is_empty():
		send()
		return
	client.token = ""
	authenticated_id = ""
	authenticated_service = ""
	authenticated_slot = slot
	client.connect_save_id(account_id)


func ensure_save_network_id(slot: int) -> Dictionary:
	var saved: Dictionary = store.load_slot(slot)
	if saved.get("status") != "ready":
		return {"ok": false, "error": AssetCatalog.text_message(Msg.SOURCE, Msg.Id.SAVE_NETWORK_READ_FAILED)}
	var progress: Dictionary = saved.progress
	if progress.has("networkId"):
		if not progress.networkId is String or not IslandId.is_valid(progress.networkId):
			return {"ok": false, "error": AssetCatalog.text_message(Msg.SOURCE, Msg.Id.SAVE_NETWORK_ID_INVALID)}
		return {"ok": true, "id": progress.networkId}
	if Story.has_network_records(progress):
		return {"ok": false, "error": AssetCatalog.text_message(Msg.SOURCE, Msg.Id.SAVE_NETWORK_ID_PENDING)}
	if active_slot == slot and slot >= 0:
		return {"ok": false, "error": AssetCatalog.text_message(Msg.SOURCE, Msg.Id.SAVE_NETWORK_ID_BUSY)}
	progress["networkId"] = Story.generate_network_id()
	var error: int = store.save(slot, progress)
	if error != OK:
		return {"ok": false, "error": AssetCatalog.text_message(Msg.SOURCE, Msg.Id.SAVE_NETWORK_ID_FAILED) % error_string(error)}
	if slot >= 0 and slot < slot_progress.size():
		slot_progress[slot] = progress
	return {"ok": true, "id": progress.networkId}


func selected_save_id_matches(slot: int) -> bool:
	var saved: Dictionary = store.load_slot(slot)
	return saved.get("status") == "ready" and \
			saved.progress.get("networkId") == account_id


func send() -> void:
	if pending.is_empty():
		return
	var action := str(pending.get("action", "profile"))
	var slot := int(pending.get("slot", 0))
	match action:
		"network-time":
			client.request_json("network-time", HTTPClient.METHOD_GET, "/time")
		"profile":
			client.request_json("profile", HTTPClient.METHOD_GET, "/profile")
		"upload-save":
			var saved: Dictionary = store.load_slot(slot)
			if saved.get("status") == "error":
				push_error("本地存档无法读取，未上传：%s" %
					error_string(int(saved.get("error", ERR_FILE_CANT_READ))))
				return
			client.upload_save(slot, saved.get("progress", {}))
		"download-save":
			client.download_save(slot)
		"mail":
			client.request_json("mail", HTTPClient.METHOD_GET, "/mail")
		"mail-list":
			client.request_json(action, HTTPClient.METHOD_GET, "/mailbox")
		"mail-present":
			client.request_json(action, HTTPClient.METHOD_GET, "/mailbox/present")
		"mail-send", "mail-claim", "mail-delete":
			mail.send(account_id, client, runtime)
		"battle-recovery", "battle-start":
			exchange.send(account_id, runtime.network_server_time_delta_seconds)
		"battle-records", "battle-ranking", "battle-friend-add", "battle-friend-delete", \
				"battle-quick", "battle-ranked", "battle-friendly", "battle-challenge", \
				"battle-target", "battle-log":
			BattleExchange.query(pending, store, client)
		"market", "market-prices", "market-list", "market-mine":
			MarketSession.query(pending, client)
		"market-create", "market-buy", "market-cancel", "market-collect":
			market.send(account_id, client, runtime)
		IslandBoxSession.ACTION:
			_apply_service_result(box.send(transaction_slot(slot), account_id, client))
		"island-random":
			client.request_json("island-random-list", HTTPClient.METHOD_GET,
				"/islands")
		"island-favorites":
			client.request_json("island-favorites", HTTPClient.METHOD_GET,
				"/island/favorites")
		"island-logs":
			client.request_json("island-logs", HTTPClient.METHOD_GET,
				"/island/logs")
		"island-entry":
			send_island_entry(slot)
		"cash":
			client.request_json("cash", HTTPClient.METHOD_GET, "/cash")
		"detail-action":
			send_detail(pending.get("detail", {}))
		_:
			receive(action, 0, {
				"error": "unsupported_action", "message": "此服务操作尚未接入。",
			})


func send_detail(detail: Dictionary) -> void:
	var identifier := str(detail.get("id", ""))
	var island_id := str(detail.get("id", "")).uri_encode()
	var operation := ""
	var path := ""
	var method := HTTPClient.METHOD_POST
	var body := {}
	match str(detail.get("kind", "")):
		"claim-mail":
			operation = "claim-mail"
			path = "/mail/%s" % identifier
		"island-target":
			operation = "island-target"
			path = "/islands/%s" % island_id
			method = HTTPClient.METHOD_GET
		"island-visit":
			operation = "island-visit"
			path = "/islands/%s/visit" % island_id
		"island-favorite-add":
			operation = "island-favorite-add"
			path = "/island/favorites"
			body = {"id": str(detail.get("id", ""))}
		"island-favorite-delete":
			operation = "island-favorite-delete"
			path = "/island/favorites/%s" % island_id
			method = HTTPClient.METHOD_DELETE
		_:
			receive("detail-action", 0, {
				"error": "unsupported_action", "message": "此服务操作尚未接入。",
			})
			return
	client.request_json(operation, method, path, body)


func receive(operation: String, status: int, payload: Variant) -> void:
	if operation.begins_with("cloud-"):
		cloud.receive(operation, status, payload)
		return
	if status == 401:
		push_error("服务操作 %s 认证失败（HTTP 401）。" % operation)
		_notify_auth_failure(operation)
		return
	if operation == "battle-team-register":
		if pending.get("action") != "battle-records":
			return
		var failure := BattleExchange.handle_registration(client, status, payload)
		if failure.is_empty():
			return
		status = failure.status
		payload = failure.payload
		operation = "battle-records"
	# 先保留传输层的超时原因，再让原有失败分支完成事务／页面收尾；不能把不确定交易当作失败回滚。
	if payload is Dictionary and payload.get("error") == "request_timeout":
		timeout_message = str(payload.get("message", "网络请求超时。"))
	if operation == "mail-service-health":
		if mail.check_health(status, payload):
			authenticate()
		return
	if operation in MailTransaction.ACTIONS:
		payload = mail.receive(operation, status, payload, confirm_settlement)
		if payload == null:
			return
	if operation in ["battle-service-health", "battle-service-time", "battle-create-team", "battle-recovery"]:
		match exchange.receive(operation, status, payload, runtime):
			BattleExchange.Next.AUTHENTICATE:
				authenticate()
			BattleExchange.Next.OPEN:
				open_battle.call(exchange.slot)
			BattleExchange.Next.RECORDS:
				# 战果已确认，直接刷新战绩并返回开战前页面，不重新登记队伍。
				pending = {"action": "battle-records", "slot": exchange.slot}
				BattleExchange.request_records(client)
		return
	if operation == IslandBoxSession.ACTION:
		_apply_service_result(box.receive(status, payload, event_scripts, confirm_settlement))
		return
	if operation == "market-service-health":
		if market.check_health(status, payload):
			authenticate()
		return
	if operation in MarketTransaction.ACTIONS:
		payload = market.receive(operation, status, payload, confirm_settlement)
		if payload == null:
			return
	if operation == "save-id":
		if status >= 200 and status < 300 and payload is Dictionary and \
				payload.get("token") is String:
			if not payload.get("user") is Dictionary or \
					payload.user.get("island_id") != account_id:
				push_error("服务器账户编号与存档不一致；联网操作未执行。")
				_notify_auth_failure(operation)
				return
			client.token = payload.token
			authenticated_id = account_id
			authenticated_service = client.base_url
			send()
			return
		if _notify_auth_failure(operation, false):
			return
		if exchange.busy():
			push_error("对局原账户登录失败，未创建新账户。")
			return
		operation = str(pending.get("action", "local-account"))
	elif operation == "download-save" and status >= 200 and status < 300:
		var slot: int = int(pending.get("slot", -1))
		if not payload is Dictionary or store_downloaded_save(slot, payload) != OK:
			return
		payload = {"slot": slot, "downloaded": true}
	var response_slot: int = int(pending.get("slot", -1))
	if operation == "island-entry" and status == 200:
		if not payload is Dictionary or payload.get("id") != account_id or \
				not IslandId.is_valid(account_id):
			push_error("未知岛入口回执与当前存档身份不符，未写入进度。")
			return
		if store_island_entry_points(response_slot, payload) != OK:
			return
	if runtime.scene == PrimeTitleRuntime.NETWORK and runtime.network_request_pending:
		if not payload is Dictionary:
			push_error("Invalid service response: operation=%s status=%d payload=%s" %
				[operation, status, str(payload)])
			return
		var completion: Error = runtime.complete_network_request(operation, int(status), payload)
		if completion != OK:
			return
		pending.clear()
		if operation == "battle-records" and status == 200 and not runtime.network_detail:
			configure_challenge_after_records(response_slot)
		elif operation == "network-time" and status == 200 and not runtime.network_detail:
			finish_challenge_reward(response_slot)
		page_completed.call()
	else:
		pending.clear()


## 下载存档写盘：服务器存档无效、请求期间换档或本地写盘失败都是技术故障，在此原生报告并
## 停在原状态（待发请求不清），不改写成伪造 HTTP 状态交给页面。
func store_downloaded_save(slot: int, payload: Dictionary) -> Error:
	if slot_network_blocked(slot):
		return ERR_UNAVAILABLE
	if not selected_save_id_matches(slot):
		push_error("联网期间所选存档已更换；下载的存档未写入。")
		return ERR_BUSY
	var save_data: Variant = Story.downloaded_progress(payload.get("save"), slot, account_id)
	if not save_data is Dictionary:
		push_error("服务器存档格式无效；本地存档未更改。")
		return ERR_INVALID_DATA
	var save_error: int = store.save(slot, save_data)
	if save_error != OK:
		push_error("下载成功，但写入本地存档失败：%s" % error_string(save_error))
		return ERR_FILE_CANT_WRITE
	refresh_slots.call()
	return OK


## 未知岛入口回包里的标准进度点同步写盘；点数越界、请求期间换档或写盘失败都是技术故障，
## 原生报告并停在原状态，不伪造 422/500 交给未知岛页面。
func store_island_entry_points(slot: int, payload: Dictionary) -> Error:
	var points: float = -1.0
	if payload.get("standard_points") is int or payload.get("standard_points") is float:
		points = float(payload.standard_points)
	if not is_finite(points) or points != floorf(points) or points < 0.0 or \
			points > IslandProgressTransaction.MAX_POINTS:
		push_error("服务器未知岛进度无效，未更新存档：%s" % payload)
		return ERR_INVALID_DATA
	var saved: Dictionary = store.load_slot(slot)
	if saved.get("status") != "ready" or not selected_save_id_matches(slot):
		push_error("联网期间所选存档不可用或已更换；未知岛进度未写入。")
		return ERR_BUSY
	var local_wins := int(saved.progress.parameter.get("islandLocalWins", 0))
	if local_wins > 0 and not payload.has("local_wins"):
		push_warning("旧版服务未同步本地胜场，保留本地未知岛进度。")
		return OK
	var synced: Variant = payload.get("local_wins", 0)
	if not (synced is int or synced is float) or not is_finite(float(synced)) or \
			synced != floorf(synced) or synced < local_wins or synced > IslandProgressTransaction.MAX_LOCAL_WINS:
		push_error("服务器未确认未知岛本地胜场，已保留存档进度。")
		return ERR_INVALID_DATA
	if synced > 0:
		saved.progress.parameter["islandLocalWins"] = int(synced)
	saved.progress.parameter["standardProgressPoints"] = int(points)
	var error: int = store.save(slot, saved.progress)
	if error != OK:
		push_error("未知岛进度保存失败：%s" % error_string(error))
		return ERR_FILE_CANT_WRITE
	if slot >= 0 and slot < slot_progress.size():
		slot_progress[slot] = saved.progress
	return OK


## 联网事务结算的终止闸门：技术错误已在结算处原生报告，这里只停止调用链；
## 业务拒绝（金币不足、包满）按正常业务呈现，待确认事务保持原样，不重试。
func confirm_settlement(settled: TransactionSettlement) -> bool:
	if settled.status == TransactionSettlement.Status.REJECTED:
		runtime.set_warning(1, settled.rejection)
	return settled.status == TransactionSettlement.Status.SETTLED


func configure_challenge_after_records(response_slot: int) -> void:
	var saved: Dictionary = store.load_slot(response_slot)
	var progress: Variant = saved.get("progress")
	var now := int(Time.get_unix_time_from_system()) + runtime.network_server_time_delta_seconds
	if saved.get("status") != "ready" or not progress is Dictionary or \
			not runtime.battle_zone_runtime.configure_challenge(progress, now):
		runtime.set_warning(1, "无法读取挑战赛的今日完成状态。")
	elif BattleChallenge.reward_notice_pending(progress.get(BattleChallenge.KEY)):
		finish_challenge_reward(response_slot)
	elif BattleChallenge.can_continue(progress.get(BattleChallenge.KEY), Story.island_day(now)):
		var zone := runtime.battle_zone_runtime
		if zone.page == zone.Page.TARGET and zone.target_source == zone.Page.CHALLENGE:
			zone.prepare_next_challenge(runtime)


func finish_challenge_reward(slot: int, force_notice := false) -> void:
	if not force_notice and runtime.warning_kind != 0:
		return
	var notice := ChallengeReward.claim(transaction_slot(slot), event_scripts, force_notice)
	if not notice.is_empty():
		runtime.set_warning(1, notice)


## 存档槽被未决联网事务或读档故障锁住时原生报错并返回 true；调用方随即停止，不重报、不进画面。
## 旧账户记录放弃失败已由 `_discard_legacy_if_needed` 原生报告，这里不再重复报告。
func slot_network_blocked(slot: int) -> bool:
	var saved: Dictionary = store.load_slot(slot)
	if saved.get("status") == "error":
		push_error("无法读取存档：%s" % error_string(int(saved.get("error", ERR_FILE_CANT_READ))))
		return true
	if not saved.get("progress", {}) is Dictionary:
		push_error("存档内容无效，无法检查市场交易。")
		return true
	var progress: Dictionary = saved.get("progress", {})
	var transaction_key := Story.pending_transaction_key(progress)
	if not transaction_key.is_empty():
		push_error("该存档有待确认的%s；未发送请求或修改事务。" % PENDING_TRANSACTION_LABELS[transaction_key])
		return true
	if Story.has_network_records(progress) and \
			(progress.has("networkIdentities") or not progress.has("networkId")):
		push_error("旧账户存在未确认联网记录；未发送请求或修改记录。")
		return true
	if saved.get("status") != "ready":
		return false
	var discarded: TransactionSettlement = _discard_legacy_if_needed(slot, progress)
	return discarded.status != TransactionSettlement.Status.SETTLED


func island_day() -> int:
	return Story.island_day(Time.get_unix_time_from_system() +
		float(runtime.network_server_time_delta_seconds))


## Game_saveLOAD → Game_saveNEXT。普通继续和联网入口共用同一刷新日，只处理已占用的槽。
func refresh_saved_island(slot: int, progress: Dictionary, day: int) -> bool:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	if catalog == null or catalog.items.is_empty():
		push_error("未知岛道具数据不可用，无法刷新。")
		return false
	var roll := func(limit: int) -> int: return randi() % maxi(limit, 1)
	if Story.refresh_island(progress, day, catalog.items, roll):
		var error: int = store.save(slot, progress)
		if error != OK:
			push_error("未知岛每日刷新后写盘失败：%s" % error_string(error))
			return false
	return true


## 未知岛进模块：把自己的等级进度当快照发上去（`PUT /island`），回执就是信息卡的数据。
## 等级／本级剩余点数／阈值由 `StoryRuntime.standard_progress` 从存档的标准进度点数折算
## （原生进未知岛菜单时发 `Net_unknown_3REQUEST(nullptr, ParamData.standard_progress+3, 0)`）。
func send_island_entry(slot: int) -> void:
	var saved: Dictionary = store.load_slot(slot)
	# Game_saveNEXT:3–12 空槽也有默认参数，不能据此刷新并创建存档。
	if saved.get("status") == "empty":
		if not pending.is_empty():
			finish_error("empty_slot", "请先创建角色并保存。")
		return
	if saved.get("status") == "error":
		push_error("本地存档无法读取：%s；未上传未知岛资料。" %
			error_string(int(saved.get("error", ERR_FILE_CANT_READ))))
		return
	var progress: Dictionary = saved.get("progress", {})
	var parameter: Variant = progress.get("parameter")
	var points := 0
	var local_wins := 0
	if parameter is Dictionary and parameter.get("standardProgressPoints") is int:
		points = int(parameter.standardProgressPoints)
		local_wins = int(parameter.get("islandLocalWins", 0))
	var level_progress: Dictionary = Story.standard_progress(points)
	var day := island_day()
	if progress.is_empty() or not refresh_saved_island(slot, progress, day):
		return
	var snapshot := {"level": int(level_progress.level),
		"experience": [int(level_progress.point_remainder), int(level_progress.next_level_threshold)],
		"day": day, "stock": progress.get("islandStock", {}),
		"boxes": Story.island_box_bitmap(progress)}
	client.request_json("island-entry", HTTPClient.METHOD_PUT, "/island",
		{"snapshot": snapshot, "boxes": Story.island_box_bitmap(progress),
			"standard_points": points, "local_wins": local_wins})


## 仅持久化访问记录。目标岛的地图状态在野外实例上应用，避免改写本岛。
func save_visit(request: Dictionary) -> int:
	var slot := int(runtime.save_slot_selected)
	if slot not in [0, 1]:
		return ERR_INVALID_PARAMETER
	var saved: Dictionary = store.load_slot(slot)
	if saved.get("status") == "error":
		return int(saved.get("error", ERR_FILE_CANT_READ))
	var progress: Dictionary = saved.get("progress", {})
	if progress.is_empty():
		return ERR_INVALID_DATA
	var island_id: Variant = request.get("island_id")
	var service_id: Variant = request.get("service_id")
	if not island_id is String or not IslandId.is_valid(island_id) or \
			not IslandProgressTransaction._hex(service_id) or \
			progress.get("networkId") != account_id or account_id.is_empty():
		return ERR_INVALID_DATA
	progress["islandVisit"] = {"island_id": island_id, "service_id": service_id}
	return store.save(slot, progress)


## 原生 Online_Basic_List_mKeyPressed:67 到联网时才上传本地累积量。
## 兼容服务用累计胜场去重。只有从网络页进岛的当前会话才逐场上报。
func report_island_progress(field: Node2D, slot: int, map_id: int) -> void:
	if field == null or not Story.is_island_map(map_id):
		return
	var saved: Dictionary = store.load_slot(slot)
	if saved.get("status") != "ready":
		push_error("无法读取存档，未知岛战斗未结算。")
		return
	var local_win := visited_island.is_empty()
	if local_win:
		IslandProgressTransaction.record_local_win(field.story.progress.parameter)
	var progress: Dictionary = field.island_progress_snapshot(saved.progress)
	if progress.is_empty():
		push_error("战斗后野外状态不稳定，无法保存未知岛结算。")
		return
	var error: int = store.save(slot, progress)
	if error != OK:
		push_error("未知岛战斗保存失败：%s；未发送结算。" % error_string(error))
		return
	if local_win:
		return
	if not configuration_error.is_empty():
		push_error(configuration_error)
		return
	var request := {"id": Crypto.new().generate_random_bytes(16).hex_encode(),
		"service_id": visit_service, "username": visit_account,
		"island_id": visited_island, "map": map_id}
	if not IslandProgressTransaction.valid(request) or visit_account != account_id or \
			progress.get("networkId") != visit_account:
		push_error("缺少未知岛访问身份，无法结算。")
		return
	client.request_json("island-progress", HTTPClient.METHOD_POST,
		"/island/progress", {"island_id": visited_island, "map": map_id},
		request.id, "", visit_service, true)


func report_battle_result(slot: int) -> void:
	pending = {"action": "battle-recovery", "slot": slot}
	runtime.network_request_pending = true
	exchange.begin(pending, transaction_slot(slot), client)


func open_island_box(field: Node2D, map_id: int, tile: Vector2i, interior: bool) -> void:
	var action := box.begin(field, map_id, tile, interior, visited_island,
		visit_day, visit_service, visit_account,
		configuration_error)
	if not action.is_empty():
		pending = action
		authenticate()


func battle_view_started() -> void:
	exchange.view_started()
	pending.clear()


func set_visit(request: Dictionary) -> void:
	visited_island = str(request.get("island_id", ""))
	visit_day = int(request.get("island_day", -1))
	visit_service = str(request.get("service_id", ""))
	visit_account = "" if request.is_empty() else account_id
