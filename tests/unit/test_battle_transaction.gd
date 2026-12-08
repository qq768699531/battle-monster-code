extends "res://tests/unit/gut_case.gd"

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Journal = preload("res://game/save/battle_transaction/battle_transaction.gd")
const Transactions = preload("res://game/prime/network/battle_transaction_runtime/battle_transaction_runtime.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const InventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const Entry = preload("res://game/prime/entry/entry.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Session = preload("res://game/prime/network/battle_session/battle_session.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const Settlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")
const Challenge = preload("res://game/save/battle_challenge/battle_challenge.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const MainScene = preload("res://main.tscn")
const UI = preload("res://game/prime/ui/layout/layout.gd")
const PrimeViewScene = preload("res://game/prime/startup/prime_view/prime_view.tscn")


class FixtureStore extends RefCounted:
	var progress: Dictionary
	var error := OK

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, value: Dictionary) -> int:
		if error != OK:
			return error
		progress = value.duplicate(true)
		return OK


class FixtureClient extends Node:
	var token := "token"
	var base_url := "http://127.0.0.1:8765/api/v1"
	var requests: Array = []

	func request_json(operation: String, method: int, path: String, body: Dictionary = {},
			key: String = "", encoded: String = "", service_id: String = "") -> bool:
		requests.append({"operation": operation, "method": method, "path": path,
			"body": body, "key": key, "service_id": service_id})
		return true


class FixtureEntry extends Entry:
	var opened_slot := -1
	var last_paint := {}

	func _open_network_battle(slot: int) -> void:
		opened_slot = slot

	func _render(paint: Dictionary) -> void:
		last_paint = paint

	func _apply_effects(effects: Array) -> void:
		for effect: Dictionary in effects:
			if effect.kind == "local-service-request":
				_begin_local_service_action(effect)


class FixtureSession extends Session:
	var failure := ""

	func _fail(message: String) -> void:
		failure = message


class FixtureStatusEntry extends Entry:
	var last_paint := {}

	func _render(paint: Dictionary) -> void:
		last_paint = paint


class FixtureTransitionEntry extends Entry:
	func _ready() -> void:
		set_process(false)
		set_process_input(false)

	func _capture_network_battle() -> void:
		pass


func _bind_account(entry: Node, store: FixtureStore, client: FixtureClient) -> void:
	store.progress["networkId"] = "01123456789"
	entry._local_service_slot = 0
	entry._local_service_id = store.progress.networkId
	entry._authenticated_id = store.progress.networkId
	entry._authenticated_service = client.base_url


func _attach_prime_view(entry: Entry) -> void:
	var view := PrimeViewScene.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog), view.last_error)
	entry._prime_view = view


func test_battle_zone_binds_daily_challenge_status_from_saved_progress() -> void:
	for completed_today in [false, true]:
		var store := FixtureStore.new()
		store.progress = Story.initial_progress(0, 0)
		var completed_at := 1999913600
		if completed_today:
			completed_at = 2000000000
		store.progress[Challenge.KEY] = {"version": 1, "active": false, "wins": 10,
			"completed_at": completed_at,
			"service_id": "a".repeat(32), "username": "01123456789"}
		var entry := FixtureStatusEntry.new()
		_attach_prime_view(entry)
		entry._save_store = store
		entry._runtime = Prime.new()
		entry._runtime.scene = Prime.NETWORK
		entry._runtime._notices = {Prime.NETWORK: ""}
		entry._runtime.network_request_pending = true
		entry._runtime.network_server_time_delta_seconds = 2000000000 - int(Time.get_unix_time_from_system())
		entry._pending_local_action = {"action": "battle-records", "slot": 0}
		entry._on_local_service_response("battle-records", 200,
			{"username": "01123456789", "rank": 1, "rating": 1000, "wins": 10, "losses": 0, "log": []})
		assert_eq(entry.last_paint.network_battle_challenge_completed, completed_today,
			"今日状态来自实际选中存档，不依赖服务端并不存在的状态字段")
		entry.free()


func test_entry_persists_create_before_request_and_recovers_active_snapshot() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0]}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	var client := FixtureClient.new()
	var entry := FixtureEntry.new()
	entry._save_store = store
	entry._local_service_client = client
	_bind_account(entry, store, client)
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	entry._begin_local_service_action({"action": "battle-start", "slot": 0,
		"opponent": "bob", "mode": "ranked"})
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "a".repeat(32)})
	var pending: Dictionary = store.progress[Journal.KEY]
	assert_eq(pending.phase, "create")
	assert_eq(client.requests.back().operation, "battle-create-team")
	assert_eq(client.requests.back().body.team, [member])
	entry._on_local_service_response("battle-create-team", 200, {"registered": true})
	assert_eq(client.requests.back().method, HTTPClient.METHOD_PUT)
	assert_eq(client.requests.back().key, pending.id)
	assert_eq(client.requests.back().service_id, pending.service_id)
	var receipt := {"service_id": pending.service_id, "username": "01123456789",
		"encounter": {"id": pending.id, "opponent": "bob", "mode": "ranked",
			"status": "active", "own_team": [member], "team": [member]}}
	entry._on_local_service_response("battle-recovery", 201, receipt)
	assert_eq(store.progress[Journal.KEY].phase, "active")
	assert_eq(entry.opened_slot, 0)
	entry.opened_slot = -1
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "a".repeat(32)})
	assert_eq(client.requests.back().method, HTTPClient.METHOD_GET)
	assert_eq(client.requests.back().key, pending.id)
	var changed_receipt := receipt.duplicate(true)
	changed_receipt.encounter.team[0].level = 6
	entry._on_local_service_response("battle-recovery", 200, changed_receipt)
	assert_eq(entry.opened_slot, -1)
	assert_eq(store.progress[Journal.KEY].phase, "active")
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "a".repeat(32)})
	entry._on_local_service_response("battle-recovery", 200, receipt)
	assert_eq(entry.opened_slot, 0)
	entry.free()
	client.free()


func test_failed_create_save_does_not_send_team_or_encounter() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [{"species": 49, "level": 5,
		"nativeArguments": [49, 5, 0, -1, 0]}]
	store.progress.partyOrder = [0]
	store.error = ERR_FILE_CANT_WRITE
	var client := FixtureClient.new()
	var entry := FixtureEntry.new()
	entry._save_store = store
	entry._local_service_client = client
	_bind_account(entry, store, client)
	entry._runtime = Prime.new()
	entry._begin_local_service_action({"action": "battle-start", "slot": 0,
		"opponent": "bob", "mode": "ranked"})
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "a".repeat(32)})
	assert_eq(client.requests.size(), 1)
	assert_false(store.progress.has(Journal.KEY))
	assert_eq(entry.opened_slot, -1)
	entry.free()
	client.free()


func test_network_battle_uses_shared_transition_before_opening_view() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "hp": 1, "sp": 1}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	var prepared := Transactions.prepare(store.progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "challenge", 2000000000)
	var receipt := {"service_id": "a".repeat(32), "username": "01123456789",
		"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": "challenge",
			"status": "active", "own_team": [member], "team": [member]}}
	store.progress = Transactions.activate(prepared.progress, 201, receipt).progress
	var entry: Node2D = MainScene.instantiate()
	entry.set_script(FixtureTransitionEntry)
	add_child_autofree(entry)
	entry._save_store = store
	entry._runtime = Prime.new()
	entry._runtime.scene = Prime.NETWORK
	BigScenes.bind_menu([entry._prime_view])
	for round_index in 2:
		entry._runtime.network_request_pending = true
		entry._battle_recovering = true
		entry._battle_starting = true
		BigScenes.enter_menu()
		entry._open_network_battle(0)
		assert_not_null(entry._battle_transition)
		assert_not_null(entry._battle_session)
		assert_null(entry._battle_session.battle_view, "准备动画结束前不能初始化战斗画面")
		assert_eq(BigScenes.current, BigScenes.Scene.MENU)
		var transition: Control = entry._battle_transition
		assert_gt(transition.z_index, entry._prime_view.z_index, "第 %d 场转场必须盖住菜单" % round_index)
		transition.start(Image.create(400, 240, false, Image.FORMAT_RGBA8), Vector2(200, 120))
		transition.timeline.advance(0.749)
		assert_null(entry._battle_session.battle_view)
		transition.timeline.advance(0.002)
		assert_not_null(entry._battle_session.battle_view, "准备动画结束时交接战斗")
		assert_eq(BigScenes.current, BigScenes.Scene.BATTLE)
		assert_eq(entry._battle_transition, transition, "战斗打开后继续播放淡出")
		transition.timeline.advance(0.251)
		assert_null(entry._battle_transition)
		entry._battle_session.queue_free()
		entry._battle_session = null
	BigScenes.bind_menu([])
	BigScenes.enter_menu()


func test_session_persists_network_defeat_before_exit() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "hp": 1, "sp": 1}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	var prepared := Transactions.prepare(store.progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "ranked")
	var receipt := {"service_id": "a".repeat(32), "username": "01123456789",
		"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": "ranked",
			"status": "active", "own_team": [member], "team": [member]}}
	var active := Transactions.activate(prepared.progress, 201, receipt)
	assert_true(active.ok)
	store.progress = active.progress
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var session := Session.new()
	add_child_autofree(session)
	assert_true(session.start(store, 0, resources, AssetCatalog), session.last_error)
	if session.story == null or session.battle_view == null:
		return
	session._network_defeat_ready()
	assert_eq(store.progress[Journal.KEY].phase, "result")
	assert_eq(store.progress[Journal.KEY].result, "loss")
	assert_gt(store.progress.monsters[0].hp, 1)


func test_session_keeps_active_encounter_when_result_save_fails() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	var prepared := Transactions.prepare(store.progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "ranked")
	var receipt := {"service_id": "a".repeat(32), "username": "01123456789",
		"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": "ranked",
			"status": "active", "own_team": [member], "team": [member]}}
	store.progress = Transactions.activate(prepared.progress, 201, receipt).progress
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var session := FixtureSession.new()
	add_child_autofree(session)
	assert_true(session.start(store, 0, resources, AssetCatalog), session.last_error)
	if session.story == null or session.battle_view == null:
		return
	store.error = ERR_FILE_CANT_WRITE
	session._network_defeat_ready()
	assert_eq(store.progress[Journal.KEY].phase, "active")
	assert_true(session.failure.contains("保存失败"))


func test_session_persists_victory_and_rewards_together_once() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	var prepared := Transactions.prepare(store.progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "ranked")
	var receipt := {"service_id": "a".repeat(32), "username": "01123456789",
		"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": "ranked",
			"status": "active", "own_team": [member], "team": [member]}}
	store.progress = Transactions.activate(prepared.progress, 201, receipt).progress
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var session := Session.new()
	add_child_autofree(session)
	assert_true(session.start(store, 0, resources, AssetCatalog), session.last_error)
	if session.story == null or session.battle_view == null:
		return
	session.story.combat.result = "won"
	var settlement := Settlement.new(session.story.combat, session.story.progress,
		AssetCatalog.load_gameplay_catalog(), func(_limit: int) -> int: return 0)
	session._settlement_ready(settlement)
	assert_eq(store.progress[Journal.KEY].phase, "result")
	assert_eq(store.progress[Journal.KEY].result, "win")
	assert_true(settlement.applied)
	var saved := store.progress.duplicate(true)
	session._settlement_ready(settlement)
	assert_eq(store.progress, saved)


func test_challenge_ten_wins_reward_and_daily_refresh() -> void:
	var progress: Dictionary = Story.initial_progress(0, 0)
	var now := 2000000000
	var day := Story.island_day(now)
	var started := Challenge.start(progress, "a".repeat(32), "01123456789", now, day, 0)
	assert_true(started.ok)
	for index in 9:
		var result := Challenge.finish(progress, "win", now, day,
			func(_limit: int) -> int: return 14)
		assert_false(result.complete)
		assert_eq(progress[Challenge.KEY].wins, index + 1)
	assert_false(progress[Challenge.KEY].has("reward"))
	var final := Challenge.finish(progress, "win", now, day,
		func(_limit: int) -> int: return 14)
	assert_true(final.complete)
	assert_eq(progress[Challenge.KEY].reward,
		{"item": 26000, "count": 20000, "claimed": false, "announced": false})
	assert_false(progress[Challenge.KEY].active)
	assert_false(Challenge.finish(progress, "win", now, day, Callable()).ok)
	assert_false(Challenge.start(progress, "a".repeat(32), "01123456789", now, day, day).ok)
	progress[Challenge.KEY].reward.claimed = true
	progress[Challenge.KEY].reward.announced = true
	assert_true(Challenge.start(progress, "a".repeat(32), "01123456789", now + 86400, day + 1, day).ok)
	assert_eq(progress[Challenge.KEY].wins, 0)


func test_paused_challenge_resumes_until_daily_refresh() -> void:
	var progress: Dictionary = Story.initial_progress(0, 0)
	var now := 2000000000
	var day := Story.island_day(now)
	Challenge.start(progress, "a".repeat(32), "01123456789", now, day, 0)
	progress[Challenge.KEY].wins = 3
	var rules := Story._island_config()
	var refresh_at: int = (day + 1) * rules.day_seconds - rules.day_shift_seconds
	var resumed := Transactions.prepare(progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "challenge", refresh_at - 1)
	assert_eq(resumed.progress[Challenge.KEY].wins, 3, "同一刷新日继续保留连胜")
	var expired := Transactions.prepare(progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "challenge", refresh_at)
	assert_eq([expired.progress[Challenge.KEY].wins, expired.progress[Challenge.KEY].day],
		[0, day + 1], "跨每日刷新日后从零开始")
	progress[Challenge.KEY].wins = 9
	var result := Challenge.finish(progress, "win", refresh_at, day + 1, Callable())
	assert_eq([result.complete, progress[Challenge.KEY].wins], [false, 1],
		"跨日结算不能把昨日九胜计入今日十连胜奖励")


func test_undated_challenge_progress_expires_on_resume() -> void:
	var progress: Dictionary = Story.initial_progress(0, 0)
	progress[Challenge.KEY] = {"version": 1, "active": true, "wins": 7, "completed_at": 0,
		"service_id": "a".repeat(32), "username": "01123456789"}
	var prepared := Transactions.prepare(progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "challenge", 2000000000)
	assert_eq([prepared.progress[Challenge.KEY].wins, prepared.progress[Challenge.KEY].day],
		[0, Story.island_day(2000000000)], "没有挑战日期的旧进度按过期处理")


func test_final_challenge_victory_is_saved_with_reward_and_result() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	store.progress[Challenge.KEY] = {"version": 1, "active": true, "wins": 9,
		"day": Story.island_day(2000000000),
		"completed_at": 0, "service_id": "a".repeat(32), "username": "01123456789"}
	var prepared := Transactions.prepare(store.progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "challenge", 2000000000)
	var receipt := {"service_id": "a".repeat(32), "username": "01123456789",
		"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": "challenge",
			"status": "active", "own_team": [member], "team": [member]}}
	store.progress = Transactions.activate(prepared.progress, 201, receipt).progress
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var session := Session.new()
	add_child_autofree(session)
	assert_true(session.start(store, 0, resources, AssetCatalog,
		2000000000 - int(Time.get_unix_time_from_system())), session.last_error)
	if session.story == null or session.battle_view == null:
		return
	session.story.combat.result = "won"
	var settlement := Settlement.new(session.story.combat, session.story.progress,
		AssetCatalog.load_gameplay_catalog(), func(_limit: int) -> int: return 0)
	session._settlement_ready(settlement)
	assert_eq(store.progress[Journal.KEY].result, "win")
	assert_eq(store.progress[Challenge.KEY].wins, 10)
	assert_false(store.progress[Challenge.KEY].active)
	assert_gt(store.progress[Challenge.KEY].completed_at, 0)
	assert_true(Story.validate_progress(store.progress, 0))
	var saved := store.progress.duplicate(true)
	session._settlement_ready(settlement)
	assert_eq(store.progress, saved)
	var reward: Dictionary = store.progress[Challenge.KEY].reward
	var item := int(reward.item)
	var before: int
	if item == 26000:
		before = Story.money_of(store.progress)
	else:
		before = int(store.progress.inventory.get(str(item), 0))
	assert_false(reward.claimed, "战果确认前仅保存奖项，不提前发放")
	receipt.encounter.status = "complete"
	receipt.encounter.result = "win"
	store.progress = Transactions.acknowledge(store.progress, 200, receipt).progress
	var entry := FixtureEntry.new()
	_attach_prime_view(entry)
	entry._save_store = store
	entry._runtime = Prime.new()
	entry._runtime.scene = Prime.NETWORK
	entry._runtime._notices = {Prime.NETWORK: ""}
	entry._runtime.network_request_pending = true
	entry._runtime.network_server_time_delta_seconds = 2000000000 - int(Time.get_unix_time_from_system())
	entry._pending_local_action = {"action": "battle-records", "slot": 0}
	entry._on_local_service_response("battle-records", 200,
		{"username": "01123456789", "rank": 1, "rating": 1000, "wins": 10, "losses": 0, "log": []})
	var after: int
	if item == 26000:
		after = Story.money_of(store.progress)
	else:
		after = int(store.progress.inventory.get(str(item), 0))
	assert_eq(after - before, reward.count, "真实十连胜奖励在确认后入账")
	assert_true(store.progress[Challenge.KEY].reward.claimed and \
		entry._runtime.warning_text.contains("获得"), "已保存的奖励用确认窗明确显示")
	entry.free()


func test_challenge_defeat_discards_unsaved_battle_changes() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	var prepared := Transactions.prepare(store.progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "challenge", 2000000000)
	var receipt := {"service_id": "a".repeat(32), "username": "01123456789",
		"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": "challenge",
			"status": "active", "own_team": [member], "team": [member]}}
	store.progress = Transactions.activate(prepared.progress, 201, receipt).progress
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var session := Session.new()
	add_child_autofree(session)
	assert_true(session.start(store, 0, resources, AssetCatalog), session.last_error)
	if session.story == null or session.battle_view == null:
		return
	session.story.progress.parameter.moneyBalance = 123
	session._completed({"result": "lost"})
	assert_eq(store.progress.parameter.moneyBalance, 0)
	assert_eq(store.progress[Journal.KEY].result, "loss")
	assert_false(store.progress[Challenge.KEY].active)


func test_each_challenge_reward_can_be_granted() -> void:
	for index in Challenge.REWARDS.size():
		var store := FixtureStore.new()
		store.progress = Story.initial_progress(0, 0)
		assert_true(Challenge.start(store.progress, "a".repeat(32), "01123456789",
			2000000000, Story.island_day(2000000000), 0).ok)
		store.progress[Challenge.KEY].wins = 9
		var result := Challenge.finish(store.progress, "win", 2000000000, Story.island_day(2000000000),
			func(_limit: int) -> int: return index)
		var entry := FixtureEntry.new()
		entry._save_store = store
		entry._runtime = Prime.new()
		entry._runtime.scene = Prime.NETWORK
		entry._finish_challenge_reward(0)
		if result.reward[0] == 26000:
			assert_eq(store.progress.parameter.moneyBalance, result.reward[1])
		else:
			assert_eq(store.progress.inventory.get(str(result.reward[0]), 0), result.reward[1])
		assert_true(store.progress[Challenge.KEY].reward.claimed and \
			entry._runtime.warning_text.contains(str(result.reward[1])), "奖励名称与数量有确认提示")
		var saved := store.progress.duplicate(true)
		entry._finish_challenge_reward(0, true)
		assert_eq(store.progress, saved, "重复查看奖励不重复发放")
		entry.free()


func test_challenge_reward_survives_full_bag_and_save_failure() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	Challenge.start(store.progress, "a".repeat(32), "01123456789",
		2000000000, Story.island_day(2000000000), 0)
	store.progress[Challenge.KEY].wins = 9
	Challenge.finish(store.progress, "win", 2000000000, Story.island_day(2000000000),
		func(_limit: int) -> int: return 0)
	var bag := InventoryRules.bag_of(7, 0)
	store.progress.inventory["7000"] = SaveData.item_capacity(store.progress, bag) * \
		InventoryRules.max_stack(7, 0)
	var entry := FixtureEntry.new()
	entry._save_store = store
	entry._runtime = Prime.new()
	entry._runtime.scene = Prime.NETWORK
	entry._finish_challenge_reward(0)
	assert_true(not store.progress[Challenge.KEY].reward.claimed and \
		entry._runtime.warning_text.contains("已保留"), "背包满时保留奖项并明确提示")
	store.progress.inventory.clear()
	store.error = ERR_FILE_CANT_WRITE
	entry._finish_challenge_reward(0, true)
	assert_true(store.progress.inventory.is_empty() and not store.progress[Challenge.KEY].reward.claimed and \
		entry._runtime.warning_text.contains("保存失败"),
		"保存失败不能显示已获得或丢失领取机会")
	store.error = OK
	var client := FixtureClient.new()
	entry._local_service_client = client
	_bind_account(entry, store, client)
	entry._begin_local_service_action({"action": "battle-challenge", "slot": 0})
	assert_eq([store.progress.inventory.get("7000", 0), store.progress[Challenge.KEY].reward.claimed],
		[5, true], "再次进入挑战赛领取原奖项，不重新抽奖")
	entry.free()
	client.free()


func test_challenge_money_reward_waits_for_balance_capacity() -> void:
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	Challenge.start(store.progress, "a".repeat(32), "01123456789",
		2000000000, Story.island_day(2000000000), 0)
	store.progress[Challenge.KEY].wins = 9
	Challenge.finish(store.progress, "win", 2000000000, Story.island_day(2000000000),
		func(_limit: int) -> int: return 14)
	var entry := FixtureEntry.new()
	entry._save_store = store
	entry._runtime = Prime.new()
	entry._runtime.scene = Prime.NETWORK
	store.progress.parameter.moneyBalance = Entry.RewardGrant.MONEY_MAX - 1
	entry._finish_challenge_reward(0)
	assert_true(not store.progress[Challenge.KEY].reward.claimed and \
		Story.money_of(store.progress) == Entry.RewardGrant.MONEY_MAX - 1, "不能只发一部分金币就标记领取")
	store.progress.parameter.moneyBalance = Entry.RewardGrant.MONEY_MAX - 20000
	entry._finish_challenge_reward(0, true)
	assert_eq([Story.money_of(store.progress), store.progress[Challenge.KEY].reward.claimed],
		[Entry.RewardGrant.MONEY_MAX, true], "余额恰好容纳完整奖励时才能领取")
	entry.free()


func test_challenge_recovery_returns_to_menu_without_forcing_next_fight() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0]}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	store.progress[Challenge.KEY] = {"version": 1, "active": true, "wins": 1,
		"day": Story.island_day(2000000000),
		"completed_at": 0, "service_id": "a".repeat(32), "username": "01123456789"}
	store.progress[Journal.KEY] = {"version": 1, "id": "b".repeat(32),
		"service_id": "a".repeat(32), "username": "01123456789", "opponent": "bob",
		"mode": "challenge", "phase": "result", "own_team": [member], "team": [member], "result": "win"}
	var client := FixtureClient.new()
	var entry := FixtureEntry.new()
	entry._save_store = store
	entry._local_service_client = client
	_bind_account(entry, store, client)
	entry._runtime = Prime.new()
	entry._runtime.scene = Prime.NETWORK
	entry._runtime._notices = {Prime.NETWORK: ""}
	entry._runtime.network_request_pending = true
	entry._runtime.network_entry_request = true
	entry._slot_progress = [store.progress.duplicate(true)]
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "a".repeat(32)})
	assert_eq(client.requests.back().operation, "battle-service-time")
	entry._on_local_service_response("battle-service-time", 200, {"server_time": 2000000000})
	var receipt := {"service_id": "a".repeat(32), "username": "01123456789",
		"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": "challenge",
			"status": "complete", "result": "win", "own_team": [member], "team": [member]}}
	entry._on_local_service_response("battle-recovery", 200, receipt)
	assert_false(store.progress.has(Journal.KEY))
	assert_eq(client.requests.back().operation, "network-time")
	entry._on_local_service_response("network-time", 200, {"server_time": 2000000000})
	assert_eq([client.requests.back().operation, entry._runtime.network_menu_open,
		store.progress[Challenge.KEY].wins], ["network-time", true, 1],
		"恢复或重新进入网络页不强制继续挑战")
	entry._begin_local_service_action({"action": "battle-start", "slot": 0,
		"mode": "challenge", "opponent": "bob"})
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "a".repeat(32)})
	entry._on_local_service_response("battle-service-time", 200, {"server_time": 2000000000})
	assert_eq(store.progress[Journal.KEY].mode, "challenge")
	assert_eq(store.progress[Journal.KEY].phase, "create")
	assert_eq(store.progress[Challenge.KEY].wins, 1)
	assert_eq(client.requests.back().operation, "battle-create-team")
	entry.free()
	client.free()


func test_challenge_victory_previews_next_opponent_and_allows_leaving() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0]}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	store.progress[Challenge.KEY] = {"version": 1, "active": true, "wins": 1,
		"day": Story.island_day(2000000000), "completed_at": 0,
		"service_id": "a".repeat(32), "username": "01123456789"}
	store.progress[Journal.KEY] = {"version": 1, "id": "b".repeat(32),
		"service_id": "a".repeat(32), "username": "01123456789", "opponent": "bob",
		"mode": "challenge", "phase": "result", "own_team": [member], "team": [member], "result": "win"}
	var client := FixtureClient.new()
	var entry := FixtureEntry.new()
	entry._save_store = store
	entry._local_service_client = client
	_bind_account(entry, store, client)
	entry._runtime = Prime.new()
	entry._runtime.scene = Prime.NETWORK
	entry._runtime._notices = {Prime.NETWORK: ""}
	entry._runtime.network_menu_open = true
	entry._runtime.network_battle_zone = true
	var zone := entry._runtime.battle_zone_runtime
	zone.page = zone.Page.TARGET
	zone.target_source = zone.Page.CHALLENGE
	zone.target = {"username": "bob"}
	entry._slot_progress = [store.progress.duplicate(true)]
	entry._audio = AudioManager
	entry._battle_session = Session.new()
	AudioManager.activate(entry)
	entry._close_network_battle("win", "", 0)
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "a".repeat(32)})
	entry._on_local_service_response("battle-service-time", 200, {"server_time": 2000000000})
	entry._on_local_service_response("battle-recovery", 200,
		{"service_id": "a".repeat(32), "username": "01123456789",
			"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": "challenge",
				"status": "complete", "result": "win", "own_team": [member], "team": [member]}})
	entry._on_local_service_response("battle-records", 200,
		{"username": "01123456789", "rank": 1, "rating": 1000, "wins": 1, "losses": 0, "log": []})
	entry._runtime.window_state = UI.WINDOW_PHASE.CLOSED
	entry._runtime.network_runtime.run(entry._runtime)
	entry._apply_effects(entry._runtime.take_pending_effects())
	entry._on_local_service_response("battle-challenge", 200, {"entries": [{"username": "alice"}]})
	assert_eq(client.requests.back().operation, "battle-target", "下一场先请求对手情报，不创建对局")
	entry._on_local_service_response("battle-target", 200,
		{"username": "alice", "team": [member],
			"own": {"username": "01123456789", "display_name": "self", "team": [member],
				"rank": 1, "wins": 1, "losses": 0},
			"opponent": {"username": "alice", "display_name": "alice", "team": [member],
				"rank": 2, "wins": 0, "losses": 1}})
	assert_eq([zone.page, zone.target.username, store.progress.has(Journal.KEY), entry.opened_slot],
		[zone.Page.TARGET, "alice", false, -1], "没有确认之前停留在下一位对手的准备页")
	zone.dispatch(entry._runtime, TouchCode.Key.BACK)
	entry._runtime.window_state = UI.WINDOW_PHASE.CLOSED
	entry._runtime.network_runtime.run(entry._runtime)
	assert_eq([zone.page, store.progress[Challenge.KEY].wins, entry._market_slot_error(0)],
		[zone.Page.CHALLENGE, 1, ""], "中途退出保留连胜，不锁住其他存档操作")
	entry.free()
	client.free()


func test_challenge_runs_ten_saved_battles_and_acknowledgements() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	var client := FixtureClient.new()
	var entry := FixtureEntry.new()
	entry._save_store = store
	entry._local_service_client = client
	_bind_account(entry, store, client)
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var health := {"battle_encounters": true, "service_id": "a".repeat(32)}
	entry._begin_local_service_action({"action": "battle-start", "slot": 0,
		"opponent": "bob", "mode": "challenge"})
	entry._on_local_service_response("battle-service-health", 200, health)
	entry._on_local_service_response("battle-service-time", 200, {"server_time": 2000000000})
	for win in range(1, 11):
		var own_team: Array = JSON.parse_string(JSON.stringify(client.requests.back().body.team))
		var pending: Dictionary = store.progress[Journal.KEY]
		entry._on_local_service_response("battle-create-team", 200, {"registered": true})
		var receipt := {"service_id": health.service_id, "username": "01123456789",
			"encounter": {"id": pending.id, "opponent": "bob", "mode": "challenge",
				"status": "active", "own_team": own_team, "team": [member]}}
		var activation := Transactions.activate(store.progress, 201, receipt)
		assert_true(activation.ok, "场次 %s：%s" % [win, activation.get("error", "")])
		entry.opened_slot = -1
		entry._on_local_service_response("battle-recovery", 201, receipt)
		assert_eq(entry.opened_slot, 0, "场次 %s，阶段 %s" % [win, store.progress[Journal.KEY].phase])
		if entry.opened_slot != 0:
			entry.free()
			client.free()
			return
		var session := Session.new()
		add_child(session)
		assert_true(session.start(store, 0, resources, AssetCatalog,
			entry._runtime.network_server_time_delta_seconds), session.last_error)
		session.story.combat.result = "won"
		var settlement := Settlement.new(session.story.combat, session.story.progress,
			AssetCatalog.load_gameplay_catalog(), func(_limit: int) -> int: return 0)
		session._settlement_ready(settlement)
		session.free()
		assert_eq(store.progress[Challenge.KEY].wins, win)
		assert_eq(store.progress[Journal.KEY].phase, "result")
		entry._begin_local_service_action({"action": "network-time", "slot": 0})
		entry._on_local_service_response("battle-service-health", 200, health)
		entry._on_local_service_response("battle-service-time", 200, {"server_time": 2000000000})
		receipt.encounter.status = "complete"
		receipt.encounter.result = "win"
		entry._on_local_service_response("battle-recovery", 200, receipt)
		assert_false(store.progress.has(Journal.KEY))
		if win < 10:
			assert_eq(client.requests.back().operation, "network-time")
			entry._begin_local_service_action({"action": "battle-start", "slot": 0,
				"opponent": "bob", "mode": "challenge"})
			entry._on_local_service_response("battle-service-health", 200, health)
			entry._on_local_service_response("battle-service-time", 200, {"server_time": 2000000000})
			assert_eq(client.requests.back().operation, "battle-create-team")
	assert_false(store.progress[Challenge.KEY].active)
	assert_gt(store.progress[Challenge.KEY].completed_at, 0)
	entry.free()
	client.free()


func test_encounter_snapshot_result_and_restart_recovery() -> void:
	var folder := "user://battle-transaction-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(folder), OK)
	var store := SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0]}
	var progress: Dictionary = Story.initial_progress(0, 0)
	progress.monsters = [member]
	progress.partyOrder = [0]
	var prepared := Transactions.prepare(progress, "a".repeat(32), "01123456789",
		"b".repeat(32), "bob", "ranked")
	assert_true(prepared.ok, str(prepared.get("error", "")))
	assert_false(progress.has(Journal.KEY))
	var encounter := {"id": "b".repeat(32), "opponent": "bob", "mode": "ranked",
		"status": "active", "own_team": [member], "team": [member]}
	var receipt := {"service_id": "a".repeat(32), "username": "01123456789", "encounter": encounter}
	assert_false(Transactions.activate(prepared.progress, 200,
		{"service_id": "c".repeat(32), "username": "01123456789", "encounter": encounter}).ok)
	var active := Transactions.activate(prepared.progress, 201, receipt)
	assert_true(active.ok, str(active.get("error", "")))
	var changed: Dictionary = prepared.progress.duplicate(true)
	changed.monsters[0].level = 6
	assert_false(Transactions.activate(changed, 201, receipt).ok)
	active.progress.parameter.moneyBalance = 123
	var completed := Transactions.record_result(active.progress, "win")
	assert_true(completed.ok)
	assert_eq(store.save(0, completed.progress), OK)
	var restarted := SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var recovered: Dictionary = restarted.load_slot(0).progress
	assert_eq(recovered.parameter.moneyBalance, 123)
	assert_eq(recovered[Journal.KEY].result, "win")
	encounter.status = "complete"
	encounter.result = "loss"
	assert_false(Transactions.acknowledge(recovered, 200, receipt).ok)
	encounter.result = "win"
	var acknowledged := Transactions.acknowledge(recovered, 200, receipt)
	assert_true(acknowledged.ok)
	assert_eq(acknowledged.progress.parameter.moneyBalance, 123)
	assert_false(acknowledged.progress.has(Journal.KEY))
	assert_false(Transactions.record_result(recovered, "win").ok, "已记录结果不能再次发奖")
	assert_eq(restarted.delete_slot(0), OK)
	assert_eq(DirAccess.remove_absolute(folder), OK)


func test_entry_replays_persisted_result_without_duplicate_rewards() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0]}
	var store := FixtureStore.new()
	store.progress = Story.initial_progress(0, 0)
	store.progress.monsters = [member]
	store.progress.partyOrder = [0]
	store.progress.parameter.moneyBalance = 123
	store.progress[Journal.KEY] = {"version": 1, "id": "b".repeat(32),
		"service_id": "a".repeat(32), "username": "01123456789", "opponent": "bob",
		"mode": "ranked", "phase": "result", "own_team": [member], "team": [member], "result": "win"}
	var client := FixtureClient.new()
	var entry := Entry.new()
	entry._save_store = store
	entry._local_service_client = client
	_bind_account(entry, store, client)
	entry._runtime = Prime.new()
	entry._slot_progress = [store.progress.duplicate(true)]
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	assert_eq(client.requests.back().operation, "battle-service-health")
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "c".repeat(32)})
	assert_true(store.progress.has(Journal.KEY))
	assert_eq(client.requests.size(), 1)
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "a".repeat(32)})
	assert_eq(client.requests.back().key, "b".repeat(32))
	assert_eq(client.requests.back().body, {"username": "01123456789", "result": "win"})
	var receipt := {"service_id": "a".repeat(32), "username": "01123456789",
		"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": "ranked",
			"status": "complete", "result": "win", "own_team": [member], "team": [member]}}
	store.error = ERR_FILE_CANT_WRITE
	entry._on_local_service_response("battle-recovery", 200, receipt)
	assert_true(store.progress.has(Journal.KEY))
	store.error = OK
	entry._begin_local_service_action({"action": "network-time", "slot": 0})
	entry._on_local_service_response("battle-service-health", 200,
		{"battle_encounters": true, "service_id": "a".repeat(32)})
	entry._on_local_service_response("battle-recovery", 200, receipt)
	assert_false(store.progress.has(Journal.KEY))
	assert_eq(store.progress.parameter.moneyBalance, 123)
	assert_eq(client.requests.back().operation, "network-time")
	entry._on_local_service_response("battle-recovery", 200, receipt)
	assert_eq(store.progress.parameter.moneyBalance, 123)
	entry.free()
	client.free()


func test_live_battle_results_return_to_pre_battle_page() -> void:
	for mode in Session.KINDS:
		for result in ["loss", "win"]:
			var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0]}
			var store := FixtureStore.new()
			store.progress = Story.initial_progress(0, 0)
			store.progress.monsters = [member]
			store.progress.partyOrder = [0]
			store.progress[Journal.KEY] = {"version": 1, "id": "b".repeat(32),
				"service_id": "a".repeat(32), "username": "01123456789", "opponent": "bob",
				"mode": mode, "phase": "result", "own_team": [member], "team": [member],
				"result": result}
			if mode == "challenge":
				store.progress[Challenge.KEY] = {"version": 1, "active": false,
					"wins": 0, "completed_at": 0,
					"service_id": "a".repeat(32), "username": "01123456789"}
			if mode == "challenge" and result == "win":
				store.progress[Challenge.KEY].wins = 10
				store.progress[Challenge.KEY].completed_at = 2000000000
			var client := FixtureClient.new()
			var entry := FixtureStatusEntry.new()
			_attach_prime_view(entry)
			entry._save_store = store
			entry._local_service_client = client
			_bind_account(entry, store, client)
			entry._runtime = Prime.new()
			entry._runtime.scene = Prime.NETWORK
			entry._runtime._notices = {Prime.NETWORK: ""}
			entry._runtime.network_battle_zone = true
			var zone := entry._runtime.battle_zone_runtime
			zone.page = zone.Page.TARGET
			zone.target_source = {"quick": zone.Page.HOME, "ranked": zone.Page.RANKED,
				"friendly": zone.Page.FRIENDLY, "challenge": zone.Page.CHALLENGE,
				"rematch": zone.Page.LOG}[mode]
			zone.entries = [{"username": "alice"}, {"username": "bob"}]
			zone.selected = 1
			zone.target = {"username": "bob", "team": [member]}
			var before := {"page": zone.page, "source": zone.target_source,
				"selected": zone.selected, "entries": zone.entries.duplicate(true),
				"target": zone.target.duplicate(true), "rank": 1, "scene": Prime.NETWORK, "open": true}
			entry._slot_progress = [store.progress.duplicate(true)]
			entry._audio = AudioManager
			entry._battle_session = Session.new()
			entry._close_network_battle(result, "", 0)
			entry._on_local_service_response("battle-service-health", 200,
				{"battle_encounters": true, "service_id": "a".repeat(32)})
			if mode == "challenge":
				entry._on_local_service_response("battle-service-time", 200, {"server_time": 2000000000})
			var receipt := {"service_id": "a".repeat(32), "username": "01123456789",
				"encounter": {"id": "b".repeat(32), "opponent": "bob", "mode": mode,
					"status": "complete", "result": result, "own_team": [member], "team": [member]}}
			entry._on_local_service_response("battle-recovery", 200, receipt)
			assert_eq(client.requests.back().operation, "battle-records",
				"%s/%s 确认战果后刷新战斗区域，不回主菜单" % [mode, result])
			assert_false(store.progress.has(Journal.KEY), "先保存回执再返回页面")
			entry._on_local_service_response("battle-records", 200,
				{"username": "01123456789", "rank": 1, "rating": 1000, "wins": 1, "losses": 1, "log": []})
			assert_eq({"page": entry.last_paint.network_battle_page,
				"source": entry.last_paint.network_battle_target_source,
				"selected": entry.last_paint.network_battle_list_selected,
				"entries": entry.last_paint.network_battle_entries,
				"target": entry.last_paint.network_battle_target,
				"rank": entry.last_paint.network_battle_stats.rank,
				"scene": entry.last_paint.scene, "open": entry.last_paint.network_battle_zone}, before,
				"%s/%s 刷新战绩后返回原准备页，保留来源列表和选中对手" % [mode, result])
			entry.free()
			client.free()
