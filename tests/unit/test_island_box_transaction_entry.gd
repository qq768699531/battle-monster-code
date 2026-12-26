extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const StackScene = preload("res://engine/ui/message_stack/message_stack.tscn")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Transaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const BoxRuntime = preload("res://game/prime/network/island_box_transaction_runtime/island_box_transaction_runtime.gd")
const SETTLED: TransactionSettlement.Status = TransactionSettlement.Status.SETTLED
const TECHNICAL: TransactionSettlement.Status = TransactionSettlement.Status.TECHNICAL_ERROR


class FixtureStore extends RefCounted:
	var progress: Dictionary
	var save_error: int = OK
	var saves: int = 0

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, value: Dictionary) -> int:
		saves += 1
		if save_error != OK:
			return save_error
		progress = value.duplicate(true)
		return OK


class FixtureClient extends Node:
	var token: String = "token"
	var base_url: String = "https://service.example/api/v1"
	var requests: Array = []

	func connect_save_id(island_id: String) -> bool:
		requests.append({"operation": "save-id", "id": island_id})
		return true

	func request_json(operation: String, method: int, path: String, body: Dictionary = {},
			key: String = "", encoded: String = "", service_id: String = "") -> bool:
		requests.append({"operation": operation, "method": method, "path": path, "body": body,
			"key": key, "encoded": encoded, "service_id": service_id})
		return true


class FixtureStory extends RefCounted:
	var progress: Dictionary = {"slot": 0}


class FixtureField extends Node2D:
	var story: FixtureStory = FixtureStory.new()
	var focused: bool = true
	var completed: int = 0
	var opened := false

	func mark_island_box_opened(_map: int, _tile: Vector2i) -> void:
		opened = true

	func set_island_box_pending(value: bool) -> void:
		focused = not value

	func prepare_island_box(saved: Dictionary, _map: int, _tile: Vector2i,
			_interior: bool) -> Dictionary:
		var rewarded: Dictionary = saved.duplicate(true)
		rewarded.inventory["1003"] = 5
		# 访问岛屿的开箱状态只更新现场，预演沿用原槽记录。
		return {"ok": true, "base": saved, "rewarded": rewarded,
			"item": {"id": 1003, "count": 5}, "added": true}

	func finish_island_box(_map: int, _tile: Vector2i, _item: Dictionary, _added: bool) -> bool:
		completed += 1
		return true


class FixtureEntry extends Entry:
	var returned_to_title: bool = false

	func _return_to_title() -> void:
		returned_to_title = true
		_field = null


func _entry(store: FixtureStore, client: Node) -> Node:
	store.progress["networkId"] = "01123456789"
	if store.progress.has(Transaction.KEY):
		store.progress[Transaction.KEY].reward_progress["networkId"] = store.progress.networkId
	var entry: FixtureEntry = FixtureEntry.new()
	entry._save_store = store
	entry._service_client = client
	entry._service_island_id = store.progress.networkId
	entry._service_slot = 0
	entry._authenticated_id = store.progress.networkId
	entry._authenticated_service = client.base_url
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	return entry


func _prepared() -> Dictionary:
	var base: Dictionary = Story.initial_progress(0, 2)
	var rewarded: Dictionary = base.duplicate(true)
	rewarded.inventory["1003"] = 5
	var details: Dictionary = {"id": "a".repeat(32), "service_id": "b".repeat(32),
		"username": "01123456789", "island_id": "01123456789", "map": 97, "day": 10,
		"item": {"id": 1003, "count": 5}, "added": true}
	var prepared: TransactionPreparation = BoxRuntime.prepare(base, rewarded, details)
	assert_eq(prepared.status, TransactionPreparation.Status.PREPARED)
	return prepared.progress


func test_session_validates_before_locking_and_ignores_duplicate_requests() -> void:
	var stack := StackScene.instantiate()
	add_child_autofree(stack)
	var session := Entry.IslandBoxSession.new()
	var field := FixtureField.new()
	var island := "01123456789"
	var service := "b".repeat(32)
	assert_true(session.begin(field, 97, Vector2i.ZERO, false, island, -1,
		service, island, "").is_empty())
	assert_push_error("缺少未知岛的身份、访问日期或服务标识，未领取宝箱。")
	assert_true(session.begin(field, 97, Vector2i.ZERO, false, island, 10,
		service, island, "服务配置不可用").is_empty())
	assert_push_error("服务配置不可用")
	assert_eq(stack.slot_at(0).get("text"), "无法连接服务器。")
	stack.clear_all()
	assert_true(field.focused)
	assert_false(session.live)
	var action := session.begin(field, 97, Vector2i.ZERO, false, island, 10,
		service, island, "")
	assert_false(field.focused)
	assert_true(session.begin(field, 98, Vector2i.ONE, false, island, 10,
		service, island, "").is_empty())
	assert_false(field.focused)
	var result: Dictionary = action.on_auth_failure.call(true)
	assert_true(field.focused)
	assert_false(session.live)
	assert_eq(result, {"return_to_title": false, "warning": ""})
	field.free()


func test_live_existing_journal_stops_without_reset_or_replay() -> void:
	var store: FixtureStore = FixtureStore.new()
	store.progress = _prepared()
	var client: FixtureClient = FixtureClient.new()
	var entry: Node = _entry(store, client)
	var field: FixtureField = FixtureField.new()
	field.focused = false
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	var original: Dictionary = store.progress.duplicate(true)
	entry._on_island_box_requested(97, Vector2i(1, 2), false)
	assert_push_error("存档已有待确认的宝箱事务")
	assert_false(entry._box.live)
	assert_false(field.focused)
	assert_true(entry.returned_to_title)
	assert_true(entry._pending_service_action.is_empty())
	assert_eq(store.progress, original)
	assert_eq(store.saves, 0)
	assert_eq(client.requests.size(), 0)
	field.free()
	entry.free()
	client.free()


func test_pending_journal_is_not_replayed_and_receipts_are_validated() -> void:
	var store: FixtureStore = FixtureStore.new()
	store.progress = _prepared()
	var client: FixtureClient = FixtureClient.new()
	var entry: Node = _entry(store, client)
	var pending: Dictionary = store.progress[Transaction.KEY]
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的未知岛宝箱")
	assert_true(client.requests.is_empty())
	assert_eq(store.progress[Transaction.KEY], pending)
	var receipt: Dictionary = {"transaction_id": pending.id, "service_id": "c".repeat(32),
		"result": {"island_id": pending.island_id, "map": 97, "day": 10, "boxes": 1}}
	assert_eq(BoxRuntime.settle(store.progress, 200, receipt).status, TECHNICAL)
	assert_push_error("未知岛宝箱回执无法确认")
	receipt.service_id = pending.service_id
	var settled: TransactionSettlement = BoxRuntime.settle(store.progress, 200, receipt)
	assert_eq(settled.status, SETTLED)
	assert_eq(int(settled.progress.inventory["1003"]), 5)
	assert_true(store.progress.has(Transaction.KEY), "协议预演不得修改实际存档")
	assert_eq(BoxRuntime.settle(settled.progress, 200, receipt).status, TECHNICAL)
	assert_push_error("未知岛宝箱事务存档无效")
	entry.free()
	client.free()


func test_live_claim_persists_before_sending_and_before_awarding() -> void:
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client: FixtureClient = FixtureClient.new()
	var entry: Node = _entry(store, client)
	var field: FixtureField = FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	entry._on_island_box_requested(97, Vector2i(1, 2), false)
	assert_false(field.focused)
	assert_true(store.progress.has(Transaction.KEY))
	assert_false(store.progress.inventory.has("1003"))
	assert_eq(field.completed, 0)
	var pending: Dictionary = store.progress[Transaction.KEY]
	assert_eq(client.requests.back().key, pending.id)
	assert_eq(client.requests.size(), 1, "开箱只发送一次领取请求，不额外探测")
	assert_eq(entry._pending_service_action.action, Entry.IslandBoxSession.ACTION)
	assert_eq(client.requests.back().service_id, entry._current_island_service_id)
	entry._on_service_response("profile", 401, {"error": "unauthorized"})
	assert_push_error("服务操作 profile 认证失败")
	assert_true(entry._box.inflight, "其他请求认证失败不能中断开箱")
	assert_false(entry.returned_to_title)
	var receipt: Dictionary = {"transaction_id": pending.id, "service_id": pending.service_id,
		"result": {"island_id": pending.island_id, "map": 97, "day": 10, "boxes": 1}}
	entry._on_service_response("island-box-transaction", 200, receipt)
	assert_false(store.progress.has(Transaction.KEY))
	assert_eq(int(store.progress.inventory["1003"]), 5)
	assert_eq(store.progress.openedBoxes, [])
	assert_eq(field.completed, 1)
	assert_true(field.focused)
	assert_true(entry._pending_service_action.is_empty())
	entry._pending_service_action = {"action": "profile"}
	entry._on_service_response("island-box-transaction", 200, receipt)
	assert_eq(field.completed, 1)
	assert_eq(entry._pending_service_action, {"action": "profile"}, "迟到回执不能清除下一次请求")
	field.free()
	entry.free()
	client.free()


func test_auth_failure_unlocks_field_and_allows_retry() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	client.token = ""
	var entry := _entry(store, client)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = store.progress.networkId
	for status: int in [0, 401]:
		entry._on_island_box_requested(97, Vector2i.ZERO, false)
		assert_false(field.focused)
		assert_eq(client.requests.back().operation, "save-id")
		entry._on_service_response("save-id", status, {})
		assert_push_error("宝箱事务账户认证失败，未创建新账户。" if status == 0 else
			"服务操作 save-id 认证失败（HTTP 401）。")
		assert_true(field.focused)
		assert_false(entry._box.live)
		assert_true(entry._pending_service_action.is_empty())
		assert_eq(store.saves, 0)
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	entry._on_service_response("save-id", 200, {"token": "token",
		"user": {"island_id": store.progress.networkId}})
	assert_eq(client.requests.back().operation, "island-box-transaction")
	assert_eq(store.saves, 1)
	field.free()
	entry.free()
	client.free()


## 无头模式没有 frame_post_draw，和等待窗用例一样推进实际窗口动画。
func _settle_overlay(overlay: Control) -> void:
	for step in range(5):
		overlay._box.window.advance_transition(1.0)
		await get_tree().process_frame


func test_box_timeout_closes_connecting_window_and_uses_stack_without_confirmation() -> void:
	var stack := StackScene.instantiate()
	add_child_autofree(stack)
	var overlay := BusyFixtureScene.instantiate()
	add_child_autofree(overlay)
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := ServiceClient.new()
	client.base_url = "http://127.0.0.1:1/api/v1"
	client.token = "token"
	add_child_autofree(client)
	var entry := _entry(store, client)
	entry._busy_overlay = overlay
	client.busy_changed.connect(entry._on_network_busy_changed)
	client.response_received.connect(entry._on_service_response)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01987654321"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = store.progress.networkId
	for login in [false, true]:
		if login:
			client.token = ""
		stack.clear_all()
		entry._on_island_box_requested(97, Vector2i.ZERO, false)
		var request: HTTPRequest = client.get_child(-1)
		request.cancel_request()
		await _settle_overlay(overlay)
		assert_true(overlay.is_active() and overlay.is_busy())
		assert_eq(overlay.message_text(), "连接中...")
		assert_true(overlay._box.body_text().begins_with("连接中..."))
		assert_false(field.focused)
		request.request_completed.emit(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), PackedByteArray())
		assert_push_error("宝箱事务账户认证失败" if login else "未知岛宝箱回执无法确认")
		await _settle_overlay(overlay)
		assert_eq(overlay.message_text(), "")
		assert_false(overlay.is_active(), "超时提示不应再弹需要确认的窗口")
		assert_eq(stack.slot_at(0).get("text"), "无法连接服务器。")
		assert_eq(stack.count(), 1)
		assert_true(field.focused)
		assert_false(entry.returned_to_title)
		assert_false(store.progress.has(Transaction.KEY))
		if overlay.is_active():
			break
	field.free()
	entry.free()


func test_connection_failure_unlocks_without_grant_and_allows_retry() -> void:
	var stack := StackScene.instantiate()
	add_child_autofree(stack)
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01987654321"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = store.progress.networkId
	var original := store.progress.duplicate(true)
	for response: Array in [[0, "connection_failed"], [0, "request_timeout"],
			[503, "unavailable"], [401, "unauthorized"]]:
		stack.clear_all()
		entry._on_island_box_requested(97, Vector2i.ZERO, false)
		assert_false(field.focused)
		if not store.progress.has(Transaction.KEY):
			fail_test("无法重新发起开箱")
			break
		var pending: Dictionary = store.progress[Transaction.KEY]
		entry._on_service_response("island-box-transaction", response[0], {"error": response[1]})
		assert_push_error("认证失败" if response[0] == 401 else "未知岛宝箱回执无法确认")
		assert_eq(stack.slot_at(0).get("text"), "无法连接服务器。")
		assert_eq(stack.count(), 1)
		assert_true(field.focused)
		assert_false(field.opened)
		assert_false(entry.returned_to_title)
		assert_true(entry._pending_service_action.is_empty())
		entry._on_service_response("island-box-transaction", 200,
			{"transaction_id": pending.id, "service_id": pending.service_id,
			"result": {"island_id": pending.island_id, "map": 97, "day": 10, "boxes": 1}})
		assert_false(store.progress.has(Transaction.KEY))
		assert_eq(field.completed, 0)
		if entry.returned_to_title:
			break
	assert_eq(client.requests.size(), 4)
	assert_eq(store.progress, original)
	field.free()
	entry.free()
	client.free()


func test_connection_failure_cannot_clear_a_replaced_claim() -> void:
	var stack := StackScene.instantiate()
	add_child_autofree(stack)
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01987654321"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = store.progress.networkId
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	store.progress[Transaction.KEY].id = "f".repeat(32)
	var replacement := store.progress.duplicate(true)
	entry._on_service_response("island-box-transaction", 0, {"error": "connection_failed"})
	assert_push_error("未知岛宝箱回执无法确认")
	assert_eq(stack.slot_at(0).get("text"), "无法连接服务器。")
	assert_eq(store.progress, replacement)
	assert_eq(store.saves, 1)
	assert_true(entry.returned_to_title, "不能用旧现场覆盖另一笔存档")
	assert_eq(field.completed, 0)
	field.free()
	entry.free()
	client.free()


func test_live_unconfirmed_responses_keep_journal_for_recovery() -> void:
	for response: Array in [[409, "wrong_service", "未知岛宝箱回执无法确认"],
			[409, "box_already_opened", "未知岛宝箱回执无法确认"]]:
		var store: FixtureStore = FixtureStore.new()
		store.progress = Story.initial_progress(0, 2)
		var client: FixtureClient = FixtureClient.new()
		var entry: Node = _entry(store, client)
		var field: FixtureField = FixtureField.new()
		entry._field = field
		entry._current_island_id = "01123456789"
		entry._current_island_day = 10
		entry._current_island_service_id = "b".repeat(32)
		entry._current_island_username = "01123456789"
		entry._on_island_box_requested(97, Vector2i.ZERO, false)
		entry._on_service_response("island-box-transaction", response[0], {"error": response[1]})
		assert_push_error(response[2])
		assert_true(entry.returned_to_title, str(response))
		assert_false(entry._box.inflight, str(response))
		assert_false(entry._box.live)
		assert_true(entry._pending_service_action.is_empty())
		assert_eq(entry._runtime.warning_kind, 0)
		assert_true(store.progress.has(Transaction.KEY), str(response))
		var pending: Dictionary = store.progress[Transaction.KEY]
		entry._on_service_response("island-box-transaction", 200,
			{"transaction_id": pending.id, "service_id": pending.service_id,
			"result": {"island_id": pending.island_id, "map": 97, "day": 10, "boxes": 1}})
		assert_eq(store.saves, 1)
		assert_false(store.progress.inventory.has("1003"))
		assert_eq(field.completed, 0, str(response))
		field.free()
		entry.free()
		client.free()


func test_live_save_failures_never_award_or_send_an_unlogged_claim() -> void:
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client: FixtureClient = FixtureClient.new()
	var entry: Node = _entry(store, client)
	var field: FixtureField = FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	store.save_error = ERR_FILE_CANT_WRITE
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	assert_push_error("无法保存宝箱事务")
	assert_true(field.focused)
	assert_false(entry._box.live)
	assert_false(entry.returned_to_title)
	assert_eq(entry._runtime.warning_kind, 0)
	assert_false(store.progress.has(Transaction.KEY))
	assert_true(client.requests.is_empty())
	field.free()
	entry.free()
	store.save_error = OK
	entry = _entry(store, client)
	field = FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	var pending: Dictionary = store.progress[Transaction.KEY]
	store.save_error = ERR_FILE_CANT_WRITE
	entry._on_service_response("island-box-transaction", 200,
		{"transaction_id": pending.id, "service_id": pending.service_id,
			"result": {"island_id": pending.island_id, "map": 97, "day": 10, "boxes": 1}})
	assert_push_error("宝箱回执已确认，但存档写入失败")
	assert_true(entry.returned_to_title)
	assert_eq(entry._runtime.warning_kind, 0)
	assert_true(store.progress.has(Transaction.KEY))
	assert_eq(field.completed, 0)
	field.free()
	entry.free()
	client.free()


func test_already_opened_shows_stack_message_and_stays_on_island_without_reward() -> void:
	var stack := StackScene.instantiate()
	add_child_autofree(stack)
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client := FixtureClient.new()
	var entry := _entry(store, client)
	var field := FixtureField.new()
	entry._field = field
	entry._current_island_id = "01987654321"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = store.progress.networkId
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	var pending: Dictionary = store.progress[Transaction.KEY]
	entry._on_service_response("island-box-transaction", 409,
		{"transaction_id": pending.id, "service_id": pending.service_id,
		"result": {"error": "box_already_opened", "message": "This box has already been opened."}})
	assert_eq(stack.slot_at(0).get("text"), "宝箱已经打开过了。")
	assert_true(field.focused)
	assert_true(field.opened)
	assert_false(entry.returned_to_title)
	assert_false(store.progress.has(Transaction.KEY))
	assert_false(store.progress.inventory.has("1003"))
	assert_eq(store.progress.openedBoxes, [])
	assert_eq(field.completed, 0)
	field.free()
	entry.free()
	client.free()


func test_live_rejection_saves_without_reward_and_returns_to_title() -> void:
	var store: FixtureStore = FixtureStore.new()
	store.progress = Story.initial_progress(0, 2)
	var client: FixtureClient = FixtureClient.new()
	var entry: Node = _entry(store, client)
	var field: FixtureField = FixtureField.new()
	entry._field = field
	entry._current_island_id = "01123456789"
	entry._current_island_day = 10
	entry._current_island_service_id = "b".repeat(32)
	entry._current_island_username = "01123456789"
	entry._on_island_box_requested(97, Vector2i.ZERO, false)
	var pending: Dictionary = store.progress[Transaction.KEY]
	entry._on_service_response("island-box-transaction", 409,
		{"transaction_id": pending.id, "service_id": pending.service_id,
			"result": {"error": "stale_island_day", "message": "day changed"}})
	assert_true(entry.returned_to_title)
	assert_false(store.progress.has(Transaction.KEY))
	assert_false(store.progress.inventory.has("1003"))
	assert_eq(field.completed, 0)
	field.free()
	entry.free()
	client.free()


func test_pending_journal_is_not_replayed_for_different_account() -> void:
	var store: FixtureStore = FixtureStore.new()
	store.progress = _prepared()
	var client: FixtureClient = FixtureClient.new()
	var entry: Node = _entry(store, client)
	var pending: Dictionary = store.progress[Transaction.KEY]
	store.progress.networkId = "01987654321"
	entry._authenticated_id = store.progress.networkId
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的未知岛宝箱")
	assert_true(client.requests.is_empty())
	assert_true(store.progress.has(Transaction.KEY))
	store.progress.networkId = "01123456789"
	entry._authenticated_id = store.progress.networkId
	entry._begin_service_action({"action": "network-time", "slot": 0})
	assert_push_error("待确认的未知岛宝箱")
	assert_true(client.requests.is_empty())
	var receipt: Dictionary = {"transaction_id": pending.id, "service_id": pending.service_id,
		"result": {"error": "stale_island_day", "message": "day changed"}}
	var settled: TransactionSettlement = BoxRuntime.settle(store.progress, 409, receipt)
	assert_eq(settled.status, SETTLED)
	assert_false(settled.progress.has(Transaction.KEY))
	assert_false(settled.progress.inventory.has("1003"), "日期不匹配时不发奖")
	assert_eq(store.progress[Transaction.KEY], pending)
	entry.free()
	client.free()
