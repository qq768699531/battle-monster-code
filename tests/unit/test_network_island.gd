extends "res://tests/unit/gut_case.gd"

## 未知岛功能模块：状态机（原生 Online_Unknown_List/Target/Favorite/Log）、编号格式、
## 等级换算与页面几何。

const Context = preload("res://tests/unit/prime_presented_context.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const IslandRulesConfig = preload(
	"res://game/field/runtime/story_runtime/island_rules/island_rules.gd")
const IslandRuntime = preload("res://game/prime/network/island_runtime/island_runtime.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const TargetView = preload("res://game/prime/pages/island_target_view/island_target_view.gd")
const FavoriteView = preload("res://game/prime/pages/island_favorite_view/island_favorite_view.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const LogView = preload("res://game/prime/pages/island_log_view/island_log_view.gd")
const WindowPhase = preload("res://engine/ui/window_transition/window_transition.gd").BoxPhase

## 面板上的 48 键（窗口页脚中键 `PanelKey.MIDDLE`）。
const UI_PANEL_KEY := 48
const MY_ID := "01123456789"
const THEIR_ID := "01987654321"


class IslandStore extends RefCounted:
	var progress: Dictionary = Story.initial_progress(0, 0)
	var error := OK
	var saves := 0

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, value: Dictionary) -> int:
		saves += 1
		if error != OK:
			return error
		progress = value.duplicate(true)
		return OK


class IslandEntry extends "res://game/prime/entry/entry.gd":
	var field_started := false
	var prime_closed := false
	var field_returned := false

	func _render(_paint: Dictionary) -> void:
		pass

	func _mount_field(_slot: int, _start: Dictionary) -> bool:
		field_started = true
		return true

	func _close_prime_for_field() -> void:
		prime_closed = true

	func _return_to_title() -> void:
		field_returned = true


class ProgressField extends Node2D:
	var frozen := false
	var story := {"progress": Story.initial_progress(0, 0)}

	func set_island_box_pending(value: bool) -> void:
		frozen = value

	func island_progress_snapshot(saved: Dictionary) -> Dictionary:
		return Story.with_saved_location(story.progress, saved)


class ProgressClient extends Node:
	var requests: Array = []
	var last_method := -1
	var token := "token"
	var base_url := "test"

	func request_json(operation: String, method: int, path: String, body: Dictionary = {},
			key: String = "", _encoded: String = "", service_id: String = "", send_only := false) -> bool:
		last_method = method
		requests.append({"operation": operation, "path": path, "body": body,
			"key": key, "service_id": service_id, "send_only": send_only})
		return true


func test_native_island_exit_restores_list_selection() -> void:
	for origin in [IslandRuntime.Origin.SELF, IslandRuntime.Origin.RANDOM, IslandRuntime.Origin.FAVORITE]:
		var context := Context.new()
		var island: Object = context.island_runtime
		island.resume_visit(context, {"id": MY_ID}, origin)
		assert_eq(context.scene, Context.NETWORK)
		assert_true(context.network_menu_open and island.is_open())
		assert_eq([island.page, island.selected], [IslandRuntime.Page.LIST, int(origin)])
		assert_eq(island.my.id, MY_ID)
		assert_true(island.enter_request.is_empty())
		assert_false(context.network_request_pending)


func test_native_island_listing_requests_and_self_log() -> void:
	for index in [1, 2, 3]:
		var context := Context.new()
		var island: Object = context.island_runtime
		island.complete(context, "island-entry", 200, {"id": MY_ID,
			"snapshot": {"level": 2, "experience": [1, 40]}, "visits": 0, "my_visits": 0})
		island.selected = index
		island.dispatch(context, TouchCode.Key.OK)
		assert_eq(context._pending_effects.back().action,
			["island-random", "island-favorites", "island-logs"][index - 1])
	var context := Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-entry", 200, {"id": MY_ID,
		"snapshot": {"level": 2, "experience": [1, 40]}, "visits": 0, "my_visits": 0})
	island.complete(context, "island-logs", 200, {"logs": [
		{"id": MY_ID, "display_name": "A", "level": 2, "visits": 1, "at": 1700000000}]})
	assert_eq(island.page, island.Page.LOG)
	island.dispatch(context, UI_PANEL_KEY)
	if context.modal_state == 1:
		context.advance_phases(0.2)
		island.dispatch_modal(context, TouchCode.Key.OK)
		context.advance_phases(0.2)
		island.run(context)
	assert_false(context.network_request_pending)
	assert_true(context._pending_effects.is_empty())
	assert_true(island.take_notices().has(Msg.Id.ISLAND_FAVORITE_SELF))


func test_native_island_sync_rejects_another_owner_before_saving() -> void:
	var store := IslandStore.new()
	store.progress.networkId = MY_ID
	store.progress.parameter.standardProgressPoints = 100
	store.progress.parameter.islandLocalWins = 12
	var entry: IslandEntry = autofree(IslandEntry.new())
	entry._save_store = store
	entry.services.account_id = MY_ID
	entry._runtime = Context.new()
	entry._runtime.scene = entry._runtime.NETWORK
	entry._prime_view = entry._runtime.view
	var before := store.progress.duplicate(true)
	for status in [503, 200]:
		entry._runtime.network_request_pending = true
		entry.services.pending = {"action": "island-entry", "slot": 0}
		entry.services.receive("island-entry", status, {"id": THEIR_ID,
			"standard_points": 112, "local_wins": 12, "snapshot": {"level": 3}})
		if status == 200:
			assert_push_error("未知岛入口回执与当前存档身份不符")
		else:
			assert_push_error("未知岛请求失败")
		assert_eq(store.saves, 0)
		assert_eq(store.progress, before)
		assert_false(entry._runtime.island_runtime.open)
	entry.services.receive("island-entry", 200, {"id": MY_ID,
		"standard_points": 112, "local_wins": 12,
		"snapshot": {"level": 3, "experience": [52, 60]}})
	assert_eq(store.saves, 1)
	assert_eq(store.progress.parameter.standardProgressPoints, 112)
	assert_eq(store.progress.parameter.islandLocalWins, 12)
	assert_true(entry._runtime.island_runtime.open)
	assert_false(entry._runtime.network_request_pending)


func test_native_island_sync_requires_confirmation() -> void:
	var store := IslandStore.new()
	store.progress.networkId = MY_ID
	store.progress.parameter.standardProgressPoints = 105
	store.progress.parameter.islandLocalWins = 1
	var entry := IslandEntry.new()
	entry._save_store = store
	entry.services.account_id = MY_ID
	var before := store.progress.duplicate(true)
	assert_eq(entry.services.store_island_entry_points(0, {"standard_points": 112, "local_wins": 0}), ERR_INVALID_DATA)
	assert_push_error("服务器未确认未知岛本地胜场")
	assert_eq(store.progress, before)
	assert_eq(store.saves, 0)
	assert_eq(entry.services.store_island_entry_points(0, {"standard_points": 112, "local_wins": 1}), OK)
	assert_eq(store.saves, 1)
	assert_eq(Story.standard_progress(store.progress.parameter.standardProgressPoints),
		{"level": 3, "point_remainder": 52, "next_level_threshold": 60})
	entry.free()


func test_native_island_win_boundaries_ignore_historical_visit() -> void:
	var entry := IslandEntry.new()
	var store := IslandStore.new()
	var field := ProgressField.new()
	var client := ProgressClient.new()
	entry._save_store = store
	entry._field = field
	entry._field_slot = 0
	entry.services.client = client
	store.progress.networkId = MY_ID
	for owner in ["", MY_ID, THEIR_ID]:
		entry.services.visited_island = owner
		for map_id in [96, 122]:
			entry._on_island_progress_requested(map_id)
	assert_eq(store.saves, 0)
	assert_true(client.requests.is_empty())
	entry.services.visited_island = ""
	for map_id in [97, 109, 121]:
		field.story.progress = store.progress.duplicate(true)
		field.story.progress.parameter.standardProgressPoints = 0
		entry._on_island_progress_requested(map_id)
		assert_eq(store.progress.parameter.standardProgressPoints, 5)
	store.progress["islandVisit"] = {"island_id": THEIR_ID, "service_id": "a".repeat(32)}
	field.story.progress = store.load_slot(0).progress
	for points in [10, 15]:
		entry._on_island_progress_requested(109)
		assert_eq(store.progress.parameter.standardProgressPoints, points)
	assert_true(client.requests.is_empty())
	entry.free()
	field.free()
	client.free()


class EmptyIslandStore extends IslandStore:
	func load_slot(_slot: int) -> Dictionary:
		return {"status": "empty", "occupied": false, "progress": progress.duplicate(true)}


func test_native_continue_refreshes_an_occupied_slot_only_once() -> void:
	var entry := IslandEntry.new()
	var store := IslandStore.new()
	entry._save_store = store
	entry._runtime = Context.new()
	entry._runtime.scene = Context.SAVE_SELECT
	store.progress.networkId = MY_ID
	store.progress.islandDay = 1
	store.progress.openedBoxes = [38, 97, 109, 121]
	var effect := {"slot": 0, "target": 13}
	assert_true(entry._enter_field(effect))
	assert_eq(store.saves, 1)
	assert_eq(store.progress.openedBoxes, [38])
	var stock: Dictionary = store.progress.islandStock.duplicate(true)
	assert_true(entry._enter_field(effect))
	assert_eq(store.saves, 1)
	assert_eq(store.progress.islandStock, stock)
	entry._save_store = EmptyIslandStore.new()
	assert_true(entry._enter_field({"slot": 0, "target": 12}))
	assert_eq(entry._save_store.saves, 0)
	entry.free()


func test_native_island_refresh_on_entry_is_saved_once() -> void:
	var entry := IslandEntry.new()
	var client := ProgressClient.new()
	entry.services.client = client
	entry._runtime = Context.new()
	var empty := EmptyIslandStore.new()
	entry._save_store = empty
	entry.services.send_island_entry(0)
	assert_eq(empty.saves, 0)
	assert_true(client.requests.is_empty())
	var store := IslandStore.new()
	entry._save_store = store
	store.progress.openedBoxes = range(96, 123)
	store.progress.islandDay = 1
	store.progress.parameter.standardProgressPoints = 24
	entry.services.send_island_entry(0)
	assert_eq(store.saves, 1)
	assert_eq(store.progress.openedBoxes, [96, 122])
	var stock: Dictionary = store.progress.islandStock.duplicate(true)
	entry.services.send_island_entry(0)
	assert_eq(store.saves, 1)
	assert_eq(store.progress.islandStock, stock)
	assert_eq(client.requests.back().body.snapshot.level, 2)
	assert_eq(client.requests.back().body.snapshot.experience, [4, 40])
	entry.free()
	client.free()


func test_story_island_wins_accumulate_without_a_visit_or_network() -> void:
	var store: IslandStore = IslandStore.new()
	store.progress["networkId"] = MY_ID
	var entry: IslandEntry = IslandEntry.new()
	var field: ProgressField = ProgressField.new()
	var client: ProgressClient = ProgressClient.new()
	entry._save_store = store
	entry._runtime = Context.new()
	entry._field = field
	entry._field_slot = 0
	entry.services.client = client
	field.story.progress = store.progress.duplicate(true)
	entry._on_island_progress_requested(109)
	assert_eq(store.progress.parameter.standardProgressPoints, 5)
	field.story.progress["islandVisit"] = {"island_id": THEIR_ID, "service_id": "a".repeat(32)}
	entry._on_island_progress_requested(110)
	assert_eq(store.progress.parameter.standardProgressPoints, 10)
	assert_eq(store.progress.parameter.islandLocalWins, 2)
	assert_false(entry.field_returned)
	assert_false(field.frozen)
	assert_eq(entry.services.timeout_message, "")
	assert_true(client.requests.is_empty())
	assert_eq(entry._runtime.warning_kind, 0)
	entry.services.account_id = MY_ID
	entry.services.send_island_entry(0)
	assert_eq(client.requests.back().body.local_wins, 2)
	assert_eq(entry.services.store_island_entry_points(0, {"standard_points": 17, "local_wins": 2}), OK)
	assert_eq(store.progress.parameter.standardProgressPoints, 17)
	entry.free()
	field.free()
	client.free()


func test_island_progress_reports_each_win_without_pausing_or_waiting() -> void:
	var store := IslandStore.new()
	store.progress["networkId"] = MY_ID
	var original := store.progress.duplicate(true)
	var entry := IslandEntry.new()
	var field := ProgressField.new()
	var client := ProgressClient.new()
	entry._save_store = store
	entry._field = field
	entry._field_slot = 0
	entry.services.client = client
	entry.services.account_id = MY_ID
	entry.services.visit_account = MY_ID
	entry.services.visited_island = THEIR_ID
	entry.services.visit_service = "a".repeat(32)
	field.story.progress = store.progress.duplicate(true)
	for map_id: int in [109, 110]:
		entry._on_island_progress_requested(map_id)
		assert_false(field.frozen)
		var sent: Dictionary = client.requests.back()
		assert_true(sent.send_only)
		assert_eq(sent.operation, "island-progress")
		assert_eq(sent.path, "/island/progress")
		assert_eq(sent.body, {"island_id": THEIR_ID, "map": map_id})
		assert_eq(sent.service_id, entry.services.visit_service)
	assert_eq(client.requests.size(), 2)
	assert_ne(client.requests[0].key, client.requests[1].key)
	assert_eq(store.progress, original)
	assert_true(entry.services.pending.is_empty())
	entry.free()
	field.free()
	client.free()


func test_enter_island_requires_saved_state_and_no_pending_market_transaction() -> void:
	var store := IslandStore.new()
	var entry := IslandEntry.new()
	entry._runtime = Context.new()
	entry._runtime.save_slots = [true, false]
	entry._save_store = store
	store.progress["networkId"] = MY_ID
	entry.services.account_id = MY_ID
	var request := {"island_id": THEIR_ID, "boxes": 1, "service_id": "a".repeat(32)}
	store.error = ERR_FILE_CANT_WRITE
	entry._enter_island(request)
	assert_push_error("未知岛状态保存失败")
	assert_false(entry.field_started)
	assert_false(entry.prime_closed)
	assert_eq(entry.services.visited_island, "")
	assert_eq(entry._runtime.warning_kind, 0)
	store.error = OK
	store.progress["pendingMarketTransaction"] = {}
	var saves := store.saves
	entry._enter_island(request)
	assert_push_error("待确认的市场交易")
	assert_eq(store.saves, saves)
	assert_false(entry.field_started)
	store.progress.erase("pendingMarketTransaction")
	store.progress.openedBoxes = [38, 121]
	store.progress.warpEnabled = {"38": true}
	entry._enter_island(request)
	assert_eq(store.progress.openedBoxes, [38, 121], "P021 客岛宝箱不能写入本岛")
	assert_eq(store.progress.warpEnabled, {"38": true})
	assert_true(entry.field_started)
	assert_true(entry.prime_closed)
	assert_eq(entry.services.visited_island, THEIR_ID)
	entry.free()


## `Param_stdSET@0x76B5C`：每级 `20 × level` 累加，满 99000 点写死成 99 级／1980／1980。
## P026、P027 · Param_stdSET:6–24。升到 99 级后仍能继续累计到 1980 点。
func test_standard_progress_level_boundaries_and_saturation() -> void:
	for sample in [
		[0, 1, 0, 20], [19, 1, 19, 20], [20, 2, 0, 40],
		[59, 2, 39, 40], [60, 3, 0, 60],
		[97019, 98, 1959, 1960], [97020, 99, 0, 1980], [98999, 99, 1979, 1980],
		[99000, 99, 1980, 1980], [99001, 99, 1980, 1980],
	]:
		var result := Story.standard_progress(sample[0])
		assert_eq([result.level, result.point_remainder, result.next_level_threshold],
			sample.slice(1), "总点数 %d" % sample[0])


func test_standard_progress_folds_like_param_std_set() -> void:
	assert_eq(Story.standard_progress(0), {"level": 1, "point_remainder": 0,
		"next_level_threshold": 20}, "0 点就是 1 级、本级 0/20")
	assert_eq(Story.standard_progress(20), {"level": 2, "point_remainder": 0,
		"next_level_threshold": 40}, "20 点刚好升到 2 级")
	assert_eq(Story.standard_progress(35), {"level": 2, "point_remainder": 15,
		"next_level_threshold": 40}, "余点落本级")
	assert_eq(Story.standard_progress(99000), {"level": 99, "point_remainder": 1980,
		"next_level_threshold": 1980}, "满点走原生的钳位分支")


## 编号的 3-4-4 分组、中间四位掩码与合法性判定（原生 `Online_phnCONVERT2`／`Online_phnIsERROR`）。
func test_island_id_formatting_matches_the_native_helpers() -> void:
	assert_eq(IslandId.grouped_text(MY_ID), "011-2345-6789", "本人编号按 3-4-4 分组")
	assert_eq(IslandId.masked(MY_ID), "011-XXXX-6789", "别人的编号掩掉中间四位")
	assert_eq([IslandId.input_text("012"), IslandId.input_text("0121"),
		IslandId.input_text("0121234567"), IslandId.input_text(MY_ID)],
		["012", "012-1", "012-123-4567", "011-2345-6789"], "编辑中按原生规则分组")
	assert_true(IslandId.is_valid(MY_ID), "11 位、01 开头、两组四位非 0")
	for invalid in ["011234567", "00123456789", "11123456789", "0100001234", "0112340000", "0100010001"]:
		assert_false(IslandId.is_valid(invalid), invalid)
	assert_false(IslandId.is_valid("0112345678"), "10 位不算")
	assert_false(IslandId.is_valid("02123456789"), "不是 01 开头不算")
	assert_false(IslandId.is_valid("01100006789"), "中间四位全 0 不算")
	assert_false(IslandId.is_valid("01123450000"), "末四位全 0 不算")
	assert_false(IslandId.is_valid("02123456789"), "兼容服务不按后九位合并不同身份")
	assert_true(IslandId.is_valid("01123456788"))


## 进未知岛菜单：`PUT/GET /island` 的回执直接就是信息卡数据，光标从 0 起。
func test_failed_queries_do_not_open_or_replace_pages() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	for operation in ["island-entry", "island-random-list", "island-favorites", "island-logs"]:
		assert_eq(island.complete(context, operation, 0, {"message": "连接失败"}), ERR_CANT_CONNECT)
		assert_push_error("未知岛请求失败")
		assert_false(island.open)
		assert_true(island.pending_error.is_empty())
		assert_true(island.notices.is_empty())


func test_failed_mutations_preserve_request_without_scene_error() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	context.network_request_pending = true
	for operation: String in ["island-target", "island-visit", "island-favorite-add",
			"island-favorite-delete"]:
		assert_eq(island.complete(context, operation, 503, {"message": "unavailable"}), ERR_CANT_CONNECT)
		assert_push_error("未知岛请求失败")
		assert_true(context.network_request_pending)
		assert_true(island.pending_error.is_empty())
		assert_true(island.notices.is_empty())


func test_invalid_favorite_id_is_not_reported_as_self_favorite() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	context.network_request_pending = true
	assert_eq(island.complete(context, "island-favorite-add", 400,
		{"error": "invalid_island_id", "message": "invalid identifier"}), ERR_INVALID_DATA)
	assert_push_error("未知岛响应无效")
	assert_true(context.network_request_pending)
	assert_true(island.notices.is_empty())
	assert_true(island.pending_error.is_empty())


func test_favorite_business_rejections_keep_their_native_notices() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	context.network_request_pending = true
	assert_eq(island.complete(context, "island-favorite-add", 400,
		{"error": "self_favorite", "message": "own island"}), OK)
	assert_eq(island.take_notices(), [Msg.Id.ISLAND_FAVORITE_SELF])
	context.network_request_pending = true
	assert_eq(island.complete(context, "island-favorite-add", 409,
		{"error": "favorite_limit", "message": "list full"}), OK)
	assert_eq(island.take_notices(), [Msg.Id.ISLAND_FAVORITE_LIMIT])


func test_random_visit_uses_island_id_not_account_name() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-random-list", 200,
		{"islands": [{"id": THEIR_ID, "username": "different_account"}]})
	var action: Dictionary = context._pending_effects.back().action
	assert_eq([action.kind, action.id], ["island-target", THEIR_ID])
	assert_eq(int(island.target_origin_pending), island.Origin.RANDOM)


func test_invalid_lists_do_not_replace_existing_state_or_report_success() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.favorites = [{"id": MY_ID}]
	island.log_entries = [{"id": THEIR_ID}]
	island.page = island.Page.LIST
	for pair in [["island-random-list", "islands"], ["island-favorites", "favorites"],
			["island-logs", "logs"], ["island-favorite-delete", "favorites"],
			["island-favorite-add", "favorites"]]:
		for value in [null, [{"id": THEIR_ID}, {"id": "bad"}]]:
			var payload: Dictionary = {pair[1]: value}
			assert_eq(island.complete(context, pair[0], 200, payload), ERR_INVALID_DATA)
			assert_push_error("未知岛列表响应格式无效")
			assert_true(island.pending_error.is_empty())
			assert_eq(int(island.page), island.Page.LIST)
			assert_eq(island.favorites, [{"id": MY_ID}])
			assert_eq(island.log_entries, [{"id": THEIR_ID}])
			assert_true(island.take_notices().is_empty())
	assert_true(context._pending_effects.is_empty(), "坏随机列表不能发访问请求")


func test_native_island_identity_uses_service_ids() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-entry", 200, {"id": MY_ID,
		"snapshot": {"level": 2, "experience": [1, 40]}, "visits": 0, "my_visits": 0})
	for invalid in [null, "", "02123456789"]:
		assert_eq(island.complete(context, "island-target", 200,
			{"island": {"id": invalid}}), ERR_INVALID_DATA)
		assert_push_error("未知岛目标身份无效")
		assert_true(island.target.is_empty())
	for id in [MY_ID, "01123456788"]:
		assert_eq(island.complete(context, "island-target", 200,
			{"island": {"id": id}, "snapshot": {"level": 2, "experience": [1, 40]}}), OK)
		assert_eq(island._is_self(), id == MY_ID)


func test_native_favorite_visit_keeps_the_selected_target() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-favorites", 200, {"favorites": [
		{"id": THEIR_ID, "display_name": "C", "level": 6, "visits": 3, "my_visits": 2}]})
	island.dispatch(context, TouchCode.Key.OK)
	var lookup: Dictionary = context._pending_effects.back().action
	assert_eq([lookup.kind, lookup.id], ["island-target", THEIR_ID])
	island.complete(context, "island-target", 200, {"island": {"id": THEIR_ID,
		"display_name": "C", "visits": 3, "my_visits": 2},
		"snapshot": {"level": 6, "experience": [0, 120]}})
	island.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(island.modal_id), Msg.Id.ISLAND_ENTER_CONFIRM)
	context.advance_phases(0.2)
	island.dispatch_modal(context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	island.run(context)
	var visit: Dictionary = context._pending_effects.back().action
	assert_eq([visit.kind, visit.id], ["island-visit", THEIR_ID])


func test_invalid_island_identity_never_opens_or_enters_a_page() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	context.network_request_pending = true
	assert_eq(island.complete(context, "island-entry", 200, {}), ERR_INVALID_DATA)
	assert_push_error("未知岛身份响应无效")
	assert_false(island.open)
	for operation: String in ["island-target", "island-visit"]:
		assert_eq(island.complete(context, operation, 200, {"island": {"id": "bad"}}),
			ERR_INVALID_DATA)
		assert_push_error("未知岛目标身份无效")
		assert_true(island.target.is_empty())
		assert_true(island.enter_request.is_empty())
	assert_true(context.network_request_pending)


func test_entry_opens_the_menu_with_my_profile() -> void:
	var context: RefCounted = Context.new()
	context.island_runtime.complete(context, "island-entry", 200, {
		"id": MY_ID, "username": "player_a", "display_name": "A",
		"snapshot": {"level": 7, "experience": [12, 40]},
		"visits": 3, "my_visits": 5, "likes": 1,
	})
	var island: Object = context.island_runtime
	assert_true(island.open, "回执有效就进主页")
	assert_eq(int(island.page), island.Page.LIST, "落在四入口菜单")
	assert_eq(str(island.my.id), MY_ID, "自己的未知岛编号来自服务端")
	assert_eq(int(island.my.level), 7, "等级取自快照")
	assert_eq(island.my.experience, [12, 40], "经验取本级剩余／阈值")
	assert_eq([int(island.my.visits), int(island.my.my_visits)], [3, 5], "两个访问次数各自落位")


func test_island_pages_wait_for_the_previous_window() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-entry", 200, {"id": MY_ID,
		"snapshot": {"level": 2, "experience": [1, 40]}, "visits": 0, "my_visits": 0})
	context.scene = context.NETWORK
	context.window_state = 4
	context.present_view()
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(context.window_state, -1)
	assert_eq(int(island.page), island.Page.LIST, "旧页收起前不切换")
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(context.modal_state, 0, "收窗期间不接受下一页的输入")
	context.advance_phases(0.25)
	context.tick(0.0)
	assert_eq(int(island.page), island.Page.TARGET)
	assert_eq(context.window_state, 1)
	context.advance_phases(0.25)
	context._dispatch_key(TouchCode.Key.BACK)
	assert_eq(int(island.page), island.Page.TARGET)
	context.advance_phases(0.25)
	context.tick(0.0)
	assert_eq(int(island.page), island.Page.LIST)


## 主页 OK 进本人资料页不再发请求；再按 OK 开「要进入未知岛吗?」确认。
func test_my_island_target_and_enter_confirmation() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-entry", 200, {"id": MY_ID,
		"snapshot": {"level": 2, "experience": [1, 40]}, "visits": 0, "my_visits": 0})
	island.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(island.page), island.Page.TARGET, "0 号入口开资料页")
	assert_eq(int(island.target_origin), island.Origin.SELF, "来源是本人")
	island.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(context.modal_state), 1, "OK 开模态确认框")
	assert_eq(int(island.modal_id), Msg.Id.ISLAND_ENTER_CONFIRM, "正文是 324 要进入未知岛吗?")
	assert_eq(int(context.modal_selection), 0, "光标默认停在「是」")
	context.advance_phases(0.2)
	island.dispatch_modal(context, TouchCode.Key.OK)
	assert_eq(int(context.modal_state), -1, "确认后开始收框")
	context.advance_phases(0.2)
	island.run(context)
	var effect: Dictionary = context._pending_effects.back()
	assert_eq(str(effect.action.kind), "island-visit", "选「是」发进岛请求")
	assert_eq(str(effect.action.id), MY_ID, "进岛请求带的是编号")


## 进岛回包：把访问计数刷新回来，并请求宿主落到未知岛地图（原生 map 97 / tile 15,13）。
func test_visit_result_requests_the_island_map() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-entry", 200, {"id": MY_ID,
		"snapshot": {"level": 2, "experience": [1, 40]}, "visits": 0, "my_visits": 0})
	island.complete(context, "island-visit", 200, {
		"island": {"id": THEIR_ID, "display_name": "B", "visits": 4, "my_visits": 6},
		"snapshot": {"level": 3, "experience": [0, 60], "day": 12.0,
			"stock": {"equipment": [2000.0], "books": [4000.0]}},
		"boxes": 1,
		"service_id": "b".repeat(32),
	})
	assert_eq(int(island.enter_request.map_id), 97, "目的地图是未知岛 m97")
	assert_eq([int(island.enter_request.tile_x), int(island.enter_request.tile_y)], [15, 13],
		"落点是原生 hero_tile (15, 13)")
	assert_eq(int(island.page), island.Page.LIST, "回包后回主页")
	assert_eq(int(island.my.level), 2, "进岛回包不能把自己的等级冲成对方的")
	assert_eq(int(island.my.visits), 0, "进岛回包不能把自己的计数冲成未知")
	assert_eq(int(island.target.level), 3, "资料页数据来自对方快照")
	assert_eq(island.enter_request.host_progress,
		{"level": 3, "point_remainder": 0, "next_level_threshold": 60})
	assert_eq(island.enter_request.island_day, 12)
	assert_eq(island.enter_request.get("stock"), {"equipment": [2000.0], "books": [4000.0]})
	assert_eq(island.enter_request.boxes, 1)
	assert_eq(island.enter_request.service_id, "b".repeat(32))


## 喜欢列表：OK 进目标资料页（state 24），48 开删除确认，接受后按编号发删除请求。
func test_favorite_list_opens_target_and_confirms_delete() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-favorites", 200, {"favorites": [
		{"id": "01234567890", "display_name": "B", "level": 5, "visits": 2, "my_visits": 1},
		{"id": THEIR_ID, "display_name": "C", "level": 6, "visits": 3, "my_visits": 2},
	]})
	assert_eq(int(island.page), island.Page.FAVORITE, "落在喜欢列表页")
	island.dispatch(context, TouchCode.Pad.DOWN)
	assert_eq(int(island.favorite_selected), 1, "下键移动光标")
	island.dispatch(context, TouchCode.Key.OK)
	assert_eq(str(context._pending_effects.back().action.kind), "island-target",
		"OK 先取选中那条的资料")
	island.complete(context, "island-target", 200, {"island": {"id": THEIR_ID,
		"display_name": "C", "visits": 3, "my_visits": 2},
		"snapshot": {"level": 6, "experience": [0, 120]}})
	assert_eq(int(island.page), island.Page.TARGET, "回执到后进目标资料页")
	assert_eq(int(island.target_origin), island.Origin.FAVORITE, "来源是喜欢列表")
	island.dispatch(context, TouchCode.Key.BACK)
	assert_eq(int(island.page), island.Page.FAVORITE, "BACK 回喜欢列表")
	island.dispatch(context, UI_PANEL_KEY)
	assert_eq(int(island.modal_id), Msg.Id.ISLAND_FAVORITE_REMOVE_CONFIRM, "48 开 318 删除确认")
	context.advance_phases(0.2)
	island.dispatch_modal(context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	island.run(context)
	assert_eq(str(context._pending_effects.back().action.kind), "island-favorite-delete",
		"选「是」发删除请求")
	assert_eq(str(context._pending_effects.back().action.id), THEIR_ID, "删的是选中那条的编号")


## 访问记录：原生本页 OK 不生效，48 才对选中的那条开「加喜欢」确认（317）。
func test_log_page_uses_the_48_key_only() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-logs", 200, {"logs": [
		{"id": THEIR_ID, "display_name": "B", "level": 3, "visits": 1, "at": 1700000000},
	]})
	assert_eq(int(island.page), island.Page.LOG, "落在访问记录页")
	island.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(island.modal_id), 0, "OK 在浏览态不生效")
	island.dispatch(context, UI_PANEL_KEY)
	assert_eq(int(island.modal_id), Msg.Id.ISLAND_FAVORITE_CONFIRM, "48 开 317 加喜欢确认")
	context.advance_phases(0.2)
	island.dispatch_modal(context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	island.run(context)
	assert_eq(str(context._pending_effects.back().action.kind), "island-favorite-add",
		"选「是」发加喜欢请求")
	assert_eq(str(context._pending_effects.back().action.id), THEIR_ID, "加的是选中那条的编号")


## 不加喜欢进自己：随机访问页的 48 只在 origin 不是本人时开确认。
func test_like_confirmation_is_not_offered_for_my_own_island() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-entry", 200, {"id": MY_ID,
		"snapshot": {"level": 1, "experience": [0, 20]}})
	island.dispatch(context, TouchCode.Key.OK)
	island.dispatch(context, UI_PANEL_KEY)
	assert_eq(int(island.modal_id), 0, "本人资料页没有加喜欢入口")


## 喜欢页的「添加」：数字键盘输入对方编号，满 11 位不再追加，提交后发加喜欢请求。
func test_favorite_input_types_an_id_and_submits() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-entry", 200, {"id": MY_ID,
		"snapshot": {"level": 1, "experience": [0, 20]}})
	island.complete(context, "island-favorites", 200, {"favorites": []})
	island.dispatch(context, IslandRuntime.KEY_ADD)
	assert_true(island.input_open and not island.input_editing, "「添加」按钮选中编号行，不立即输入")
	island.dispatch(context, TouchCode.Key.OK)
	for digit: int in [0, 1, 9, 8, 7, 6, 5, 4, 3, 2, 1]:
		island.dispatch(context, IslandRuntime.KEY_DIGIT_0 + digit)
	assert_eq(str(island.input_text), THEIR_ID, "数字键按顺序追加")
	island.dispatch(context, IslandRuntime.KEY_DIGIT_0 + 7)
	assert_eq(str(island.input_text), THEIR_ID, "满 11 位后不再追加")
	island.dispatch(context, TouchCode.Key.OK)
	assert_true(island.input_submit_selected, "完成编辑后移到提交按钮")
	island.dispatch(context, TouchCode.Key.OK)
	var effect: Dictionary = context._pending_effects.back()
	assert_eq([str(effect.action.kind), str(effect.action.id)], ["island-favorite-add", THEIR_ID],
		"提交按输入的编号加喜欢")
	var entry := IslandEntry.new()
	var client := ProgressClient.new()
	autofree(entry)
	autofree(client)
	entry.services.client = client
	entry.services.send_detail(effect.action)
	assert_eq([client.last_method, client.requests[0].operation, client.requests[0].path,
		client.requests[0].body], [HTTPClient.METHOD_POST, "island-favorite-add",
		"/island/favorites", {"id": THEIR_ID}], "添加请求必须携带指定编号")
	island.complete(context, "island-favorite-add", 201, {"favorites": [
		{"id": THEIR_ID, "level": 3, "visits": 0, "my_visits": 0}]})
	assert_false(island.input_open, "回包后关输入态")
	assert_eq(island.favorites.size(), 1, "回包带回新的喜欢列表")


func test_empty_favorites_and_gamepad_number_pad() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.open = true
	island.complete(context, "island-favorites", 200, {"favorites": []})
	island.dispatch(context, TouchCode.Pad.DOWN)
	assert_true(island.input_open, "空列表也可以进入编号输入")
	context.scene = context.NETWORK
	context.window_state = 4
	island.dispatch(context, context.device_keycode_to_native(KEY_ENTER))
	assert_eq(context.device_keycode_to_native(KEY_RIGHT), NumberPad.Key.RIGHT)
	island.dispatch(context, context.device_keycode_to_native(KEY_RIGHT))
	island.dispatch(context, context.device_keycode_to_native(KEY_SPACE))
	assert_eq(island.input_text, "2", "方向选择数字后用输入键写入")
	island.dispatch(context, NumberPad.Key.DOWN)
	island.dispatch(context, NumberPad.Key.LEFT)
	island.dispatch(context, NumberPad.Key.DIGIT)
	assert_eq(island.input_text, "24")
	var entry := IslandEntry.new()
	entry._runtime = context
	add_entry_overlay_fixture(entry)
	var digit := InputEventKey.new()
	digit.physical_keycode = KEY_3
	digit.pressed = true
	assert_true(entry._handle_prime_key_event(digit))
	context._dispatch_key(context._keys.pop_front())
	assert_eq(island.input_text, "243", "数字键经过入口和页面分派输入编号")
	entry.free()


## OK 先进入编辑，满位提交仍拒绝无效编号及自己的编号。
func test_favorite_input_rejects_invalid_and_self() -> void:
	var context: RefCounted = Context.new()
	var island: Object = context.island_runtime
	island.complete(context, "island-entry", 200, {"id": MY_ID,
		"snapshot": {"level": 1, "experience": [0, 20]}})
	island.complete(context, "island-favorites", 200, {"favorites": []})
	island.dispatch(context, IslandRuntime.KEY_ADD)
	island.dispatch(context, TouchCode.Key.OK)
	assert_true(island.input_editing and island.take_notices().is_empty(), "空行 OK 只进入编辑，不提交")
	for digit: int in [0, 2, 1, 2, 3, 4, 5, 6, 7, 8, 9]:
		island.dispatch(context, IslandRuntime.KEY_DIGIT_0 + digit)
	island.dispatch(context, TouchCode.Key.OK)
	island.dispatch(context, TouchCode.Key.OK)
	assert_eq(island.take_notices(), [Msg.Id.ISLAND_INPUT_INVALID], "不是 01 开头提示 276")
	# 上下键清空并退出输入态（原生 LEFT／RIGHT 的清空分支），再重新打开。
	island.dispatch(context, TouchCode.Pad.DOWN)
	island.dispatch(context, TouchCode.Pad.DOWN)
	assert_false(island.input_open, "清空后回浏览态")
	island.dispatch(context, IslandRuntime.KEY_ADD)
	island.dispatch(context, TouchCode.Key.OK)
	for index in range(MY_ID.length()):
		island.dispatch(context, IslandRuntime.KEY_DIGIT_0 + int(MY_ID[index]))
	assert_eq(str(island.input_text), MY_ID, "输入满 11 位")
	island.dispatch(context, TouchCode.Key.OK)
	island.dispatch(context, TouchCode.Key.OK)
	assert_eq(island.take_notices(), [Msg.Id.ISLAND_FAVORITE_SELF], "加自己提示 312")


## 模态相位已经停了（例如进岛后 Prime 不再 tick）时不能把键永远吃掉：路由会把这个框丢掉，
## 相位已经归零的残留标识才允许清理；负相位由通用播放器继续关闭。
func test_stale_modal_does_not_swallow_every_key() -> void:
	var context: RefCounted = Context.new()
	context.scene = 15
	context.network_menu_open = true
	context.network_selected = 0
	context.island_runtime.modal_id = Msg.Id.ISLAND_ENTER_CONFIRM
	context.modal_state = 0
	context.network_runtime._dispatch_network_key(context, TouchCode.Pad.DOWN)
	assert_eq(int(context.island_runtime.modal_id), 0, "已经隐藏的框清掉残留标识")
	assert_eq(int(context.modal_state), 0)
	assert_eq(int(context.network_selected), 1, "同一次按键继续交给网络菜单")


## 网络页的 paint 没有 `slot_substate`（那是存档页的键）：模态框照样要能画出来。
## 曾经因为属性访问直接报「Invalid access to property or key 'slot_substate'」把游戏打崩。
func test_network_modal_paints_without_slot_substate() -> void:
	var dialog: Node = load("res://game/prime/network/dialog_view/dialog_view.tscn").instantiate()
	add_child_autofree(dialog)
	assert_true(dialog.configure(get_node("/root/AssetCatalog")), "对话框页装得上资源")
	var paint := {"scene": 15, "modal_state": 2, "modal_selection": 0}
	dialog.apply_requests({"modal": 2}, paint)
	assert_true(dialog.overlay_active(paint), "模态开着一律压整层")
	assert_gt(dialog.modal_layout(paint).size(), 0, "兜底正文也能算出来")
	assert_eq(dialog.regions(paint).size(), 0, "开窗期间不接受按钮输入")
	paint.modal_state = 4
	dialog.present(paint)
	assert_eq(dialog.regions(paint).size(), 2, "是／否两颗键")


## 网络页的按键入口（`network_runtime._dispatch_network_key`）：未知岛没开时菜单自己收键，
## 开着时交给本模块——这是宿主唯一入口，单独守一次（`is_open` 这类接口少一个就在这里炸）。
func test_network_key_router_hands_keys_to_the_island_module() -> void:
	var context: RefCounted = Context.new()
	context.scene = 15
	context.set_notice(context.NETWORK, context.view.notice_resource(context.NETWORK))
	context.window_state = 4
	context.network_menu_open = true
	context.network_selected = 0
	context.network_runtime._dispatch_network_key(context, TouchCode.Pad.DOWN)
	assert_eq(int(context.network_selected), 1, "未知岛没开时网络菜单自己收键")
	context.island_runtime.complete(context, "island-entry", 200, {"id": MY_ID,
		"snapshot": {"level": 1, "experience": [0, 20]}})
	context.advance_phases(1.0)
	context.network_runtime._dispatch_network_key(context, TouchCode.Pad.DOWN)
	assert_eq(int(context.island_runtime.selected), 1, "未知岛开着时键交给它")
	context.network_runtime._dispatch_network_key(context, TouchCode.Key.BACK)
	assert_true(context.island_runtime.is_open(), "收窗期间保留未知岛菜单")
	context.advance_phases(0.25)
	context.tick(0.0)
	assert_false(context.island_runtime.is_open(), "BACK 关掉未知岛菜单")
	assert_eq(int(context.island_runtime.selected), 2, "关掉后光标回到网络菜单的未知岛一项")


## 进岛时「读档就落在别的图上」要三处一起改：`mapId`、`player` 与**主角演员记录**。
## 只改 `player` 的话画面上的主角还留在存档的原坐标（换到 40×30 的岛上可能直接站在墙里）。
func test_place_hero_moves_the_actor_record_too() -> void:
	var progress: Dictionary = Story.initial_progress(0)
	progress["camera"] = {"x": 3, "y": 4}
	Story.place_hero(progress, 97, Vector2i(15, 13))
	assert_eq(int(progress["mapId"]), 97, "地图号写进去")
	assert_eq(progress["player"], {"x": 15, "y": 13}, "模型坐标写进去")
	assert_eq(progress["camera"], null, "旧相机全空，焦点改跟主角")
	var hero: Dictionary = {}
	for actor: Variant in progress["actors"]:
		if actor is Dictionary and int(actor.get("id", -1)) == 0:
			hero = actor
	assert_eq([int(hero.get("x", -1)), int(hero.get("y", -1))], [15, 13], "主角演员记录同步")


## 未知岛每日刷新（原生 `Game_saveIsRefresh` → `Game_saveRefresh`）：跨天才重掷，
## 刷新把 25 张岛图的宝箱恢复成存在，城镇地图的已开宝箱不受影响。
## P035–P037 · Game_saveIsRefresh:11–24。固定零偏移时区，入参已完成服务时间校正。
func test_island_day_rolls_at_noon_not_midnight() -> void:
	var midnight := Time.get_unix_time_from_datetime_string("2025-12-31T00:00:00")
	var before_noon := Story.island_day(midnight + 43199)
	assert_eq(before_noon, Story.island_day(midnight))
	assert_eq(Story.island_day(midnight + 43200), before_noon + 1)
	assert_eq(Story.island_day(midnight + 86340), Story.island_day(midnight + 86460))


func test_island_daily_refresh_uses_the_native_day_and_boxes() -> void:
	assert_eq(Story.island_day(0.0), 0, "0 秒是第 0 天（+12h 内）")
	assert_eq(Story.island_day(43200.0), 1, "过 12 小时算下一天")
	assert_eq(Story.island_day(86399.0), 1, "12h..36h 是同一天")
	var items: Array = []
	for index in range(8):
		items.append({"id": 2000 + index, "type": 2})
	for index in range(6):
		items.append({"id": 4000 + index, "type": 4})
	# 有品级的书原表没有购买价（进店只能拒绝成交），原版抽货架时也不收进候选表。
	items.append({"id": 4006, "type": 4, "grade_index": 1})
	items.append({"id": 4007, "type": 4, "grade_index": 2})
	var roll := func(limit: int) -> int: return limit - 1
	var progress := {"openedBoxes": [5, 109], "islandDay": 0, "islandStock": {}}
	assert_true(Story.refresh_island(progress, 1, items, roll), "新的一天要刷新")
	assert_eq(progress["openedBoxes"], [5], "只清 97..121 的宝箱，城镇的保留")
	assert_eq(progress["islandStock"].equipment.size(), 5, "装备货架 5 件")
	assert_eq(progress["islandStock"].books.size(), 5, "技能书货架 5 件")
	assert_true(int(progress["islandStock"].equipment[0]) >= 2000, "装备取自第 2 组")
	assert_true(int(progress["islandStock"].books[0]) >= 4000, "技能书取自第 4 组")
	assert_false(progress["islandStock"].books.has(4006), "有品级的书不进书货架")
	assert_false(progress["islandStock"].books.has(4007), "两档有品级的书都不进")
	assert_false(Story.refresh_island(progress, 1, items, roll), "同一天不再刷新")
	var bits: int = Story.island_box_bitmap({"openedBoxes": [97, 121]})
	assert_eq(bits, 1 | (1 << 24), "导出仅记录已开的 m97／m121")


## 进岛同时开放岛群与民居25，不开放其他民居，也不扩大每日宝箱范围。
func test_island_entry_enables_the_cluster() -> void:
	var progress := {"warpEnabled": {"5": true, "146": false, "145": false}}
	Story.enable_island_cluster(progress)
	assert_eq(progress["warpEnabled"]["5"], true, "城镇原有的开放标志不动")
	assert_eq(progress["warpEnabled"]["98"], true, "m98 可以走")
	assert_eq(progress["warpEnabled"]["121"], true, "m121 也可以走")
	assert_true(progress["warpEnabled"]["146"] and progress["warpEnabled"]["97"],
		"民居25与未知岛1的往返目标都开放")
	assert_false(progress["warpEnabled"]["145"] or Story.is_island_map(146),
		"不开放相邻民居，不把民居25计入岛群宝箱范围")
## 进岛时用对方的 25 位覆盖 97..121 的宝箱状态（原生 `Map_boxSetData`），城镇地图不动。
func test_apply_island_boxes_replaces_only_the_island_cluster() -> void:
	var progress := {"openedBoxes": [5, 97, 120]}
	Story.apply_island_boxes(progress, 1 | (1 << 13))
	assert_eq(progress["openedBoxes"], [5, 97, 100, 101, 102, 110],
		"城镇 5 保留；岛群的 120 被位图覆盖（m97 与 m110 已取走）")


## 旧版把没有购买价的技能书也收进了候选表，存档里因此可能留着「按今天的规则抽不出来」的书。
## 同一天进岛也要把这种货架重掷一次，且不碰宝箱（不能把当天已经开掉的箱子还回去）。
func test_island_repairs_a_shelf_that_the_rules_cannot_produce() -> void:
	var items: Array = []
	for index in range(6):
		items.append({"id": 2000 + index, "type": 2})
		items.append({"id": 4000 + index, "type": 4})
	var roll := func(limit: int) -> int: return limit - 1
	var progress := {"openedBoxes": [5], "islandDay": 3,
		"islandStock": {"equipment": [2000], "books": [4006]}}
	assert_true(Story.refresh_island(progress, 3, items, roll), "抽不出来的书 → 同一天也重掷")
	assert_false(progress["islandStock"].books.has(4006), "重掷后不再出现没有购买价的书")
	assert_eq(progress["islandStock"].books.size(), 5, "重掷后书货架仍是 5 件")
	assert_eq(progress["openedBoxes"], [5], "只重掷货架，宝箱不动")
	var valid := {"openedBoxes": [5], "islandDay": 3,
		"islandStock": {"equipment": [2000], "books": [4000]}}
	assert_false(Story.refresh_island(valid, 3, items, roll), "规则内抽得出的货架同一天不动")


## 岛商店取货：货架组 1 读装备、组 3 读技能书（原生 `Field_Item_Buy_SetList` 的两档）。
func test_island_shelf_maps_item_groups_to_the_stock() -> void:
	var stock := {"equipment": [2001, 2003], "books": [4002]}
	assert_eq(Story.island_shelf(stock, 1), [2001, 2003], "货架组 1 是装备")
	assert_eq(Story.island_shelf(stock, 3), [4002], "货架组 3 是技能书")
	assert_eq(Story.island_shelf(stock, 0), [], "岛上没有道具货架")
	assert_eq(Story.island_shelf({}, 1), [], "还没刷新过时是空货架")


func test_island_rules_are_loaded_from_content() -> void:
	var original: IslandRulesConfig = AssetCatalog.island_rules as IslandRulesConfig
	var rules: IslandRulesConfig = original.duplicate(true) as IslandRulesConfig
	rules.map_first = 200
	rules.map_last = 201
	rules.interior_map_id = 202
	rules.day_shift_seconds = 0
	rules.day_seconds = 10
	rules.stock_size = 1
	rules.item_group_equipment = 8
	rules.item_group_book = 9
	rules.shelf_group_equipment = 6
	rules.shelf_group_books = 7
	rules.shelf_book_grade = 2
	rules.forced_missing_box_ids = [200]
	AssetCatalog.island_rules = rules
	var roll := func(_limit: int) -> int: return 0
	var stock: Dictionary = Story.island_stock([
		{"id": 8001, "type": 8},
		{"id": 8002, "type": 8},
		{"id": 9001, "type": 9, "grade_index": 2},
		{"id": 9002, "type": 9, "grade_index": 1},
	], roll)
	var actual: Array = [
		Story.island_day(10.0),
		Story.is_island_map(200),
		Story.is_island_map(97),
		stock,
		Story.island_shelf(stock, 6),
		Story.island_shelf(stock, 7),
		Story.island_box_bitmap({}),
	]
	var progress := {"warpEnabled": {}}
	Story.apply_island_boxes(progress, 0)
	actual.append(Story.island_box_bitmap(progress))
	Story.enable_island_cluster(progress)
	actual.append(progress.warpEnabled)
	AssetCatalog.island_rules = original
	assert_eq(actual, [
		1, true, false, {"equipment": [8001], "books": [9001]},
		[8001], [9001], 0, 1, {"200": true, "201": true, "202": true},
	], "未知岛范围、日界、货架和宝箱参数均由内容资源驱动")


## 四个页能装资源、能按一帧 paint 摆完（节点路径与 `@onready` 成员一致性）；
## 不用整份 `prime_view`，免得把整个菜单的开窗动画拖进单测。
func test_island_pages_configure_and_present() -> void:
	var catalog: Node = get_node("/root/AssetCatalog")
	var pages: Array = [
		["res://game/prime/pages/island_view/island_view.tscn", 0],
		["res://game/prime/pages/island_target_view/island_target_view.tscn", 1],
		["res://game/prime/pages/island_favorite_view/island_favorite_view.tscn", 2],
		["res://game/prime/pages/island_log_view/island_log_view.tscn", 3],
	]
	var entry := {"id": THEIR_ID, "display_name": "B", "level": 4,
		"experience": [7, 80], "visits": 2, "my_visits": 1, "at": 1700000000}
	for pair: Array in pages:
		var page: Node = load(str(pair[0])).instantiate()
		add_child_autofree(page)
		assert_true(page.configure(catalog), "%s 装得上资源：%s" % [pair[0], page.last_error])
		var paint := {"scene": 15, "window_state": 4, "window_geometry_phase": 4.0,
			"window_transition_alpha": 1.0, "network_island_open": true,
			"network_island_page": int(pair[1]), "network_island_my": entry,
			"network_island_target": entry, "network_island_favorites": [entry],
			"network_island_logs": [entry]}
		page.present(paint)
		assert_true(page.visible, "%s 在自己那一页可见" % pair[0])
		var body_clip: Control = page._body_clip
		var clip: Control = body_clip.get_parent().get_parent()
		var body: Control = body_clip.get_node("Body")
		var original_size := body.size
		for state in [WindowPhase.BAR_FADED, WindowPhase.CLOSING_BODY]:
			paint.window_state = state
			page.present(paint)
			var frame: Control = page.presentation_window()
			frame.advance_transition(0.075)
			assert_almost_eq(frame.phase_fraction(), 0.5, 0.01)
			assert_true(frame.is_ancestor_of(clip))
			assert_true(clip.clip_contents)
			assert_almost_eq(clip.get_global_rect().end.y,
				frame.window_rect().end.y + frame.get_node("Bounds/Body").offset_bottom, 0.01)
			assert_eq(body.size, original_size, "正文尺寸在开合时不应改变")
			frame.advance_transition(1.0)


## 输入时保留列表，数字键盘和确认／清除键位于窗口两侧。
func test_favorite_page_switches_to_the_id_pad() -> void:
	var catalog: Node = get_node("/root/AssetCatalog")
	var page: Node = load("res://game/prime/pages/island_favorite_view/island_favorite_view.tscn").instantiate()
	add_child_autofree(page)
	assert_true(page.configure(catalog), "喜欢页装得上资源")
	var entry := {"id": THEIR_ID, "level": 4, "visits": 2, "my_visits": 1}
	page.present({"scene": 15, "window_state": 4, "window_geometry_phase": 4.0,
		"window_transition_alpha": 1.0, "network_island_open": true,
		"network_island_page": 2, "network_island_favorites": [entry]})
	assert_false(page.id_input.number_pad.visible, "浏览态不显示数字键盘")
	page.present({"scene": 15, "window_state": 4, "window_geometry_phase": 4.0,
		"window_transition_alpha": 1.0, "network_island_open": true,
		"network_island_page": 2, "network_island_favorites": [entry],
		"network_island_input": true, "network_island_editing": true,
		"network_island_input_text": "9999999999"})
	assert_true(page.id_input.number_pad.visible, "输入态显示数字键盘")
	assert_true(page._list_frame.visible, "输入态保留列表")
	assert_eq(page.id_input.row.value_text(), "999-999-9999", "输入中的号码按原版动态分组")
	assert_eq(page.id_input.row.layout_geometry().value, Rect2(51, 176, 131, 10),
		"输入数字与光标处于同一行，右侧留出加号间距")
	assert_eq(page.id_input.row.layout_geometry().plus, Rect2(194, 169, 25, 24),
		"加号按原版右上锚点放入添加行")
	var regions: Array[Dictionary] = page.regions({"window_state": 4,
		"network_island_input": true, "network_island_editing": true})
	assert_eq(regions.size(), 12, "10 个数字键 + OK／CLR")
	assert_eq(Vector2i(regions[0].x, regions[0].y), TouchNumberPad.digit_rects()[0].position,
		"数字键的命中区域与左侧键盘一致")
	var browse: Array[Dictionary] = page.regions({"window_state": 4,
		"network_island_favorites": [entry]})
	assert_eq(Vector2i(browse[0].x, browse[0].y), Vector2i(99, 39), "列表行命中区使用画布坐标")
	assert_eq(Vector2i(browse[1].x, browse[1].y), Vector2i(94, 182), "整条添加行可点击")


func test_page_geometry_matches_the_native_windows() -> void:
	assert_eq(TargetView.geometry().panel, Rect2i(100, 31, 200, 177), "资料页 200×177 居中")
	assert_eq(TargetView.geometry().footers, [Rect2i(104, 193, 42, 12), Rect2i(179, 193, 42, 12),
		Rect2i(254, 193, 42, 12)], "三个页脚 42×12，中键在 48 键槽")
	assert_eq(FavoriteView.geometry().panel, Rect2i(86, 14, 228, 212), "喜欢页 228×212 居中")
	assert_eq(LogView.geometry().panel, Rect2i(86, 14, 228, 212), "记录页 228×212 居中")
	assert_eq(LogView.row_rect(0), Rect2i(13, 25, 189, 26), "记录页首行 189×26 @ (13,25)")
	assert_eq(LogView.row_rect(5), Rect2i(13, 165, 189, 26), "第 6 行步距 28")
	assert_eq(FavoriteView.row_rect(4), Rect2i(13, 137, 189, 26), "喜欢页第 5 行步距 28")


## 页脚按来源出键：资料页只有随机访问来的目标带中键（原生 style 528418 的 0x80000 → 第 8 张
## FAVOURITE 图标＝加喜欢），本人与从喜欢列表进的目标是 style 4130，只有确定／返回；
## 访问记录页原生没有左页脚（style 528386／4098 都不含 0x20），空表时连中键也不画。
func test_island_page_footers_follow_the_native_touch_style() -> void:
	var entry := {"id": THEIR_ID, "level": 4, "visits": 2, "my_visits": 1}
	var target_paint := {"window_state": 4, "network_island_target": entry}
	var ok_back: Array = [TouchCode.Key.OK, TouchCode.Key.BACK]
	assert_eq(_footer_keys(TargetView.regions(target_paint)), ok_back, "本人资料页只有确定／返回")
	target_paint["network_island_target_origin"] = 2
	assert_eq(_footer_keys(TargetView.regions(target_paint)), ok_back, "从喜欢列表进来的资料页也没有中键")
	target_paint["network_island_target_origin"] = 1
	assert_eq(_footer_keys(TargetView.regions(target_paint)),
		[TouchCode.Key.OK, UI_PANEL_KEY, TouchCode.Key.BACK], "随机访问的目标多一个 48 中键")
	var log_regions: Array[Dictionary] = LogView.regions({"window_state": 4, "network_island_logs": []})
	assert_eq(log_regions.size(), 1, "空记录页只剩返回键")
	assert_eq(int(log_regions[0]["key"]), TouchCode.Key.BACK, "空记录页那颗是返回")
	log_regions = LogView.regions({"window_state": 4, "network_island_logs": [entry]})
	assert_eq(log_regions.size(), 5, "有记录时是 1 行 + 滚动箭头 + 中键 + 返回")
	assert_eq(int(log_regions[3]["key"]), UI_PANEL_KEY, "滚动箭头之后是 48 中键（加喜欢）")


func test_log_scrolling_regions_follow_the_visible_rows() -> void:
	var entries: Array = []
	for index in range(LogView.VISIBLE_ROWS + 1):
		entries.append({"id": THEIR_ID})
	var regions := LogView.regions({"window_state": 4, "network_island_logs": entries,
		"network_island_log_selected": LogView.VISIBLE_ROWS})
	assert_eq([regions[0].x, regions[0].y, regions[0].key, regions[0].repeats],
		[99, 39, TouchCode.Pad.UP, 5], "滚动后的首行仍按画布坐标命中，选择回到该条记录")
	assert_eq([regions[6].key, regions[6].x, regions[6].y,
		regions[7].key, regions[7].x, regions[7].y],
		[TouchCode.Pad.UP, 290, 39, TouchCode.Pad.DOWN, 290, 197],
		"上下滚动区与右侧箭头一致")


func _footer_keys(regions: Array[Dictionary]) -> Array:
	var keys: Array = []
	for region: Dictionary in regions:
		keys.append(int(region["key"]))
	return keys
