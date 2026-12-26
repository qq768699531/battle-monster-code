extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const MainScene = preload("res://main.tscn")
const MenuView = preload("res://game/menu/screen/menu_view/menu_view.gd")
const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const BattlePageView = preload("res://game/prime/pages/battle_pages/battle_pages.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const IdInput = preload("res://game/prime/pages/id_input/id_input.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const MapEffectCatalog = preload("res://game/field/map/map_effect_catalog/map_effect_catalog.gd")
const MailView = preload("res://game/prime/pages/mail_view/mail_view.gd")


class FieldSlot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}


class FieldPageEntry extends Entry:
	func _ready() -> void:
		# 只初始化共享页面，不启动预载、网络及用户存档迁移。
		_runtime = PrimeTitleRuntime.new()
		_prime_view.region_pressed.connect(_on_region_pressed)
		_prime_view.region_hovered.connect(_on_region_hovered)
		_prime_view.region_released.connect(_on_region_released)
		_prime_view_configured = _prime_view.configure(AssetCatalog)
		_load_prime_pages()
		set_process(false)
		set_process_input(false)


class MarketPageEntry extends FieldPageEntry:
	func _advance_startup_preload() -> void:
		pass

	func _apply_effects(_effects: Array) -> void:
		pass


class IslandTransitionEntry extends FieldPageEntry:
	var entered := {}

	func _enter_island(request: Dictionary) -> void:
		entered = request


class NetworkRequestEntry extends FieldPageEntry:
	var started: Array[Dictionary] = []

	func _advance_startup_preload() -> void:
		pass

	func _begin_service_action(action: Dictionary) -> void:
		started.append(action)
		services.pending = action
		_on_network_busy_changed(true)


class FieldHost extends Node2D:
	signal shared_page_touch_pressed(key: int)
	signal shared_page_touch_released(key: int)

	var menu_open := true
	var menu_view: Control
	var focused := true

	func set_focused(value: bool) -> void:
		focused = value


class MusicRequests extends Node:
	var requests: Array[int] = []
	var settings_applied: int = 0
	var music_id := -1

	func apply_settings(_owner: Node, _settings: Dictionary) -> bool:
		settings_applied += 1
		return true

	func play_music(_owner: Node, resource_id: int) -> bool:
		requests.append(resource_id)
		music_id = resource_id
		return true


func test_title_capture_belongs_to_scene_transition() -> void:
	var entry: Node2D = _entry()
	entry._field = null
	entry._load_resources()
	entry._runtime.scene = Prime.TITLE
	entry._runtime.menu_open = true
	entry._runtime.title_runtime.skip_menu_entrance()
	entry._runtime.selected = 1
	entry._present_state(entry._runtime._paint(0.0))
	entry._runtime.title_runtime.dispatch(entry._runtime, TouchCode.Key.OK)
	var paint: Dictionary = entry._runtime._paint(0.0)
	entry._render(paint)
	assert_null(entry._title._capture_viewport, "只画设置页不截图")
	entry._apply_effects(entry._runtime.take_pending_effects())
	var capture: SubViewport = entry._title._capture_viewport
	assert_not_null(capture)
	entry._present_state(paint)
	entry._runtime._return_to_title(1)
	entry._render(entry._runtime._paint(0.0))
	assert_eq(entry._title._capture_viewport, capture, "刷新不替换或释放截图")
	entry._apply_effects(entry._runtime.take_pending_effects())
	assert_null(entry._title._capture_viewport)


func test_title_music_follows_transitions_not_rendering() -> void:
	var entry := _entry()
	entry._field = null
	entry._load_resources()
	var audio := MusicRequests.new()
	autofree(audio)
	entry._audio = audio
	entry._runtime.scene = Prime.TITLE
	entry._runtime.menu_open = true
	var paint: Dictionary = entry._runtime._paint(0.0)
	entry._render(paint)
	entry._render(paint)
	assert_eq(audio.requests, [], "渲染不能请求音乐")
	entry._apply_effects([])
	entry._apply_effects([])
	assert_eq(audio.settings_applied, 0, "空帧不重放设置")
	entry._runtime.settings.sound_mode = 1
	entry._apply_effects([{"kind": "setting-changed", "setting_key": "sound_mode", "previous_value": 0}])
	assert_eq(audio.settings_applied, 1, "声音模式由设置事件生效")
	entry._title.title_entrance_finished.connect(entry._play_title_music)
	entry._title._on_animation_finished(&"title")
	entry._title._on_animation_finished(&"title")
	assert_eq(audio.requests, [101], "标题入场结束后请求一次")
	entry._runtime.scene = Prime.SETTINGS
	audio.music_id = -1
	entry._runtime._return_to_title(1)
	entry._apply_effects(entry._runtime.take_pending_effects())
	assert_eq(audio.requests, [101, 101], "页面返回标题时重新请求音乐")
	var field := FieldHost.new()
	autofree(field)
	entry._field = field
	audio.music_id = -1
	entry._runtime._return_to_title(1)
	entry._apply_effects(entry._runtime.take_pending_effects())
	assert_eq(audio.requests, [101, 101], "野外共享页面关闭时不能覆盖地图音乐")


func test_logo_and_volume_use_play_data_in_music_only_mode() -> void:
	var entry := _entry()
	entry._title.logo_sound_requested.connect(entry._on_logo_sound_requested)
	AudioManager.activate(entry)
	var settings := Entry.PrimeSettingsStore.DEFAULTS.duplicate(true)
	settings.sound_mode = AudioManager.SoundMode.MUSIC_ONLY
	settings.volume = 0
	AudioManager.apply_settings(entry, settings)
	entry._title.logo_sound_requested.emit(152)
	assert_false(AudioManager.is_effect_playing(152), "音量为零时 Logo 也静音")

	settings.volume = 1
	entry.apply_setting_change(settings, "volume", 0)
	entry._title.logo_sound_requested.emit(152)
	assert_eq([AudioManager.is_effect_playing(123), AudioManager.is_effect_playing(152)],
		[true, true], "仅背景音乐模式下调音量与 Logo 都走 PlayDATA")

	AudioManager.stop_all(entry, false)
	AudioManager.play_effect(entry, 123)
	AudioManager.play_effect(entry, 152)
	assert_eq([AudioManager.is_effect_playing(123), AudioManager.is_effect_playing(152)],
		[false, false], "相同编号通过 PlayEFFECT 请求仍受声音模式限制")


func test_title_music_obeys_effects_only_on_change_and_return() -> void:
	var entry := _entry()
	entry._field = null
	var context: Prime = entry._runtime
	AudioManager.activate(entry)
	AudioManager.apply_settings(entry, context.settings)
	entry._title.title_entrance_finished.connect(entry._play_title_music)
	entry._title.title_entrance_finished.emit()
	assert_true(AudioManager.is_music_playing(), "全部模式下标题入场播放背景音乐")

	_change_title_sound_mode(entry, TouchCode.Pad.RIGHT)
	AudioManager.play_effect(entry, 124)
	assert_eq([AudioManager.is_music_playing(), AudioManager.is_effect_playing(124)],
		[false, true], "切到音效立即停背景音乐，普通音效仍可播放")

	# 清掉上次请求，确保从设置返回时重新请求标题曲，不能靠同曲去重维持静音。
	AudioManager.stop_music(entry)
	context.window_state = Entry.PrimeLayout.WINDOW_PHASE.CLOSED
	entry._apply_effects(context.tick(0.0).effects)
	var playing_on_return := AudioManager.is_music_playing()
	_change_title_sound_mode(entry, TouchCode.Pad.LEFT)
	assert_eq([playing_on_return, AudioManager.is_music_playing(), AudioManager.music_id],
		[false, true, 101], "音效模式返回主菜单保持静音，切回全部恢复标题曲")


func _change_title_sound_mode(entry: Node2D, key: int) -> void:
	var context: Prime = entry._runtime
	context.scene = Prime.SETTINGS
	context.window_state = Entry.PrimeLayout.WINDOW_PHASE.STABLE
	context.select_setting(Entry.PrimeSettingsStore.DEFAULTS.keys().find("sound_mode"))
	context.key_repeat(key, 1)
	entry._apply_effects(context.tick(0.0).effects)


func test_opening_title_menu_requests_music_once() -> void:
	var context := Prime.new()
	context.scene = Prime.TITLE
	context.title_runtime.dispatch(context, TouchCode.Key.OK)
	assert_eq(context.take_pending_effects(), [{"kind": "title-music"}])
	context.title_runtime.dispatch(context, TouchCode.Key.OK)
	assert_eq(context.take_pending_effects(), [], "重复输入不重新请求音乐")


func _entry() -> Node2D:
	var entry: Node2D = MainScene.instantiate()
	entry.set_script(FieldPageEntry)
	add_child_autofree(entry)
	var field := FieldHost.new()
	autofree(field)
	field.menu_view = MenuView.new()
	autofree(field.menu_view)
	field.menu_view.shared_page_requested.connect(entry._open_field_page)
	field.shared_page_touch_pressed.connect(entry._on_field_page_touch_pressed)
	field.shared_page_touch_released.connect(entry._on_field_page_touch_released)
	field.menu_view.touch_key_pressed.connect(field.shared_page_touch_pressed.emit)
	field.menu_view.touch_key_released.connect(field.shared_page_touch_released.emit)
	entry._field = field
	assert_true(entry._prime_view_configured)
	return entry


func _close_page(entry: Node2D) -> void:
	entry._runtime.key_repeat(TouchCode.Key.BACK, 1)
	for _frame in range(8):
		var tick: Dictionary = entry._runtime.tick(0.05)
		if entry._runtime.scene == Prime.TITLE:
			entry._finish_field_page()
			return
		entry._present_state(tick.paint)
		entry._prime_view.advance_presentations(0.05)
		entry._runtime.apply_presentation(entry._prime_view.presentation_state())
	fail_test("共享页面未在有限帧内关闭")


func _advance_page(entry: Node2D, delta: float) -> void:
	entry._prime_view.advance_presentations(delta)
	entry._runtime.apply_presentation(entry._prime_view.presentation_state())
	entry._present_state(entry._runtime.tick(0.0).paint)


func _open_friendly_page(entry: Node2D, zone: RefCounted) -> void:
	entry._present_state(entry._runtime._paint(0.0))
	_advance_page(entry, 1.0)
	assert_true(zone.complete(entry._runtime, "battle-friendly", {"entries": []}))
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	_advance_page(entry, 1.0)


func _click_selected_market_row(entry: Node2D) -> void:
	for button: Button in entry._prime_view._region_buttons.get_children():
		if button.get_rect().has_point(Vector2(193, 73)):
			assert_eq(int(button.get_meta("key")), TouchCode.Key.OK)
			button.button_down.emit()
			button.button_up.emit()
			return
	fail_test("购买行缺少触控命中区")


func _settle_busy(entry: Node2D) -> void:
	for index in range(5):
		entry._busy_overlay._box.window.advance_transition(1.0)
		await get_tree().process_frame


func test_network_requests_wait_for_the_current_page_window() -> void:
	for operation in ["battle-log", "market-mine", "island-logs", "mail-list"]:
		var entry: Node2D = MainScene.instantiate()
		entry.set_script(NetworkRequestEntry)
		add_child_autofree(entry)
		var context: Object = entry._runtime
		context.scene = Prime.NETWORK
		context.network_runtime.network_menu_open = true
		context.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
		match operation:
			"battle-log":
				context.battle_zone_runtime.open(context, {})
				context.battle_zone_runtime.network_battle_selected = 5
			"market-mine":
				context.market_runtime.open = true
				context.market_runtime.selected = 2
			"island-logs":
				context.island_runtime.open = true
				context.island_runtime.selected = 3
			"mail-list":
				context.network_runtime.network_mail_open = true
				context.network_runtime.mail_runtime.open()
				context.network_runtime.mail_runtime.selected = 3
		context.window_state = 4
		entry._present_state(context._paint(0.0))
		var window: Control = entry._prime_view._presented_window()
		assert_not_null(window, "%s 页面有通用窗口" % operation)
		context.key_repeat(TouchCode.Key.OK, 1)
		entry._process(0.0)
		entry._process(0.0)
		assert_eq(context.window_state, -1, "%s 开始收窗" % operation)
		assert_true(window.window_open(), "%s 收窗时仍显示窗口" % operation)
		assert_true(entry.started.is_empty(), "%s 收窗前不启动请求" % operation)
		assert_false(entry._busy_overlay.is_busy(), "%s 收窗前不显示等待提示" % operation)
		entry._prime_view.advance_presentations(1.0)
		entry._process(0.0)
		assert_false(window.window_open(), "%s 收窗完成" % operation)
		assert_eq(entry.started.size(), 1)
		assert_eq(entry.started[0].action, operation)
		assert_true(entry._busy_overlay.is_busy(), "%s 收窗后显示等待提示" % operation)
		var payload: Dictionary
		match operation:
			"battle-log":
				payload = {"log": []}
			"market-mine":
				payload = {"total": 0, "page": 1, "limit": 6, "listings": []}
			"island-logs":
				payload = {"logs": []}
			"mail-list":
				payload = {"messages": []}
		entry.services.receive(operation, 200, payload)
		assert_false(context.network_runtime.transition_pending(), "%s 回包不再重复收旧窗" % operation)
		assert_eq(context.window_state, 1, "%s 回包直接展开目标页面" % operation)
		match operation:
			"battle-log": assert_eq(context.battle_zone_runtime.page, context.battle_zone_runtime.Page.LOG)
			"market-mine": assert_eq(context.market_runtime.page, context.market_runtime.Page.SELL_LIST)
			"island-logs": assert_eq(context.island_runtime.page, context.island_runtime.Page.LOG)
			"mail-list": assert_eq(context.network_runtime.mail_runtime.page,
				context.network_runtime.mail_runtime.Page.INBOX)
		entry._on_network_busy_changed(false)
		entry.queue_free()


func test_market_list_sort_keeps_the_current_window() -> void:
	var entry: Node2D = MainScene.instantiate()
	entry.set_script(NetworkRequestEntry)
	add_child_autofree(entry)
	var context: Object = entry._runtime
	context.scene = Prime.NETWORK
	context.network_runtime.network_menu_open = true
	context.market_runtime.open = true
	context.market_runtime.page = context.market_runtime.Page.BUY_LIST
	context.window_state = 4
	context.market_runtime.dispatch(context, context.market_runtime.KEY_SORT_PRICE)
	entry._apply_effects(context.take_pending_effects())
	assert_eq(context.window_state, 4, "当前列表排序不关闭窗口")
	assert_eq(entry.started[0].action, "market-list")
	entry._on_network_busy_changed(false)


func test_selecting_network_list_entry_closes_before_request() -> void:
	for operation in ["battle-target", "market-list", "detail-action"]:
		var entry: Node2D = MainScene.instantiate()
		entry.set_script(NetworkRequestEntry)
		add_child_autofree(entry)
		var context: Object = entry._runtime
		context.scene = Prime.NETWORK
		context.network_runtime.network_menu_open = true
		context.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
		match operation:
			"battle-target":
				context.battle_zone_runtime.open(context, {})
				context.battle_zone_runtime.page = context.battle_zone_runtime.Page.RANKED
				context.battle_zone_runtime.entries = [{"username": "rival"}]
			"market-list":
				context.market_runtime.open = true
				context.market_runtime.page = context.market_runtime.Page.BUY_KIND
			"detail-action":
				context.island_runtime.open = true
				context.island_runtime.page = context.island_runtime.Page.FAVORITE
				context.island_runtime.favorites = [{"id": "01112345678"}]
		context.window_state = 4
		entry._present_state(context._paint(0.0))
		context.key_repeat(TouchCode.Key.OK, 1)
		entry._process(0.0)
		assert_eq(context.window_state, -1, "%s 选择后先收窗" % operation)
		assert_true(entry.started.is_empty())
		entry._prime_view.advance_presentations(1.0)
		entry._process(0.0)
		assert_eq(entry.started[0].action, operation)
		entry._on_network_busy_changed(false)
		entry.queue_free()


## 服务端定义的对战业务拒绝（好友已在列表）仍进通用结果窗，并结束待发请求。
func test_battle_business_rejection_still_opens_result_window() -> void:
	var entry: Node2D = _failed_navigation_entry("battle-friend-add", 409,
		{"error": "friend_exists", "message": "This account is already on the list."})
	var context: Object = entry._runtime
	assert_eq([context.network_detail, context.network_request_pending,
		context.network_result.get("status")], [true, false, 409])
	entry._on_network_busy_changed(false)
	await _settle_busy(entry)
	entry.queue_free()


## 市场／未知岛／邮箱／对战的 HTTP 500 与对战成功码下的坏形状都是技术错误：只原生报错并停在原状态，
## 不开错误窗、不写画面文字、不改页面状态，也不把待发请求当作已完成。
## 通用结果窗只保留服务端定义的业务拒绝：领取已不存在的邮件（404 mail_missing）仍开结果窗。
func test_claim_mail_missing_still_opens_result_window() -> void:
	var entry: Node2D = _failed_navigation_entry("claim-mail", 404,
		{"error": "mail_missing", "message": "Message not found."})
	var context: Object = entry._runtime
	assert_eq([context.network_detail, context.network_request_pending,
		context.network_result.get("status")], [true, false, 404])
	entry._on_network_busy_changed(false)
	await _settle_busy(entry)
	entry.queue_free()


func test_failed_page_request_reports_natively_without_scene_error() -> void:
	var cases: Dictionary[String, String] = {
		"market-mine": "市场请求失败：market-mine HTTP 500",
		"island-logs": "未知岛请求失败：island-logs HTTP 500",
		"mail-list": "邮箱请求失败：mail-list HTTP 500",
		"battle-log": "对战请求失败：battle-log HTTP 500",
		"battle-ranking": "对战响应无效：battle-ranking HTTP 200",
		"network-time": "网络请求失败：network-time HTTP 500",
		"island-entry": "服务器未知岛进度无效",
	}
	for operation: String in cases:
		var status: int = 500
		if operation in ["battle-ranking", "island-entry"]:
			status = 200
		var entry: Node2D = _failed_navigation_entry(operation, status)
		var context: Object = entry._runtime
		assert_push_error(cases[operation])
		assert_eq([context.window_state, context.warning_kind, context.network_detail,
			context.network_result.is_empty(), context.network_runtime.transition_pending()],
			[-4, 0, false, true, false], "%s 不开错误窗也不写画面提示" % operation)
		assert_true(context.network_request_pending, "%s 失败不当作请求已完成" % operation)
		entry._on_network_busy_changed(false)
		await _settle_busy(entry)
		entry.queue_free()


func _failed_navigation_entry(operation: String, status: int = 500,
		payload: Dictionary = {"message": "连接失败"}) -> Node2D:
	var entry: Node2D = MainScene.instantiate()
	entry.set_script(NetworkRequestEntry)
	add_child_autofree(entry)
	var context: Object = entry._runtime
	context.scene = Prime.NETWORK
	context.network_runtime.network_menu_open = true
	context.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	context.battle_zone_runtime.network_battle_zone = operation.begins_with("battle-")
	context.market_runtime.open = operation == "market-mine"
	context.island_runtime.open = operation == "island-logs"
	context.network_runtime.network_mail_open = operation == "mail-list"
	context.window_state = -4
	context.network_request_pending = true
	entry.services.pending = {"action": operation, "slot": 0}
	entry._on_network_busy_changed(true)
	if operation == "island-entry" and status == 200:
		# 让回执先通过身份校验，才能测到缺少积分时页面是否误弹结果窗。
		entry.services.account_id = "01123456789"
		payload = {"id": entry.services.account_id}
	entry.services.receive(operation, status, payload)
	return entry


func test_market_buy_selection_shows_dialog_without_leaving_list() -> void:
	var entry: Node2D = MainScene.instantiate()
	entry.set_script(MarketPageEntry)
	add_child_autofree(entry)
	var progress := {"parameter": {"moneyBalance": 100}}
	entry._runtime.market_read_progress = func() -> Dictionary: return progress
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.network_runtime.network_menu_open = true
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	var market: Object = entry._runtime.market_runtime
	market.open_market(entry._runtime)
	market.page = market.Page.BUY_LIST
	market.listing_rows = [{"id": "aaaaaaaaaaaaaaaa", "seller": "01123456789", "seller_id": "01123456789", "price": 300,
		"level": 5, "brain_current": 10, "brain_limit": 99}]
	entry._runtime.window_state = 4
	entry._present_state(entry._runtime._paint(0.0))

	_click_selected_market_row(entry)
	entry._process(0.016)
	assert_eq(entry._runtime.warning_text, AssetCatalog.text_message(Msg.SOURCE, Msg.Id.SHOP_NOT_ENOUGH_MONEY))
	assert_true(entry._prime_view._dialogs.warning.is_visible_in_tree(), "金币不足应立即显示在购买列表上")
	assert_eq(int(market.page), market.Page.BUY_LIST)

	entry._prime_view.advance_presentations(0.2)
	entry._process(0.016)
	entry._on_region_pressed(TouchCode.Key.BACK, 1)
	entry._process(0.016)
	entry._prime_view.advance_presentations(0.2)
	entry._process(0.016)
	entry._process(0.016)
	assert_eq(int(entry._runtime.warning_kind), 0)
	assert_eq(int(market.page), market.Page.BUY_LIST, "关闭提示不能退出列表")
	progress.parameter.moneyBalance = 500
	_click_selected_market_row(entry)
	entry._process(0.016)
	entry._prime_view.advance_presentations(0.2)
	entry._process(0.016)
	assert_true(entry._prime_view._dialogs.modal.is_visible_in_tree(), "购买确认应显示在购买列表上")
	assert_true(entry._prime_view._dialogs.z_index > 1, "确认框应绘制在列表上方")
	assert_eq(int(market.modal_id), Msg.Id.MARKET_BUY_CONFIRM)
	assert_eq(int(entry._runtime.modal_state), 4, "确认框应完成展开")
	assert_eq(int(market.page), market.Page.BUY_LIST)
	entry._on_region_pressed(TouchCode.Key.BACK, 1)
	entry._process(0.016)
	entry._prime_view.advance_presentations(0.2)
	entry._process(0.016)
	assert_eq(int(market.page), market.Page.BUY_LIST, "取消购买不能退出列表")
	await get_tree().process_frame


func test_field_option_settings_remains_visible_and_returns_to_menu() -> void:
	var entry := _entry()
	entry._field.menu_view._activate_option(1)
	assert_true(entry._prime_view.is_visible_in_tree(), "野外存在时仍应显示主动打开的设置")
	entry._runtime.window_state = 4
	entry._present_state(entry._runtime._paint(0.0))
	_advance_page(entry, 0.15)
	assert_true(entry._prime_view.regions.is_empty(), "设置页不复制触控面板命中区")
	entry._field.menu_view.touch_key_pressed.emit(TouchCode.Pad.DOWN)
	entry._runtime.tick(0.0)
	assert_eq(entry._runtime.settings_selected, 1, "设置页可移动选中行")
	_close_page(entry)
	assert_eq([entry._prime_view.visible, entry._field.focused,
		entry._field.menu_view.settings_open], [false, true, false])


func test_field_option_help_remains_visible_and_returns_to_menu() -> void:
	var entry := _entry()
	var lines: Array = []
	lines.resize(20)
	lines.fill("text")
	entry._runtime.set_pages(Prime.METHOD, [
		{"title": "First", "lines": lines},
		{"title": "Second", "lines": ["text"]},
	])
	entry._field.menu_view._activate_option(2)
	assert_true(entry._prime_view.is_visible_in_tree(), "野外存在时仍应显示主动打开的帮助")
	entry._runtime.window_state = 4
	entry._present_state(entry._runtime._paint(0.0))
	_advance_page(entry, 0.15)
	_click(Vector2(290, 197))
	entry._runtime.tick(0.0)
	assert_eq(entry._runtime.page_scroll, 1, "点击下箭头滚动一行")
	entry._present_state(entry._runtime._paint(0.0))
	_click(Vector2(290, 65))
	entry._runtime.tick(0.0)
	assert_eq(entry._runtime.page_scroll, 0, "点击上箭头滚回一行")
	_click(Vector2(305, 120))
	entry._runtime.tick(0.0)
	assert_eq(entry._runtime.page_index, 1, "点击角标可翻页一次")
	entry._present_state(entry._runtime._paint(0.0))
	_click(Vector2(289, 215))
	entry._runtime.tick(0.0)
	assert_lt(entry._runtime.window_state, 0, "点击 BACK 开始关窗")
	_close_page(entry)
	assert_eq([entry._prime_view.visible, entry._field.focused,
		entry._field.menu_view.help_open], [false, true, false])


func test_save_and_help_windows_share_continuous_frame_motion() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.set_pages(Prime.METHOD, [{"title": "Help", "lines": ["text"]}])
	entry._runtime.set_pages(Prime.INFO, [{"title": "Info", "lines": ["text"]}])
	for page in [
		{"scene": Prime.SAVE_SELECT, "path": "Slots/Window", "body": "Slots/Window/Bounds/Content"},
		{"scene": Prime.METHOD, "path": "TextPage/Frame", "body": "TextPage/Frame/Bounds/Content/Layout/Body"},
		{"scene": Prime.INFO, "path": "Info/Frame", "body": "Info/Frame/Bounds/Content/Layout/Body"},
	]:
		entry._runtime.scene = page.scene
		entry._runtime.window_state = 1
		entry._present_state(entry._runtime.tick(0.0).paint)
		var window: Control = entry._prime_view.get_node(page.path)
		_advance_page(entry, 0.05)
		var start: float = window.window_rect().size.y
		_advance_page(entry, 0.025)
		var middle: float = window.window_rect().size.y
		_advance_page(entry, 0.025)
		var finish: float = window.window_rect().size.y
		assert_gt(finish, start, page.path)
		assert_almost_eq(middle, (start + finish) / 2.0, 0.01, page.path)
		assert_eq(entry._runtime.window_state, 3, "插值不改变页面相位推进")
		assert_true((entry._prime_view.get_node(page.body) as CanvasItem).visible,
			"正文在展开过程中随窗裁切")
		_advance_page(entry, 0.05)
		assert_true((entry._prime_view.get_node(page.body) as CanvasItem).visible,
			"开窗完成后显示正文")
		entry._runtime.window_state = -1
		entry._present_state(entry._runtime.tick(0.0).paint)
		assert_true((entry._prime_view.get_node(page.body) as CanvasItem).visible,
			"关窗期间正文随窗裁切")


func test_friend_id_accepts_keyboard_input() -> void:
	var entry := _entry()
	entry._field = null
	entry.set_process_input(true)
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	var zone: RefCounted = entry._runtime.battle_zone_runtime
	zone.open(entry._runtime, {"username": "self"})
	_open_friendly_page(entry, zone)
	await get_tree().process_frame
	_click(Vector2(160, 194))
	entry._present_state(entry._runtime.tick(0.0).paint)
	await get_tree().process_frame
	assert_true(zone.friend_input)
	assert_false(entry._busy_overlay.is_active())
	zone.dispatch(entry._runtime, TouchCode.Key.OK)
	entry._present_state(entry._runtime.tick(0.0).paint)
	var event := InputEventKey.new()
	event.keycode = KEY_1
	event.physical_keycode = KEY_1
	event.pressed = true
	assert_true(entry._handle_prime_key_event(event))
	entry._runtime._dispatch_key(entry._runtime._keys.pop_front())
	assert_eq(zone.friend_name, "1", "键盘数字经过共享编号输入")
	assert_true(zone.friend_input)


func test_battle_zone_content_follows_notice_window_and_hides_on_return() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	var zone: RefCounted = entry._runtime.battle_zone_runtime
	zone.open(entry._runtime, {"username": "self"})
	entry._present_state(entry._runtime._paint(0.0))
	var notice: Node = entry._prime_view._notice
	var frame: Control = notice.presentation_window()
	var view: Control = notice._battle_zone
	frame.advance_transition(0.06)
	assert_eq(view.statistics_panel.global_position, frame.window_rect().position + Vector2(10, 30))
	zone.dispatch(entry._runtime, TouchCode.Key.BACK)
	entry._present_state(entry._runtime._paint(0.0))
	assert_true(view.statistics_panel.is_visible_in_tree(), "收窗期间保留战绩正文")
	_advance_page(entry, 1.0)
	assert_false(view.statistics_panel.is_visible_in_tree(), "返回网络页时不残留战绩正文")
	zone.open(entry._runtime, {"username": "self"})
	entry._present_state(entry._runtime._paint(0.0))
	assert_true(view.statistics_panel.is_visible_in_tree(), "再次打开战斗区域时正文重新显示")


func test_network_menu_closes_before_opening_each_child() -> void:
	for selection in range(4):
		var entry := _entry()
		entry._field = null
		entry._runtime.scene = Prime.NETWORK
		entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
		entry._runtime.network_menu_open = true
		entry._runtime.network_selected = selection
		entry._runtime.window_state = 1
		entry._present_state(entry._runtime.tick(0.0).paint)
		_advance_page(entry, 1.0)
		var parent: Control = entry._prime_view._notice.presentation_window()
		entry._runtime.key_repeat(TouchCode.Key.OK, 1)
		entry._present_state(entry._runtime.tick(0.0).paint)
		assert_true(parent.is_transitioning(), "入口 %d 应先关闭网络菜单" % selection)
		_advance_page(entry, 0.05)
		assert_true(parent.is_visible_in_tree(), "收框期间保留父窗口")
		assert_eq(entry._prime_view._presented_window(), parent, "收框期间不显示子窗口")
		assert_false(entry._runtime.network_request_pending, "收框期间不发起子页请求")
		assert_false(entry._runtime.network_battle_zone)
		assert_false(entry._runtime.market_runtime.is_open())
		assert_false(entry._runtime.island_runtime.is_open())
		assert_false(entry._runtime.network_runtime.network_mail_open)
		entry._runtime.key_repeat(TouchCode.Key.OK, 1)
		_advance_page(entry, 1.0)
		assert_eq(entry._runtime.scene, Prime.NETWORK, "收框不能退出联网")
		if selection in [0, 2]:
			assert_true(entry._runtime.network_request_pending)
			var operation := "island-entry"
			if selection == 0:
				operation = "battle-records"
			var payload: Dictionary = {}
			if selection == 2:
				payload = {"id": "01123456789"}
			entry._runtime.complete_network_request(operation, 200, payload)
			entry._present_state(entry._runtime.tick(0.0).paint)
		if selection == 0:
			assert_true(entry._runtime.network_battle_zone, "战斗区域复用父页面的窗口")
			assert_true(parent.is_transitioning(), "同一窗口重新播放开窗动画")
		else:
			assert_ne(entry._prime_view._presented_window(), parent, "收框结束后才打开子窗口")
		entry.queue_free()
		await get_tree().process_frame


func test_mail_request_keeps_prompt_until_page_transition_finishes() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.network_menu_open = true
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_runtime.network_mail_open = true
	var mail: RefCounted = entry._runtime.network_runtime.mail_runtime
	mail.open()
	entry._runtime.window_state = 1
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	entry._runtime.network_request_pending = true
	entry.services.pending = {"action": "mail-list", "slot": 0}
	entry._on_network_busy_changed(true)
	entry.services.receive("mail-list", 200, {"messages": []})
	entry._on_network_busy_changed(false)
	assert_true(entry._busy_overlay.is_busy(), "邮箱旧窗关闭期间保留联网提示")
	_advance_page(entry, 1.0)
	assert_eq(mail.page, mail.Page.INBOX)
	entry._finish_network_transition()
	assert_false(entry._busy_overlay.is_busy())


func test_mail_number_input_touch_keys_use_region_buttons() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.network_menu_open = true
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_runtime.network_mail_open = true
	var mail: RefCounted = entry._runtime.network_runtime.mail_runtime
	mail.open()
	mail.page = mail.Page.FORM
	mail.number_input.focus(true)
	mail.number_input.handle(TouchCode.Key.OK, "", 11)
	entry._runtime.window_state = 4
	var backdrop := ColorRect.new()
	backdrop.size = Vector2(400, 240)
	backdrop.color = Color(0.1, 0.3, 0.5)
	backdrop.z_index = 899
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	entry._dynamic_content.add_child(backdrop)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var base := get_viewport().get_texture().get_image()
	var pressed: Array[int] = []
	var released: Array[bool] = []
	entry._prime_view.region_pressed.connect(func(key: int, _repeats: int) -> void:
		pressed.append(key))
	entry._prime_view.region_released.connect(func() -> void: released.append(true))
	entry._present_state(entry._runtime._paint(0.0))
	await wait_process_frames(2)
	await RenderingServer.frame_post_draw
	var overlay := get_viewport().get_texture().get_image()
	var frozen: Image = UiWindows.background()
	var area := Rect2i(0, 60, 100, 150)
	assert_gt(_image_difference(base, overlay, area), 20, "邮箱数字面板必须实际绘制")
	assert_not_null(frozen)
	assert_eq(_image_difference(base, frozen, area), 0, "邮箱数字面板不能进入窗口定格帧")
	var geometry: Dictionary = MailView.geometry()
	for key: int in [TouchCode.Key.OK, TouchCode.Key.BACK]:
		var point := Vector2((geometry.touch_keys[key] as Rect2i).get_center())
		for down: bool in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = down
			event.position = point
			event.global_position = point
			get_tree().root.push_input(event, true)
			await get_tree().process_frame
		assert_eq(pressed.pop_back(), key, "邮箱触控键应由 RegionButtons 命中")
		assert_eq(released.size(), 1, "邮箱触控键松开应只派发一次")
		released.clear()


func test_network_notice_closes_before_slot_page() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.window_state = 1
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	var parent: Control = entry._prime_view._notice.presentation_window()
	entry._runtime.key_repeat(TouchCode.Key.OK, 1)
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_true(parent.is_transitioning())
	assert_false(entry._runtime.network_slot_page)
	_advance_page(entry, 1.0)
	assert_true(entry._runtime.network_slot_page)
	assert_ne(entry._prime_view._presented_window(), parent)
	_advance_page(entry, 1.0)
	var slots: Control = entry._prime_view._slots.presentation_window()
	entry._runtime.key_repeat(TouchCode.Key.BACK, 1)
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_true(slots.is_transitioning())
	assert_true(entry._runtime.network_slot_page, "存档槽关窗期间保留旧页面")
	_advance_page(entry, 1.0)
	assert_false(entry._runtime.network_slot_page)
	assert_eq(entry._prime_view._presented_window(), parent)


## 战绩入口 HTTP 500 是技术错误：原生报错，不在网络菜单收框后补开错误详情。
func test_network_request_error_reports_natively_after_menu_closes() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	entry._runtime.window_state = 1
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	entry._runtime.key_repeat(TouchCode.Key.OK, 1)
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	assert_eq(entry._runtime.complete_network_request("battle-records", 500,
		{"message": "连接失败"}), ERR_CANT_CONNECT)
	assert_push_error("对战请求失败：battle-records HTTP 500")
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_eq([entry._runtime.network_detail, entry._runtime.network_result.is_empty(),
		entry._runtime.network_request_pending, entry._runtime.network_battle_zone],
		[false, true, true, false], "不开错误详情、不进战斗区、不当作请求完成")


func test_battle_subpage_closes_before_returning_home() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	var zone: RefCounted = entry._runtime.battle_zone_runtime
	zone.open(entry._runtime, {"username": "self"})
	_open_friendly_page(entry, zone)
	var frame: Control = entry._prime_view._presented_window()
	var page: Node = frame.get_parent()
	var initial_height: float = frame.window_rect().size.y
	zone.dispatch(entry._runtime, TouchCode.Key.BACK)
	entry._present_state(entry._runtime._paint(0.0))
	assert_true(frame.is_transitioning())
	frame.advance_transition(0.075)
	assert_eq(zone.page, zone.Page.FRIENDLY, "收窗完成前保留友谊战界面")
	assert_lt(frame.window_rect().size.y, initial_height)
	assert_eq(page._body_clip.global_position, frame.window_rect().position,
		"正文随通用窗框实时移动")
	entry._runtime.apply_presentation(entry._prime_view.presentation_state())
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_eq(zone.page, zone.Page.FRIENDLY)
	frame.advance_transition(0.1)
	entry._runtime.apply_presentation(entry._prime_view.presentation_state())
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_eq(zone.page, zone.Page.HOME)
	assert_eq(entry._runtime.window_state, 1)
	assert_ne(entry._prime_view._presented_window(), frame, "收窗结束后切回战斗区域窗口")
	await get_tree().process_frame


func test_battle_challenge_closes_home_before_opening() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	var zone: RefCounted = entry._runtime.battle_zone_runtime
	zone.open(entry._runtime, {"username": "self"})
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	zone.network_battle_selected = 3
	entry._runtime.key_repeat(TouchCode.Key.OK, 1)
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_eq(zone.page, zone.Page.HOME)
	assert_true(entry._prime_view._presented_window().is_transitioning())
	entry._runtime.key_repeat(TouchCode.Key.BACK, 1)
	_advance_page(entry, 1.0)
	assert_eq(zone.page, zone.Page.CHALLENGE)
	assert_true(entry._runtime.network_battle_zone)


func test_market_attribute_window_closes_before_network_prompt() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	var market: Object = entry._runtime.market_runtime
	market.open_market(entry._runtime)
	market.page = market.Page.BUY_ATTR
	entry._runtime.window_state = 1
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	var attribute_window: Control = entry._prime_view._presented_window()
	entry._runtime.key_repeat(TouchCode.Key.OK, 1)
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_true(attribute_window.is_transitioning())
	assert_false(entry._runtime.network_request_pending, "属性窗未收完不能发出请求")
	_advance_page(entry, 1.0)
	assert_true(entry._runtime.network_request_pending)
	assert_false(attribute_window.is_visible_in_tree(), "联网提示前属性窗已关闭")
	entry._on_network_busy_changed(true)
	_advance_page(entry, 1.0)
	assert_eq(entry._runtime.scene, Prime.NETWORK, "等待回包不能退出网络页面")
	assert_false(attribute_window.is_visible_in_tree())
	entry._runtime.complete_network_request("market-prices", 200, {"prices": []})
	entry._present_state(entry._runtime.tick(0.0).paint)
	entry._on_network_busy_changed(false)
	assert_eq(market.page, market.Page.BUY_KIND)
	assert_false(attribute_window.is_visible_in_tree(), "联网提示结束后不能重显属性窗")


## market-prices HTTP 500 是技术错误：原生报错并停止，不开错误详情、不重显属性窗、不切页。
func test_market_attribute_request_failure_reports_natively_without_reopening_attribute() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	var market: Object = entry._runtime.market_runtime
	market.open_market(entry._runtime)
	market.page = market.Page.BUY_ATTR
	entry._runtime.window_state = 1
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	var attribute_window: Control = entry._prime_view._presented_window()
	entry._runtime.key_repeat(TouchCode.Key.OK, 1)
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	assert_eq(entry._runtime.complete_network_request("market-prices", 500, {"message": "连接失败"}),
		ERR_CANT_CONNECT)
	assert_push_error("市场请求失败：market-prices HTTP 500")
	entry._apply_market_results()
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	assert_eq([entry._runtime.network_detail, entry._runtime.warning_kind, market.pending_error,
		market.page, entry._runtime.network_request_pending],
		[false, 0, {}, market.Page.BUY_ATTR, true], "不开错误窗、不切页、请求不当作完成")
	assert_false(attribute_window.is_visible_in_tree(), "技术失败不重显属性窗")


func test_market_error_detail_closes_each_window_before_switching() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	var market: Object = entry._runtime.market_runtime
	market.open_market(entry._runtime)
	entry._runtime.window_state = 1
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	var old_window: Control = entry._prime_view._presented_window()
	market.pending_error = {"message": "连接失败"}
	entry._apply_market_results()
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_false(entry._runtime.network_detail)
	assert_eq(entry._prime_view._presented_window(), old_window)
	_advance_page(entry, 1.0)
	assert_true(entry._runtime.network_detail)
	_advance_page(entry, 1.0)
	entry._runtime.key_repeat(TouchCode.Key.BACK, 1)
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_true(entry._runtime.network_detail)
	_advance_page(entry, 1.0)
	assert_false(entry._runtime.network_detail)


func test_island_visit_waits_for_target_window_to_close() -> void:
	var entry: Node2D = MainScene.instantiate()
	entry.set_script(IslandTransitionEntry)
	add_child_autofree(entry)
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	var island: Object = entry._runtime.island_runtime
	island.open = true
	island.page = island.Page.TARGET
	entry._runtime.window_state = 1
	entry._present_state(entry._runtime.tick(0.0).paint)
	_advance_page(entry, 1.0)
	island.enter_request = {"island_id": "01987654321"}
	entry._apply_island_results()
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_true(entry.entered.is_empty())
	assert_eq(island.page, island.Page.TARGET)
	_advance_page(entry, 1.0)
	assert_eq(entry.entered.island_id, "01987654321")
	assert_eq(island.page, island.Page.LIST)


func test_favorite_full_id_ok_reaches_entry_request_and_updates_list() -> void:
	var entry: Node2D = MainScene.instantiate()
	entry.set_script(NetworkRequestEntry)
	add_child_autofree(entry)
	var context: RefCounted = entry._runtime
	context.scene = Prime.NETWORK
	context.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	context.network_menu_open = true
	var island: Object = context.island_runtime
	island.open = true
	island.page = island.Page.FAVORITE
	island.my = {"id": "01123456789"}
	context.window_state = 1
	entry._present_state(context._paint(0.0))
	_advance_page(entry, 1.0)
	island.dispatch(context, island.KEY_ADD)
	var accept := InputEventKey.new()
	accept.physical_keycode = KEY_ENTER
	accept.pressed = true
	assert_true(entry._handle_prime_key_event(accept))
	entry._process(0.0)
	for digit in "01987654321":
		var event := InputEventKey.new()
		event.physical_keycode = KEY_0 + int(digit)
		event.pressed = true
		entry._handle_prime_key_event(event)
		entry._process(0.0)
	assert_eq(island.input_text, "01987654321")
	entry._handle_prime_key_event(accept.duplicate())
	entry._process(0.0)
	assert_true(island.input_submit_selected, "完成编辑后先移到提交按钮")
	entry._handle_prime_key_event(accept.duplicate())
	entry._process(0.0)
	assert_eq(entry.started, [{"action": "detail-action", "slot": 0,
		"detail": {"kind": "island-favorite-add", "id": "01987654321"}}],
		"满 11 位后的 OK 必须到达入口请求")
	entry.services.receive("island-favorite-add", 201,
		{"favorites": [{"id": "01987654321", "level": 3, "visits": 0, "my_visits": 0}]})
	assert_eq([island.input_open, island.favorites.size(), context.warning_kind], [false, 1, 1],
		"添加成功后结束输入、刷新列表并显示确认提示")
	entry._on_network_busy_changed(false)


func test_favorite_full_id_ok_displays_local_rejection_without_request() -> void:
	for scenario in [
		{"id": "00000000000", "message": Msg.Id.ISLAND_INPUT_INVALID},
		{"id": "01123456789", "message": Msg.Id.ISLAND_FAVORITE_SELF},
	]:
		var entry: Node2D = MainScene.instantiate()
		entry.set_script(NetworkRequestEntry)
		add_child_autofree(entry)
		var context: RefCounted = entry._runtime
		context.scene = Prime.NETWORK
		context.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
		context.network_menu_open = true
		var island: Object = context.island_runtime
		island.open = true
		island.page = island.Page.FAVORITE
		island.my = {"id": "01123456789"}
		island.input_editor.focus(true)
		island.input_editor.handle(TouchCode.Key.OK, island.input_text, 11)
		island.input_text = scenario.id
		context.window_state = 1
		entry._present_state(context._paint(0.0))
		_advance_page(entry, 1.0)
		var event := InputEventKey.new()
		event.physical_keycode = KEY_ENTER
		event.pressed = true
		entry._handle_prime_key_event(event)
		entry._process(0.0)
		assert_true(island.input_submit_selected, "完成编辑后先移到提交按钮")
		entry._handle_prime_key_event(event.duplicate())
		entry._process(0.0)
		assert_eq([entry.started.size(), context.warning_kind], [0, 1])
		assert_eq(context.warning_text, AssetCatalog.text_message(Msg.SOURCE, scenario.message),
			"本地拒绝也必须在确认当帧显示原因")
		assert_true(island.take_notices().is_empty(), "确认结果只能消费一次")


func test_friend_number_pad_touch_input() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.network_menu_open = true
	var zone: RefCounted = entry._runtime.battle_zone_runtime
	zone.open(entry._runtime, {"username": "self"})
	_open_friendly_page(entry, zone)
	await get_tree().process_frame
	_click(Vector2(160, 194))
	entry._present_state(entry._runtime.tick(0.0).paint)
	await get_tree().process_frame
	assert_true(zone.friend_input)
	zone.dispatch(entry._runtime, TouchCode.Key.OK)
	entry._present_state(entry._runtime.tick(0.0).paint)
	await get_tree().process_frame
	var digit: Rect2i = TouchNumberPad.digit_rects()[0]
	var hover := InputEventMouseMotion.new()
	hover.position = Vector2(TouchNumberPad.digit_rects()[1].get_center())
	hover.global_position = hover.position
	get_tree().root.push_input(hover, true)
	await get_tree().process_frame
	assert_eq(zone.friend_input_cursor, 1, "鼠标悬停只移动数字光标")
	assert_eq(zone.friend_name, "", "悬停不输入数字")
	_click(Vector2(digit.get_center()))
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_eq(zone.friend_name, "1")
	assert_eq(zone.friend_input_cursor, 0, "点击数字同步选中光标")
	var keys: Dictionary = BattlePageView.geometry().touch_keys
	_click(Vector2((keys[TouchCode.Key.BACK] as Rect2i).get_center()))
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_eq(zone.friend_name, "", "触控 CLR 取消输入并返回选中态")
	assert_false(zone.friend_editing)
	zone.dispatch(entry._runtime, TouchCode.Key.OK)
	entry._present_state(entry._runtime.tick(0.0).paint)
	await get_tree().process_frame
	for number: int in [0, 1, 9, 8, 7, 6, 5, 4, 3, 2, 1]:
		var index := 9
		if number > 0:
			index = number - 1
		var rect: Rect2i = TouchNumberPad.digit_rects()[index]
		_click(Vector2(rect.get_center()))
		entry._present_state(entry._runtime.tick(0.0).paint)
	_click(Vector2((keys[TouchCode.Key.OK] as Rect2i).get_center()))
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_true(zone.friend_submit_selected)
	await get_tree().process_frame
	var accept: Rect2i = BattlePageView.geometry().accept
	_click(Vector2(accept.get_center()))
	entry._present_state(entry._runtime.tick(0.0).paint)
	assert_eq(zone.modal_id, 271, "触控 OK 打开添加好友确认")
	await get_tree().process_frame


func _click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		get_tree().root.push_input(event, true)


func test_save_slot_mouse_hit() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.SAVE_SELECT
	entry._runtime.window_state = 4
	entry._runtime.save_slot_selected = 0
	entry._present_state(entry._runtime._paint(0.0))
	await wait_process_frames(2)
	var card: Control = entry._prime_view._slots._slot_details[1].get_node("Hit")
	_click(card.get_global_rect().get_center())
	entry._runtime.tick(0.0)
	assert_eq(entry._runtime.save_slot_selected, 1, "鼠标点击可选中显示的存档槽")
	entry._present_state(entry._runtime._paint(0.0))
	_click(card.get_global_rect().get_center())
	var result: Dictionary = entry._runtime.tick(0.0)
	assert_true(result.effects.any(func(effect: Dictionary) -> bool:
		return effect.get("kind") == "save-slot-selected" and effect.get("slot") == 1),
		"再次点击已选存档槽触发确认")


func test_settings_footer_uses_its_visible_controls() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.SETTINGS
	entry._runtime.window_state = 4
	var pressed: Array[int] = []
	var repeats: Array[int] = []
	var released: Array[bool] = []
	entry._prime_view.region_pressed.connect(func(key: int, count: int) -> void:
		pressed.append(key)
		repeats.append(count))
	entry._prime_view.region_released.connect(func() -> void: released.append(true))
	entry._present_state(entry._runtime._paint(0.0))
	await wait_process_frames(2)
	var settings: Control = entry._prime_view.get_node("Settings")
	assert_true(settings.configure(AssetCatalog))
	for item: Array in [["Window/Bounds/FooterLeft", TouchCode.Key.OK],
			["Window/Bounds/FooterRight", TouchCode.Key.BACK]]:
		var footer: Control = settings.get_node(item[0])
		_click(footer.get_global_rect().get_center())
		assert_eq(pressed.size(), 1, "重复配置不得重复连接")
		assert_eq(pressed.pop_back(), item[1], "点击可见页脚应发出对应动作")
		assert_eq(repeats.pop_back(), 1)
		assert_eq(released.size(), 1)
		released.clear()
	for item: Array in [["Window/Bounds/Content/Layout/Rows/Row0/Decrease", TouchCode.Pad.LEFT, 1],
			["Window/Bounds/Content/Layout/Rows/Row0/Increase", TouchCode.Pad.RIGHT, 1],
			["Window/Bounds/Content/Layout/Rows/Row4/Select", TouchCode.Pad.DOWN, 4],
			["Window/Bounds/Content/Layout/Rows/Row5/Select", TouchCode.Pad.DOWN, 5]]:
		var row_hit: Control = settings.get_node(item[0])
		_click(row_hit.get_global_rect().get_center())
		assert_eq(pressed.size(), 1, "重复配置不得重复连接")
		assert_eq(pressed.pop_back(), item[1], "点击可见设置行应发出对应动作")
		assert_eq(repeats.pop_back(), item[2])
		assert_eq(released.size(), 1)
		released.clear()
	for index in range(Entry.PrimeSettingsStore.DEFAULTS.size()):
		entry._runtime.settings_selected = index
		entry._present_state(entry._runtime._paint(0.0))
		await wait_process_frames(1)
		var increase: Control = settings.get_node("Window/Bounds/Content/Layout/Rows/Row%d/Increase" % index)
		_click(increase.get_global_rect().get_center())
		assert_eq(pressed, [TouchCode.Pad.RIGHT], "每个枚举行均处理自己的增加事件")
		assert_eq(repeats, [1])
		assert_eq(released.size(), 1)
		pressed.clear()
		repeats.clear()
		released.clear()


func test_field_window_capture_keeps_map_effect_but_excludes_overlays() -> void:
	var entry := _entry()
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot := FieldSlot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	var field: Node2D = FieldScene.instantiate()
	entry.add_child(field)
	entry._field = field
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var ordinary: Image = field._world_viewport.get_texture().get_image()
	var screen_without_effect: Image = get_viewport().get_texture().get_image()
	field._map_effect.present(MapEffectCatalog.static_state(MapEffectCatalog.Kind.WHITE))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var with_effect: Image = field._world_viewport.get_texture().get_image()
	var before_menu: Image = get_viewport().get_texture().get_image()
	assert_gt(_image_difference(ordinary, with_effect, Rect2i(150, 30, 40, 40)), 100,
		"真实地图特效必须改变野外画面")
	var message_position: Vector2 = Messages.message_position
	Messages.message_position = Vector2(135, 60)
	Messages.push(-1, "capture overlay")
	Messages.advance(0.3)
	NativeTouchFeedback._accept_position(Vector2(260, 100), false)
	NativeTouchFeedback._effects.back().player.pause()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var with_overlays: Image = get_viewport().get_texture().get_image()
	var message_area := Rect2i(135, 50, 100, 25)
	var feedback_area := Rect2i(240, 80, 40, 40)
	assert_gt(_image_difference(before_menu, with_overlays, message_area), 10,
		"消息必须实际绘制在画面上")
	assert_gt(_image_difference(before_menu, with_overlays, feedback_area), 10,
		"点击特效必须实际绘制在画面上")
	field._open_menu()
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var frozen: Image = UiWindows.background()
	assert_not_null(frozen)
	var scene_area := Rect2i(150, 30, 40, 15)
	assert_gt(_image_difference(screen_without_effect, frozen, scene_area), 100,
		"窗口快照保留真实地图特效")
	assert_lt(_image_difference(before_menu, frozen, scene_area), 5)
	assert_gt(_excluded_overlay_pixels(before_menu, with_overlays, frozen, message_area), 200,
		"消息绘制区域中的快照像素保留背景")
	assert_gt(_excluded_overlay_pixels(before_menu, with_overlays, frozen, feedback_area), 200,
		"点击特效绘制区域中的快照像素保留背景")
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var opened: Image = get_viewport().get_texture().get_image()
	assert_gt(_excluded_overlay_pixels(with_overlays, before_menu, opened, message_area), 10,
		"消息保持在窗口和遮罩之上")
	assert_gt(_excluded_overlay_pixels(with_overlays, before_menu, opened, feedback_area), 10,
		"点击特效保持在窗口和遮罩之上")
	assert_true(Messages.visible)
	assert_true(NativeTouchFeedback._effects.back().is_visible_in_tree())
	assert_true(field.menu_view.get_node("TouchControls").is_visible_in_tree())
	Messages.clear_all()
	Messages.message_position = message_position


func test_airship_settings_save_applies_cheat_without_reloading_map() -> void:
	var entry := _entry()
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot := FieldSlot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, Story.AIRSHIP_MAP_ID, Vector2i(16, 10))
	slot.progress.eventId = 65535
	var field: Node2D = FieldScene.instantiate()
	entry.add_child(field)
	entry._field = field
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	field.shared_page_requested.connect(entry._open_field_page)
	field._open_menu()
	var menu: Control = field.menu_view
	menu.settings_path = "user://test-airship-settings-%d.cfg" % Time.get_ticks_usec()
	menu.select_tab(MenuModel.Tab.OPTIONS)
	menu._activate_option(1)
	_advance_page(entry, 0.15)
	for key in [TouchCode.Pad.UP, TouchCode.Key.OK, TouchCode.Key.BACK]:
		entry._runtime.key_repeat(key, 1)
		entry._apply_effects(entry._runtime.tick(0.0).effects)
		entry._runtime.key_up()
	assert_eq(Entry.PrimeSettingsStore.load_settings(menu.settings_path).cheat, 1)
	assert_false(field.story._actor(Story.DEBUG_NPC_ID).is_empty(), "首行向上循环到作弊，保存后立即生效")
	if FileAccess.file_exists(menu.settings_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(menu.settings_path))


func test_field_settings_panel_uses_its_own_controls() -> void:
	var entry := _entry()
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot := FieldSlot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	var field: Node2D = FieldScene.instantiate()
	entry.add_child(field)
	entry._field = field
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	field.shared_page_requested.connect(entry._open_field_page)
	field.shared_page_touch_pressed.connect(entry._on_field_page_touch_pressed)
	field.shared_page_touch_released.connect(entry._on_field_page_touch_released)
	field._open_menu()
	var menu: Control = field.menu_view
	menu.select_tab(MenuModel.Tab.OPTIONS)
	menu._activate_option(1)
	var panel: Node2D = menu.get_node("TouchControls")
	var pressed: Array[int] = []
	panel.key_pressed.connect(func(key: int) -> void: pressed.append(key))
	assert_true(menu.settings_open, "从选项页打开环境设定")
	_advance_page(entry, 0.15)
	await wait_process_frames(2)
	var down: Control = panel.get_node("InteractionLayer/Down")
	_click(down.get_global_rect().get_center())
	entry._runtime.tick(0.0)
	assert_eq(pressed, [TouchCode.Pad.DOWN], "方向盘只发送一次")
	assert_eq(entry._runtime.settings_selected, 1, "方向盘可通过原生控件切换设置项")
	var before: int = entry._runtime.settings.sound_mode
	_click((panel.get_node("InteractionLayer/Confirm") as Control).get_global_rect().get_center())
	await wait_process_frames(3)
	entry._runtime.tick(0.0)
	assert_eq(pressed, [TouchCode.Pad.DOWN, TouchCode.Key.OK], "OK 只发送一次")
	assert_ne(int(entry._runtime.settings.sound_mode), before, "OK 修改当前设置")
	_click((panel.get_node("InteractionLayer/Clear") as Control).get_global_rect().get_center())
	await wait_process_frames(3)
	entry._runtime.tick(0.0)
	assert_eq(pressed, [TouchCode.Pad.DOWN, TouchCode.Key.OK, TouchCode.Key.BACK], "CLR 只发送一次")
	assert_lt(entry._runtime.window_state, 0, "CLR 开始关闭设置")
	entry._runtime.key_up()


func test_field_without_shared_page_keeps_stale_prime_overlay_hidden() -> void:
	var entry := _entry()
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.modal_state = -1
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._present_state(entry._runtime._paint(0.0))
	assert_false(entry._prime_view.visible, "普通野外仍压住网络回包遗留的 Prime 收框层")


func test_network_and_save_contents_belong_to_their_windows() -> void:
	var entry := _entry()
	entry._field = null
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._runtime.window_state = 4
	entry._present_state(entry._runtime._paint(0.0))
	var notice: Node = entry._prime_view._notice
	assert_true(notice.presentation_window().is_ancestor_of(notice._content),
		"网络提示正文属于窗口，不会进入背景快照")
	assert_true(notice._body.is_visible_in_tree(), "提示正文在初始网络页显示")
	entry._runtime.network_menu_open = true
	entry._present_state(entry._runtime._paint(0.0))
	assert_false(notice._body.visible, "连接成功后不再显示提示正文")
	var notice_title: Control = notice.presentation_window().get_node("Bounds/Title")
	assert_almost_eq(notice_title.get_global_rect().get_center().y,
		notice.presentation_window().window_rect().position.y + 11.0, 0.01,
		"网络菜单的标题跟随调整后的窗框")

	entry._runtime.scene = Prime.SAVE_SELECT
	entry._runtime.window_state = 4
	entry._present_state(entry._runtime._paint(0.0))
	var slots: Node = entry._prime_view._slots
	assert_true(slots.presentation_window().is_ancestor_of(slots._content),
		"存档页内容与窗框一起排除在背景快照之外")
	assert_true(slots._content.is_visible_in_tree(), "开始游戏的存档页内容可见")


func test_market_home_content_follows_its_window() -> void:
	for config in [
		{"path": "res://game/prime/pages/market_view/market_view.tscn",
			"paint": {"network_market_open": true, "network_market_page": 0}},
		{"path": "res://game/prime/pages/market_buy_kind/market_buy_kind.tscn",
			"paint": {"network_market_open": true, "network_market_page": 3}},
		{"path": "res://game/prime/pages/island_view/island_view.tscn",
			"paint": {"network_island_open": true, "network_island_page": 0}},
	]:
		var page: Node = load(config.path).instantiate()
		add_child_autofree(page)
		assert_true(page.configure(AssetCatalog))
		var paint: Dictionary = config.paint.duplicate()
		paint.merge({"scene": Prime.NETWORK, "window_state": 1})
		page.present(paint)
		var frame: Control = page.presentation_window()
		assert_true(frame.is_ancestor_of(page._body_clip))
		frame.advance_transition(0.075)
		var title: Control = frame.get_node("Bounds/Title")
		assert_almost_eq(title.get_global_rect().get_center().y,
			frame.window_rect().position.y + 11.0, 0.01)
		assert_almost_eq(page._body_clip.global_position.y, frame.window_rect().position.y, 0.01)
		page.hide()


func test_network_and_save_background_captures_exclude_window_contents() -> void:
	for _frame in 5:
		await get_tree().process_frame
	var entry := _entry()
	entry._field = null
	var backdrop := ColorRect.new()
	backdrop.color = Color.GREEN
	backdrop.size = Vector2(400, 240)
	entry._background.add_child(backdrop)
	var notice: Node = entry._prime_view._notice
	var slots: Node = entry._prime_view._slots
	for page in [notice, slots]:
		var marker := ColorRect.new()
		marker.color = Color.RED
		marker.position = Vector2(10, 10)
		marker.size = Vector2(20, 20)
		page._content.add_child(marker)
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	for scene in [Prime.NETWORK, Prime.SAVE_SELECT]:
		entry._runtime.scene = scene
		entry._runtime.window_state = 4
		entry._present_state(entry._runtime._paint(0.0))
		for _frame in 3:
			await get_tree().process_frame
		var frozen: Image = UiWindows.background()
		assert_not_null(frozen, "开窗后应保存背景快照")
		if frozen != null:
			var pixel := Vector2i(Vector2(frozen.get_size()) * Vector2(20.0 / 400.0, 20.0 / 240.0))
			assert_gt(frozen.get_pixelv(pixel).g, 0.9, "背景快照不能包含红色窗口内容")
		entry._prime_view.hide()
		for _frame in 5:
			await get_tree().process_frame
