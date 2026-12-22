extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Prime = preload("res://tests/unit/prime_presented_context.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")
const MailTransaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const BattleTransaction = preload("res://game/save/battle_transaction/battle_transaction.gd")
const IslandBoxTransaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const PrimeViewScene = preload("res://game/prime/startup/prime_view/prime_view.tscn")
const SERVICE := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const USER := "01123456789"
const LISTING := "cccccccccccccccc"


class FixtureStore extends RefCounted:
	var progress: Dictionary
	var save_error := OK
	var saves := 0

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, value: Dictionary) -> int:
		saves += 1
		if save_error != OK:
			return save_error
		progress = value.duplicate(true)
		return OK


class FixtureClient extends Node:
	var on_request: Callable
	var token := "token"
	var base_url := "https://service.example/api/v1"
	var requests: Array = []

	func request_json(operation: String, method: int, path: String, body: Dictionary = {},
			key: String = "", encoded: String = "", service_id: String = "") -> bool:
		if on_request.is_valid():
			on_request.call(operation)
		requests.append({"operation": operation, "method": method, "path": path,
			"body": body, "key": key, "encoded": encoded, "service_id": service_id})
		return true


class FixtureMessages extends Control:
	var pushed: Array = []

	func push(icon_frame: int, text: String) -> void:
		pushed.append([icon_frame, text])


class FixtureAudio extends Node:
	func apply_settings(_host: Node, _settings: Dictionary) -> void:
		pass


class FixtureEntry extends "res://game/prime/entry/entry.gd":
	var last_paint: Dictionary = {}

	func _render(paint: Dictionary) -> void:
		last_paint = paint


func _monster(species: int) -> Dictionary:
	return {"species": species, "level": 5, "nativeArguments": [species, 5, 0, 0, 0]}


func _entry(store: FixtureStore, client: FixtureClient) -> FixtureEntry:
	store.progress["networkId"] = USER
	var entry: FixtureEntry = FixtureEntry.new()
	entry._save_store = store
	entry._service_client = client
	entry._audio = FixtureAudio.new()
	entry.add_child(entry._audio)
	entry._service_island_id = USER
	entry._service_slot = 0
	entry._authenticated_id = store.progress.networkId
	entry._authenticated_service = client.base_url
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	return entry


func _health(entry: Node, service := SERVICE) -> void:
	entry._on_service_response("market-service-health", 200,
		{"market_transactions": true, "service_id": service})


func _receipt(pending: Dictionary, result: Dictionary) -> Dictionary:
	return {"transaction_id": pending.id, "service_id": SERVICE, "result": result}


func test_network_entry_reports_pending_transactions_without_replay() -> void:
	for key: String in [Transaction.KEY, MailTransaction.KEY, BattleTransaction.KEY,
			IslandBoxTransaction.KEY]:
		var store: FixtureStore = FixtureStore.new()
		store.progress = Story.initial_progress(0, 2)
		store.progress[key] = {"id": "preserve"}
		var client: FixtureClient = FixtureClient.new()
		var entry: FixtureEntry = _entry(store, client)
		var original: Dictionary = store.progress.duplicate(true)
		entry._pending_service_action = {"action": "existing"}
		entry._begin_service_action({"action": "network-time", "slot": 0})
		assert_push_error("待确认的")
		assert_eq(client.requests.size(), 0)
		assert_eq(store.saves, 0)
		assert_eq(store.progress, original)
		assert_eq(entry._pending_service_action, {"action": "existing"})
		store.progress.erase("networkId")
		store.progress["networkIdentities"] = {"old": "account"}
		original = store.progress.duplicate(true)
		entry._begin_service_action({"action": "network-time", "slot": 0})
		assert_push_error("待确认的")
		assert_eq(client.requests.size(), 0)
		assert_eq(store.saves, 0)
		assert_eq(store.progress, original)
		entry.free()
		client.free()


func test_invalid_query_response_preserves_request_without_presenting_error() -> void:
	for operation: String in ["market-prices", "island-favorites", "market-list", "mail-list"]:
		var store: FixtureStore = FixtureStore.new()
		store.progress = Story.initial_progress(0, 2)
		var client: FixtureClient = FixtureClient.new()
		var entry: FixtureEntry = _entry(store, client)
		entry._runtime.scene = Prime.NETWORK
		entry._runtime.network_request_pending = true
		entry._runtime.market_runtime.waiting = true
		entry._pending_service_action = {"action": operation, "slot": 0}
		if operation == "market-list":
			entry._on_service_response(operation, 200, "malformed")
			assert_push_error("Invalid service response: operation=market-list")
		else:
			entry._on_service_response(operation, 200, {})
		if operation == "market-prices":
			assert_push_error("市场数量响应格式无效")
		elif operation == "island-favorites":
			assert_push_error("未知岛列表响应格式无效")
		elif operation == "mail-list":
			assert_push_error("邮件列表响应无效")
		assert_eq(entry._pending_service_action, {"action": operation, "slot": 0})
		assert_true(entry._runtime.network_request_pending)
		assert_true(entry._runtime.market_runtime.pending_error.is_empty())
		assert_true(entry._runtime.island_runtime.pending_error.is_empty())
		assert_true(entry.last_paint.is_empty())
		assert_true(client.requests.is_empty())
		entry.free()
		client.free()


func test_lost_reply_retains_transaction_without_replay() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.monsters = [_monster(1), _monster(2)]
	store.progress.partyOrder = [0]
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	entry._begin_service_action({"action": "market-create", "slot": 0, "index": 1, "price": 25})
	assert_eq(client.requests.back().operation, "market-service-health")
	_health(entry)
	assert_eq(client.requests.back().operation, "market-create")
	var pending: Dictionary = store.progress[Transaction.KEY]
	var sent: Dictionary = client.requests.back()
	assert_eq(sent.key, pending.id)
	assert_eq(sent.encoded, pending.body_json)
	assert_eq(store.progress.monsters.size(), 1, "先保存事务再发送")
	entry._on_service_response("market-create", 0, {"error": "request_timeout"})
	assert_push_error("市场事务回执无法确认")
	assert_true(entry._market.inflight)
	assert_eq(entry._runtime.warning_kind, 0)
	assert_true(store.progress.has(Transaction.KEY), "不确定回包不能回滚")
	entry.free()

	var resumed: FixtureEntry = _entry(store, client)
	var request_count: int = client.requests.size()
	resumed._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的市场交易")
	assert_eq(resumed._runtime.warning_kind, 0)
	assert_eq(store.progress[Transaction.KEY], pending)
	assert_eq(client.requests.size(), request_count)
	assert_eq(store.progress.monsters.size(), 1)
	resumed.free()
	client.free()


func test_failed_initial_save_never_sends_market_request() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.monsters = [_monster(1)]
	store.save_error = ERR_FILE_CANT_WRITE
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	entry._begin_service_action({"action": "market-create", "slot": 0, "index": 0, "price": 25})
	_health(entry)
	assert_push_error("无法保存市场事务")
	assert_eq(entry._runtime.warning_kind, 0)
	assert_eq(client.requests.size(), 1, "事务不能持久化时不发送交易")
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(store.progress.monsters.size(), 1)
	entry.free()
	client.free()


func test_market_preparation_distinguishes_invalid_request_from_insufficient_money() -> void:
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.parameter.moneyBalance = 0
	var client: FixtureClient = FixtureClient.new()
	var entry: FixtureEntry = _entry(store, client)
	entry._runtime.network_request_pending = true
	entry._runtime.market_runtime.waiting = true
	entry._begin_service_action({"action": "market-create", "slot": 0, "index": "bad", "price": 25})
	_health(entry)
	assert_push_error("出售精灵下标或价格类型无效")
	assert_true(entry._runtime.network_request_pending)
	assert_true(entry._runtime.market_runtime.waiting)
	assert_eq(entry._pending_service_action.action, "market-create")
	assert_eq(entry._runtime.warning_kind, 0)
	assert_eq(store.saves, 0)
	entry.free()
	client.free()

	store = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.parameter.moneyBalance = 0
	client = FixtureClient.new()
	entry = _entry(store, client)
	entry._runtime.network_request_pending = true
	entry._runtime.market_runtime.waiting = true
	entry._begin_service_action({"action": "market-buy", "slot": 0,
		"id": LISTING, "price": 25})
	_health(entry)
	assert_eq(entry._runtime.warning_kind, 1)
	assert_false(entry._runtime.network_request_pending)
	assert_false(entry._runtime.market_runtime.waiting)
	assert_true(entry._pending_service_action.is_empty())
	assert_eq(store.saves, 0)
	assert_eq(client.requests.size(), 1)
	entry.free()
	client.free()


## 动画在 tick 之间结束；走真实价格窗、逻辑帧、事务写盘和宿主回包，不能手动排出请求绕过 tick。
func test_sale_animation_survives_the_next_tick_and_settles_once() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.monsters = [_monster(1), _monster(2)]
	store.progress.partyOrder = [0]
	var client: FixtureClient = autofree(FixtureClient.new())
	var at_publish := []
	client.on_request = func(operation: String) -> void:
		if operation == "market-create":
			at_publish.append(store.load_slot(0).progress)
	var entry: Node = autofree(_entry(store, client))
	var context: RefCounted = entry._runtime
	entry._prime_view = context.view
	context.scene = Prime.NETWORK
	context._notices[Prime.NETWORK] = []
	context.save_slot_selected = 0
	context.market_read_progress = func() -> Dictionary: return store.progress.duplicate(true)
	var market: Object = context.market_runtime
	market.open_market(context)
	context.window_state = 4
	context.present_view()
	market.dispatch(context, TouchCode.Key.OK)
	context.advance_phases(0.25)
	context.tick(0.0)
	context.advance_phases(0.25)
	assert_eq(market.page, market.Page.SELL_ITEM)
	var page: Node = context.view.market_sell_item
	page.price_transition_finished.connect(func(opened: bool) -> void:
		market.finish_price_transition(context, opened))
	market.dispatch(context, TouchCode.Key.OK)
	for _frame in range(60):
		var tick: Dictionary = context.tick(1.0 / 60.0)
		page.present(tick.paint)
		page.price_dialog.window.advance_transition(1.0 / 60.0)
		await get_tree().process_frame
		if market.sell_price_transition == market.PriceTransition.NONE:
			break
	assert_eq(market.sell_price_transition, market.PriceTransition.NONE)
	assert_eq(market.sell_substate, market.SellSubstate.PRICE)
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, 102)
	market.dispatch(context, 105)
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, TouchCode.Key.OK)
	var requests := 0
	for _frame in range(60):
		var tick: Dictionary = context.tick(1.0 / 60.0)
		for effect: Dictionary in tick.effects:
			if effect.get("action") == "market-create":
				requests += 1
				entry._begin_service_action(effect)
		page.present(tick.paint)
		page.price_dialog.window.advance_transition(1.0 / 60.0)
		await get_tree().process_frame
		if requests > 0 and not page.price_dialog.is_active():
			break
	context.window_state = 0
	page.present(context._paint(0.0))
	page.hide()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(requests, 1, "收窗后上架请求必须跨过 tick 清理，且只发送一次")
	if requests != 1:
		return
	_health(entry)
	assert_eq(client.requests.back().operation, "market-create")
	var pending: Dictionary = store.progress[Transaction.KEY]
	assert_eq(at_publish.size(), 1)
	assert_eq(at_publish[0].monsters, [_monster(1)])
	assert_eq(at_publish[0][Transaction.KEY].removed_monster, _monster(2))
	var listing := {"id": LISTING, "status": "active", "seller": USER, "price": 25,
		"monster": pending.removed_monster}
	entry._on_service_response("market-create", 201, _receipt(pending, {"listing": listing}))
	assert_false(market.waiting or context.network_request_pending,
		"真实宿主结算后退出等待，页面恢复输入")
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(store.progress.monsters.size(), 1, "精灵只取出一次")
	assert_true(context.tick(0.0).effects.is_empty(), "结算后不重复提交")


func test_cancel_receipt_refresh_starts_once_and_restores_input() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.monsters = [_monster(1)]
	store.progress.partyOrder = [0]
	var client: FixtureClient = autofree(FixtureClient.new())
	var entry: Node = autofree(_entry(store, client))
	var view: Node = PrimeViewScene.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog), view.last_error)
	entry._prime_view = view
	var context: RefCounted = entry._runtime
	context.scene = Prime.NETWORK
	context._notices[Prime.NETWORK] = []
	context.market_read_progress = func() -> Dictionary: return store.progress.duplicate(true)
	var market: Object = context.market_runtime
	market.open_market(context)
	market.page = market.Page.SELL_LIST
	market.my_rows = [{"id": LISTING, "status": "active", "price": 25}]
	market.my_total = 1
	context.window_state = 4
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.2)
	context.key_repeat(TouchCode.Pad.LEFT, 1)
	context.tick(0.0)
	context.key_repeat(TouchCode.Key.OK, 1)
	var accepted: Dictionary = context.tick(0.02)
	assert_true(accepted.effects.is_empty(), "确认取消在收框完成前不发交易")
	assert_true(context.tick(0.2).effects.is_empty(), "播放器推进关闭时仍不提前发交易")
	accepted = context.tick(0.0)
	assert_eq(accepted.effects.size(), 1, "关闭完成后确认取消只发出一份交易")
	if accepted.effects.size() != 1:
		return
	entry._begin_service_action(accepted.effects[0])
	_health(entry)
	assert_eq(client.requests.back().operation, "market-cancel")
	var pending: Dictionary = store.progress[Transaction.KEY]
	entry._on_service_response("market-cancel", 200, _receipt(pending, {"listing": {
		"id": LISTING, "status": "cancelled", "seller": USER, "price": 25,
		"monster": _monster(2)}}))
	assert_false(store.progress.has(Transaction.KEY), "成功回执先完成持久化")
	assert_eq(context.warning_kind, 0, "快速回包也要等确认框收完，不能叠加两扇提示窗")
	assert_eq(client.requests.back().operation, "market-mine", "回包后立即启动列表刷新")
	assert_true(context.tick(0.2).effects.is_empty(), "刷新请求不能在下一帧重复发送")
	entry._on_service_response("market-mine", 200,
		{"total": 0, "page": 1, "limit": 6, "listings": []})
	assert_true(context.tick(0.2).effects.is_empty(), "刷新不能重复发送取消或查询请求")
	assert_false(market.waiting or context.network_request_pending)
	assert_eq(store.progress.monsters.size(), 2, "取消的精灵只回袋一次")
	context.tick(0.2)
	assert_eq([context.modal_state, context.warning_kind, context.warning_state],
		[0, 1, 4], "确认框关闭后保留取消成功提示，不被列表刷新跳过")
	assert_eq(context.warning_text, "取消出售成功。")
	context.key_repeat(TouchCode.Key.BACK, 1)
	context.tick(0.2)
	assert_eq(market.page, market.Page.SELL_LIST, "返回键先关闭成功提示，不透传给列表")
	context.tick(0.0)
	assert_eq(context.warning_kind, 0)
	context.tick(0.2)
	assert_eq(context.warning_kind, 0, "成功提示确认后不重复弹出")
	context.key_repeat(TouchCode.Key.BACK, 1)
	context.tick(0.2)
	context.tick(0.0)
	assert_eq(market.page, market.Page.LIST, "空列表仍能正常返回，不再卡住")


func test_buy_cancel_and_collect_save_only_verified_results() -> void:
	var previous: Node = MessageStack.active
	var messages := FixtureMessages.new()
	MessageStack.active = messages
	for action in ["market-buy", "market-cancel", "market-collect"]:
		messages.pushed.clear()
		var store := FixtureStore.new()
		store.progress = Story.initial_progress(0, 2)
		store.progress.parameter.moneyBalance = 100
		var client := FixtureClient.new()
		var entry := _entry(store, client)
		entry._begin_service_action({"action": action, "slot": 0, "id": LISTING, "price": 25})
		_health(entry)
		var pending: Dictionary = store.progress[Transaction.KEY]
		assert_eq(client.requests.back().key, pending.id)
		var monster := _monster(2)
		monster["nickname"] = 2
		var listing := {"id": LISTING, "status": "sold", "seller": USER, "buyer": USER,
			"price": 25, "monster": monster, "collected": true}
		if action == "market-cancel":
			listing.status = "cancelled"
		entry._on_service_response(action, 200, _receipt(pending, {"listing": listing}))
		assert_false(store.progress.has(Transaction.KEY))
		if action == "market-buy":
			assert_eq(Story.money_of(store.progress), 75)
			assert_eq(store.progress.monsters.size(), 1)
			var definition: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(2)
			var names: Dictionary = AssetCatalog.text_messages("common/item_mon.dat")
			assert_eq(messages.pushed.size(), 1, "购买成功后提示获得精灵")
			assert_eq(messages.pushed[0][0], AssetCatalog.ball_icon_frames()[definition.attribute_group - 1])
			assert_true(str(messages.pushed[0][1]).contains(str(names[definition.name_record])))
			assert_true(str(messages.pushed[0][1]).begins_with(RewardGrant.MONSTER_GRADE_COLORS[definition.attribute_entry]))
			assert_true(str(messages.pushed[0][1]).contains(AssetCatalog.text_message(
				Msg.SOURCE, Msg.Id.NICKNAME_PREFIX + 2)))
		elif action == "market-cancel":
			assert_eq(store.progress.monsters.size(), 1)
			assert_eq(messages.pushed.size(), 0)
		else:
			assert_eq(Story.money_of(store.progress), 125)
			assert_eq(messages.pushed.size(), 1, "收取货款后提示获得金币")
			assert_eq(messages.pushed[0][0], -1)
			assert_eq(messages.pushed[0][1], AssetCatalog.text_message(Msg.SOURCE,
				Msg.Id.PSEUDO_ITEM_OBTAINED) % [AssetCatalog.text_message(Msg.SOURCE,
				Msg.Id.MONEY_LABEL), 25])
		entry.free()
		client.free()
	MessageStack.active = previous
	messages.free()


func test_buy_notice_is_not_shown_or_replayed_after_save_failure() -> void:
	var previous: Node = MessageStack.active
	var messages := FixtureMessages.new()
	MessageStack.active = messages
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.parameter.moneyBalance = 100
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	entry._begin_service_action({"action": "market-buy", "slot": 0, "id": LISTING, "price": 25})
	_health(entry)
	var pending: Dictionary = store.progress[Transaction.KEY]
	var listing := {"id": LISTING, "status": "sold", "seller": USER, "buyer": USER,
		"price": 25, "monster": _monster(2)}
	store.save_error = ERR_FILE_CANT_WRITE
	entry._on_service_response("market-buy", 200, _receipt(pending, {"listing": listing}))
	assert_push_error("市场回执已确认，但存档写入失败")
	assert_eq(messages.pushed.size(), 0, "存档失败不提示获得")
	assert_eq(entry._slot_progress[0], store.progress, "写盘失败时缓存仍指向待确认进度")
	assert_true(store.progress.has(Transaction.KEY))
	store.save_error = OK
	var request_count: int = client.requests.size()
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的市场交易")
	assert_eq(client.requests.size(), request_count)
	assert_eq(store.progress[Transaction.KEY], pending)
	assert_eq(store.progress.monsters.size(), 0)
	assert_eq(messages.pushed.size(), 0)
	entry.free()
	client.free()
	MessageStack.active = previous
	messages.free()


func test_rejected_buy_does_not_announce_a_monster() -> void:
	var previous: Node = MessageStack.active
	var messages: FixtureMessages = FixtureMessages.new()
	MessageStack.active = messages
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.parameter.moneyBalance = 100
	var client: FixtureClient = FixtureClient.new()
	var entry: FixtureEntry = _entry(store, client)
	entry._begin_service_action({"action": "market-buy", "slot": 0, "id": LISTING, "price": 25})
	_health(entry)
	var pending: Dictionary = store.progress[Transaction.KEY]
	entry._on_service_response("market-buy", 409,
		_receipt(pending, {"error": "listing_closed", "message": "商品已售出"}))
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(store.progress.monsters.size(), 0)
	assert_eq(messages.pushed.size(), 0, "失败回执不提示获得")
	entry.free()
	client.free()
	MessageStack.active = previous
	messages.free()


func test_invalid_listing_receipt_preserves_pending_transaction() -> void:
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	store.progress.parameter.moneyBalance = 100
	var client: FixtureClient = FixtureClient.new()
	var entry: FixtureEntry = _entry(store, client)
	entry._begin_service_action({"action": "market-buy", "slot": 0, "id": LISTING, "price": 25})
	_health(entry)
	var pending: Dictionary = store.progress[Transaction.KEY].duplicate(true)
	entry._on_service_response("market-buy", 409,
		_receipt(pending, {"error": "invalid_listing", "message": "invalid stored listing"}))
	assert_push_error("市场事务技术错误")
	assert_true(entry._market.inflight)
	assert_eq(store.progress[Transaction.KEY], pending)
	assert_true(entry._runtime.network_result.is_empty())
	entry.free()
	client.free()


func test_collect_notice_is_not_shown_or_replayed_after_save_failure() -> void:
	var previous: Node = MessageStack.active
	var messages := FixtureMessages.new()
	MessageStack.active = messages
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	entry._begin_service_action({"action": "market-collect", "slot": 0, "id": LISTING})
	_health(entry)
	var pending: Dictionary = store.progress[Transaction.KEY]
	var listing := {"id": LISTING, "status": "sold", "seller": USER, "price": 25,
		"monster": _monster(2), "collected": true}
	store.save_error = ERR_FILE_CANT_WRITE
	entry._on_service_response("market-collect", 200, _receipt(pending, {"listing": listing}))
	assert_push_error("市场回执已确认，但存档写入失败")
	assert_eq(messages.pushed.size(), 0, "写盘失败不提示金币")
	assert_eq(Story.money_of(store.progress), 0)
	store.save_error = OK
	var request_count: int = client.requests.size()
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的市场交易")
	assert_eq(client.requests.size(), request_count)
	assert_eq(store.progress[Transaction.KEY], pending)
	assert_eq(Story.money_of(store.progress), 0)
	assert_eq(messages.pushed.size(), 0)
	entry.free()
	client.free()
	MessageStack.active = previous
	messages.free()
