extends Node2D
const GameKeys = preload("res://engine/input/game_keys.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
## Main：标题、选档、Prime 页面与 Field/Battle 的宿主。
## 显示倍率只在这里设置；业务状态交给各 runtime 与模型脚本。
##
## 启动链路：`_runtime.start()` → 欢迎页（计时满 3000 ms 才认确定键）→ NetDsp 本地存档检查 →
## 开机 LOGO（时长与音频点都在 `title_visual` 的 `logo` 动画里）→ TITLE。状态在 `startup_runtime.gd`，
## 画面由 `background`／`title_visual`／`prime_view` 三个视图各自消费同一份 `paint`。
##
## 时钟：逻辑按真实 delta 每帧推进，没有逻辑帧节流；画面时序（LOGO、标题入场、菜单展开）
## 全在各视图的 `AnimationPlayer` 里，脚本只消费它们的 `animation_finished`。这个游戏没有 pause。

const PrimeTitleRuntime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const InventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const PrimeSettingsStore = preload("res://game/prime/settings/prime_settings_store/prime_settings_store.gd")
const ServiceClient = preload("res://game/field/network/service_client/service_client.gd")
## 服务与游戏独立启动；发布者配置优先，其次为本地端口或游戏默认地址。
const LOCAL_SERVICE_PORT_ENV := "BATTLEMONSTER_LOCAL_SERVICE_PORT"
const SERVICE_CONFIG_PATH := "res://server-config.tres"
const DEFAULT_SERVICE_CONFIG_PATH := "res://game/prime/entry/default_service_config.tres"
const SaveStore = preload("res://engine/data/save_store/save_store.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const MailTransaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const MailTransactionRuntime = preload("res://game/prime/network/mail_transaction_runtime/mail_transaction_runtime.gd")
const IslandBoxTransaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const IslandProgressTransaction = preload("res://game/save/island_progress_transaction/island_progress_transaction.gd")
const BattleTransaction = preload("res://game/save/battle_transaction/battle_transaction.gd")
const BattleTransactionRuntime = preload("res://game/prime/network/battle_transaction_runtime/battle_transaction_runtime.gd")
const BattleSession = preload("res://game/prime/network/battle_session/battle_session.gd")
const BattleTransition = preload("res://game/battle/presentation/battle_transition/encounter_transition.tscn")
const BattleChallenge = preload("res://game/save/battle_challenge/battle_challenge.gd")
const IslandBoxRuntime = preload("res://game/prime/network/island_box_transaction_runtime/island_box_transaction_runtime.gd")
const MarketTransactionRuntime = preload("res://game/prime/network/market_transaction_runtime/market_transaction_runtime.gd")
## 发布版 `user://` 走产品自己的目录（`use_custom_user_dir`），老玩家的档在默认布局里，首次启动搬一次。
const UserDirMigration = preload("res://engine/data/user_dir_migration/user_dir_migration.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const EventScripts = preload("res://engine/data/event_scripts/event_scripts.gd")
const FIELD_SCENE = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const EVOLUTION_SCENE = preload("res://game/growth/monster_evolution/monster_evolution.tscn")
const EVOLUTION_SOUND := 119
const TITLE_MUSIC := 101
const PrimeLayout = preload("res://game/prime/ui/layout/layout.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const NativeTextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const StartupPreload = preload("res://engine/data/startup_preload/startup_preload.gd")
const StartupPreloadConfig = preload("res://game/prime/entry/startup_preload_config.gd")
## 振动档位 → 时长（毫秒）：档位是 `MdaData.vibration_option` 的 `&3` 取值（0 档不振）。
## `Menu_Setup_mKeyPressed` 行3 改完档位随即 `EFC_mdaVIBRATE()` 按档位振一次。
const SETTING_VIBRATION_MS := [0, 60, 100, 200]
## 音量试听的音效：`Menu_Setup_mKeyPressed` 改音量后调 `EFC_mdaPlayDATA(123)`。
## 编号 123 在 `audio/ogg` 里是 `23_effe9.ogg`；同一编号也是试听绕过声音模式的例外
## （`wiki\index.md`「音量 0–5、声音模式及标题 101／试听 123 的既有模式例外」）。
const VOLUME_PREVIEW_RESOURCE_ID := 123
## 战斗视图由野外运行时自己实例化，启动层按这个场景路径认出它来接设置项即时生效的信号。
const BATTLE_SCENE_PATH := "res://game/battle/combat/battle.tscn"
## 事件脚本总表可由本场景覆盖；未指定时使用资源目录配置的内容。
@export var event_scripts: EventScripts

@onready var _title = $Title
@onready var _background = $Background
@onready var _prime_view: Node2D = $PrimeView
@onready var _gamepad_hints: CanvasLayer = GamepadHints
## 消息栈是 autoload（`Messages`）：全局唯一浮层，这里只取引用传给野外运行时。
@onready var _messages: Control = get_node_or_null("/root/Messages") as Control
@onready var _audio: Node = get_node("/root/AudioManager")

var _runtime: PrimeTitleRuntime
var _startup_preload: StartupPreload
var _launch_time_scale := Engine.time_scale
var _title_sprites: Array[Sprite2D]:
	get: return _title._title_sprites
	set(value): _title._title_sprites = value
var _menu_labels: Array[Label]:
	get: return _title._menu_labels
	set(value): _title._menu_labels = value
var _menu_text: Array[String]:
	get: return _title._menu_text
	set(value): _title._menu_text = value
var _title_textures: Array[Texture2D]:
	get: return _title._title_textures
	set(value): _title._title_textures = value
var _fade_overlay: ColorRect:
	get: return _title._fade_overlay
	set(value): _title._fade_overlay = value
var _save_store: RefCounted
var _local_service_client: Node
var _network_busy_task := 0
var _network_transport_busy := false
var _network_transition_waiting := false
var _network_timeout_task := 0
var _network_timeout_message := ""
var _local_service_id := ""
var _authenticated_id := ""
var _local_service_slot := -1
var _authenticated_service := ""
var _local_service_auth_retried := false
var _pending_local_action := {}
var _market_service_id := ""
var _market_recovering := false
var _market_request_inflight := false
var _market_auth_retried := false
var _mail_service_id := ""
var _mail_recovering := false
var _mail_request_inflight := false
var _mail_auth_retried := false
var _battle_recovering := false
var _battle_service_id := ""
var _battle_auth_retried := false
var _battle_request_inflight := false
var _battle_starting := false
var _battle_live_report := false
var _battle_session: Node2D
var _battle_transition: Control
var _evolution_queue: Array[Dictionary] = []
var _evolution_view: Node2D
var _evolution_source := 0
var _evolution_field_mode := Node.PROCESS_MODE_INHERIT
var _evolution_field_visible := false
var _evolution_message_mode := Node.PROCESS_MODE_INHERIT
var _evolution_message_visible := false
var _evolution_hints_visible := false
var _field_slot := -1
var _evolution_blocked := false
var _island_box_recovering := false
var _island_box_inflight := false
var _island_box_auth_retried := false
var _island_box_service_id := ""
var _island_box_live := false
var _island_box_journal_saved := false
var _island_box_tile := Vector2i.ZERO
var _island_box_map := -1
var _island_box_interior := false
var _island_progress_live := false
var _island_progress_recovering := false
var _island_progress_inflight := false
var _local_service_configuration_error := ""
var _field: Node2D
## 当前进的未知岛（岛主编号）：开箱要按它上报（原生包 293 的第一个参数）。
var _current_island_id := ""
var _current_island_day := -1
var _current_island_service_id := ""
var _current_island_username := ""
var _field_prime_page: bool:
	get:
		return _field != null and _field.menu_open and \
			(_field.menu_view.settings_open or _field.menu_view.help_open)
var _prime_view_configured := false
var _capture_viewport: SubViewport:
	get: return _title._capture_viewport
	set(value): _title._capture_viewport = value
var _captured_background: Texture2D:
	get: return _title._captured_background
	set(value): _title._captured_background = value
var _rendered_scene := -1
## 最近一次 tick 产出的 paint：命中区每帧都按它重摆，不等到下一个 50 ms tick。
var _last_paint: Dictionary = {}
var _slot_progress: Array[Dictionary] = []
var _reported_slot_recovery := {}
var _title_flash: Node2D:
	get: return _title._title_flash
	set(value): _title._title_flash = value


func _ready() -> void:
	_prime_view.region_pressed.connect(_on_region_pressed)
	_prime_view.region_hovered.connect(_on_region_hovered)
	_prime_view.region_released.connect(_on_region_released)
	_prime_view.market_price_transition_finished.connect(
		func(opened: bool) -> void: _runtime.market_runtime.finish_price_transition(_runtime, opened))
	_launch_time_scale = Engine.time_scale
	_runtime = PrimeTitleRuntime.new()
	_runtime.market_runtime.detail_key_pressed.connect(_prime_view.handle_market_detail_key)
	_prime_view.market_detail_closed.connect(
		func() -> void: _runtime.market_runtime.finish_detail(_runtime))
	_startup_preload = StartupPreloadConfig.create(
		AssetCatalog.map_scene_directory, AssetCatalog.load_monster_content_catalog())
	if _startup_preload == null:
		get_tree().quit(1)
		return
	_save_store = SaveStore.new("user://", Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	# 在读写任何用户文件（存档槽、设置）之前先搬：只看默认布局那一份，搬过一次就再也不碰。
	var migration_files: Array[String] = [
		_save_store.slot_path(0).get_file(), _save_store.slot_path(1).get_file(),
		PrimeSettingsStore.SETTINGS_PATH.get_file(),
	]
	var migrated := UserDirMigration.migrate(migration_files)
	if migrated < 0:
		get_tree().quit(1)
		return
	if migrated > 0:
		print("User files migrated to %s: %d" % [OS.get_user_data_dir(), migrated])
	var port_text := OS.get_environment(LOCAL_SERVICE_PORT_ENV).strip_edges()
	var service_config := ServiceClient.load_service_config(
		SERVICE_CONFIG_PATH, port_text, DEFAULT_SERVICE_CONFIG_PATH)
	_local_service_client = ServiceClient.new()
	if service_config.ok:
		_local_service_client.base_url = service_config.url
		_local_service_client.trusted_ca = service_config.get("trusted_ca")
	else:
		_local_service_configuration_error = str(service_config.error)
	_local_service_client.response_received.connect(_on_local_service_response)
	_local_service_client.busy_changed.connect(_on_network_busy_changed)
	BusyOverlay.confirmation_closed.connect(_on_network_timeout_confirmed)
	add_child(_local_service_client)
	_refresh_slots()
	_runtime.set_settings(PrimeSettingsStore.load_settings())
	_apply_display_setting(_runtime.settings)
	Engine.time_scale = _launch_time_scale
	_audio.activate(self)
	# 精灵市场买卖要改当前存档槽的金币与球袋：Prime 层没有常驻 Story 实例，
	# 市场页面只读取已提交的槽位；交易写盘由入口协调。
	_runtime.market_read_progress = _market_progress
	_audio.apply_settings(self, _runtime.settings)
	_load_resources()
	_prime_view_configured = _prime_view.configure(AssetCatalog)
	if not _prime_view_configured:
		push_error(_prime_view.last_error)
	else:
		_prime_view.slot_progress = _slot_progress
	_load_prime_pages()
	for target in [PrimeTitleRuntime.NETWORK, PrimeTitleRuntime.PRESENT, PrimeTitleRuntime.ZONE]:
		_runtime.set_notice(target, _prime_view.notice_resource(target))
	_runtime.start()
	# 主菜单三个图层交给大场景管理器：进野外/战斗时整层隐藏，标题 ANI 也停推进。
	BigScenes.bind_menu([_background, _title, _prime_view], [_title])
	# LOGO 的两声是跨场景接线；`main.tscn` 只当入口不接线，所以连在这里。
	_title.logo_sound_requested.connect(_on_logo_sound_requested)
	_title.logo_finished.connect(_on_logo_finished)
	_title.title_entrance_finished.connect(_play_title_music)
	_title.menu_ready_changed.connect(func(ready: bool) -> void: _runtime.title_runtime.menu_interactive = ready)
	set_process(true)


func _process(delta: float) -> void:
	if _evolution_view != null:
		return
	if _field != null and _battle_session == null and not _field_prime_page and _field.battle_view == null and \
			_field.focused and _start_queued_evolution():
		return
	if _field != null and not _field_prime_page and _field.battle_view == null:
		_field.resume_after_evolutions()
		if _field == null:
			return
	_update_gamepad_hints()
	_advance_startup_preload()
	if _battle_session != null:
		return
	if _field != null and not _field_prime_page:
		_field.advance(delta)
		return
	_runtime.apply_presentation(_prime_view.presentation_state())
	var tick: Dictionary = _runtime.tick(delta)
	if tick.is_empty():
		# 命中区按「最新状态」每帧重摆：状态刚切换时按钮池不能还挂着上一屏的区域，
		# 否则新画面刚出现的第一次点击会落在旧区域外面。
		if not _last_paint.is_empty():
			_bind_hit_areas(_last_paint)
		return
	if _runtime.scene == PrimeTitleRuntime.NETWORK:
		var market_changed := _apply_market_results()
		var island_changed := _apply_island_results()
		if market_changed or island_changed:
			tick.paint = _runtime._paint(0.0)
			if _runtime.warning_kind != 0:
				tick.paint["warning_kind"] = _runtime.warning_kind
				tick.paint["warning_state"] = _runtime.warning_state
				tick.paint["warning_text"] = _runtime.warning_text
	_apply_effects(tick.effects)
	_finish_network_transition()
	if _field != null:
		if not _field_prime_page:
			return
		if _runtime.scene == PrimeTitleRuntime.TITLE:
			_finish_field_page()
			return
		Engine.time_scale = _launch_time_scale * _runtime.speed_scale()
	_present_state(tick.paint)


func _finish_network_transition() -> void:
	if _network_transition_waiting and not _runtime.network_runtime.transition_pending():
		_network_transition_waiting = false
		if not _network_transport_busy:
			_on_network_busy_changed(false)


## 预载推进：每帧由 `StartupPreload.advance()` 同步装 3 个资源（没有工作线程；Web 单线程导出同样这么跑）。
## 欢迎页期间装共用组件、标题 ANI、音频、战斗 UI、菜单、野外与地图，之后片头／标题／野外继续装
## 角色与怪物 ANI。等欢迎页首帧画出来（`_rendered_scene` 由 `_render()` 写入）再开始，免得解码负载挤进首帧。
func _advance_startup_preload() -> void:
	if _rendered_scene < 0 or _startup_preload.is_finished():
		return
	_startup_preload.advance()
	_runtime.startup_load_ratio = _startup_preload.ratio()


## 键盘与手柄按键经 InputMap 动作分派；摇杆只用于野外移动。
## Prime 页交给运行时。鼠标与触控走 Control 的 `gui_input`（命中区按钮池）。
func _input(event: InputEvent) -> void:
	if _battle_transition != null:
		get_viewport().set_input_as_handled()
		return
	if _evolution_view != null:
		get_viewport().set_input_as_handled()
		return
	if _gamepad_hints.observe(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadMotion:
		if not BusyOverlay.is_active() and _battle_session == null and \
				_field != null and not _field_prime_page and _field.battle_view == null and \
				_field.handle_stick(event):
			get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey or event is InputEventJoypadButton):
		return
	if BusyOverlay.is_active() and event.is_pressed():
		BusyOverlay.handle_key_event(event)
		get_viewport().set_input_as_handled()
		return
	if _battle_session != null:
		if _battle_session.handle_key(event):
			get_viewport().set_input_as_handled()
		return
	if _field != null and not _field_prime_page:
		if _field.handle_key(event):
			get_viewport().set_input_as_handled()
		return
	if _handle_prime_key_event(event):
		get_viewport().set_input_as_handled()


func _update_gamepad_hints() -> void:
	var text := "方向:选择  A:确认  B:返回"
	if _field != null and not _field_prime_page:
		if _field.battle_view != null:
			var battle: Control = _field.battle_view
			if battle.phase == "command" and battle._manual_command():
				text = "方向:选择  A:确认  B:返回  Y:自动  LB:信息  RB:捕获"
			elif battle.phase not in ["loading", "result", "defeat", "settlement_error"]:
				text = "方向:选择  A:确认  B:返回  Y:自动"
		elif not _field.dialogue.is_empty() and _field._chat_view != null and \
				_field._chat_view.is_visible_in_tree():
			text = "A:继续  B:退出"
		elif _field._field_touch_style() != 0:
			text = "方向:移动 START:菜单 A:交互 X:飞艇 Y:图鉴 LB:存档 RB:地图"
	elif _runtime != null and _runtime.scene == PrimeTitleRuntime.NETWORK:
		if _runtime.id_input_active():
			text = "方向:选数字  X:输入  Y:删除  A:完成  B:取消"
		elif _runtime.id_input_selected():
			text = "A:进入输入  B:返回"
		elif _runtime.market_runtime.is_open() and _runtime.market_runtime.sell_substate == \
				_runtime.market_runtime.SellSubstate.PRICE:
			text = "方向:选择  X:输入  Y:删除  A:确认  B:返回"
		elif _runtime.network_runtime.network_mail_open and _runtime.number_pad_active():
			text = "方向:选数字  X:输入  Y:删除  A:完成  B:取消"
		elif _runtime.market_runtime.is_open() and \
				_runtime.market_runtime.page == _runtime.market_runtime.Page.BUY_LIST:
			text = "方向:选择  A:确认  B:返回  LB/RB:排序"
		else:
			text = "方向:选择  A:确认  B:返回"
	if UiWindows.footer_available(WindowTransition.FooterSlot.MIDDLE) and \
			not (_runtime != null and \
				(_runtime.id_input_selected() or _runtime.number_pad_active())):
		text += "  X:中键"
	_gamepad_hints.present(text)


func _handle_prime_key_event(event: InputEvent) -> bool:
	if BusyOverlay.is_active() and event.is_pressed():
		return BusyOverlay.handle_key_event(event)
	if (_field != null and not _field_prime_page) or _runtime == null:
		return false
	if event is InputEventKey and event.echo:
		return false
	var id_input := _runtime.id_input_selected()
	var middle_available := not _runtime.number_pad_active() and \
		UiWindows.footer_available(WindowTransition.FooterSlot.MIDDLE)
	var keycode := GameKeys.keycode_of(event, middle_available and not id_input)
	var key: int
	var editing_number := _runtime.number_pad_active()
	var delete_key: bool = event is InputEventKey and \
		(event.physical_keycode == KEY_BACKSPACE or event.keycode == KEY_BACKSPACE)
	if editing_number and (delete_key or (event is InputEventJoypadButton and \
			InputMap.event_is_action(event, "game_book"))):
		key = NumberPad.Key.DELETE
	elif editing_number and InputMap.event_is_action(event, "game_window_middle"):
		key = NumberPad.Key.DIGIT
	elif middle_available and not id_input and keycode == KEY_SPACE:
		key = PrimeLayout.PanelKey.MIDDLE
	else:
		key = _runtime.device_keycode_to_native(keycode)
	if _runtime.number_pad_active():
		var digit := NumberPad.digit_of(event)
		if digit >= 0:
			key = PrimeLayout.NUMBER_PAD_DIGIT_0 + digit
	if key == 0:
		return false
	if GameKeys.is_pressed(event):
		_runtime.key_down(key)
	else:
		_runtime.key_up()
	return true


## 命中区按钮被点到：按原生键码派发（`repeats` = 同一区域连按次数，等价原生触点的 press_count）。
func _on_region_pressed(key: int, repeats: int) -> void:
	if _runtime == null or BusyOverlay.is_active():
		return
	_runtime.key_repeat(key, repeats)


func _on_region_hovered(key: int) -> void:
	if _runtime == null or BusyOverlay.is_active():
		return
	if key >= PrimeLayout.NUMBER_PAD_DIGIT_0 and key <= PrimeLayout.NUMBER_PAD_DIGIT_0 + 9:
		_runtime.select_number_pad_digit(key - PrimeLayout.NUMBER_PAD_DIGIT_0)


## 命中区按钮松开：与原生触点抬起一样，把按住的键清回 0。
func _on_region_released() -> void:
	if _runtime != null:
		_runtime.key_up()


func _load_resources() -> void:
	if AssetCatalog.load_gameplay_catalog() == null:
		push_error("Prime monster data is unavailable.")
		return

	for text_id: int in [383, 384, 385, 386, 387]:
		_menu_text.append(AssetCatalog.text_message(Msg.SOURCE, text_id))

	# 菜单底条用原版 `ui_title2.fbm` 的两帧（各 80×23）：拼进 title_visual.webp 时右边被裁了 2px，
	# 再从图集切会少一条边（按钮右边看起来消失了），所以这里直接读独立贴图。
	for bar_path: String in ["res://game/prime/title/title_visual/title_bar_0.webp",
			"res://game/prime/title/title_visual/title_bar_1.webp"]:
		var bar: Variant = load(bar_path)
		if not bar is Texture2D:
			push_warning("标题菜单底条贴图缺失：%s" % bar_path)
			continue
		_title_textures.append(bar)

func _load_prime_pages() -> void:
	var font := PrimeLayout.UI_FONT
	for target in [PrimeTitleRuntime.METHOD, PrimeTitleRuntime.INFO]:
		var path := "common/info.fxt"
		if target == PrimeTitleRuntime.METHOD:
			path = "skt/method.fxt"
		var resource: Variant = AssetCatalog.load_text(path)
		if not resource is Dictionary or not resource.get("records") is Array or \
				resource.records.size() == 0 or resource.records.size() % 2 != 0:
			push_error("Prime page resource is invalid: %s" % path)
			return
		var pages: Array[Dictionary] = []
		var records: Array = resource.records
		for index in range(0, records.size(), 2):
			if not records[index] is Dictionary or not records[index].get("text") is String or \
					not records[index + 1] is Dictionary:
				push_error("Prime page record is invalid: %s:%d" % [path, index])
				return
			var body := ""
			if records[index + 1].get("text") is String:
				body = records[index + 1].text
			elif records[index + 1].get("text_status") == "removed-korean":
				push_warning("Prime text was removed in the source: %s:%d" % [path, index + 1])
			else:
				push_error("Prime page text is unavailable: %s:%d" % [path, index + 1])
				return
			if target == PrimeTitleRuntime.INFO and index == 0:
				body += "\n[color=#F0F0F0]V1.0.0[/color]"
			var classification: bool = target == PrimeTitleRuntime.INFO and index == 4
			var title_layout := NativeTextLayout.layout(records[index].text,
				font, PrimeLayout.FONT_SIZE, 0.0, false, Color("#FFB655"))
			var body_width := 173.0
			if classification:
				body_width = 0.0
			var body_layout := NativeTextLayout.layout(body, font, PrimeLayout.FONT_SIZE,
				body_width, not classification)
			if not title_layout.error.is_empty() or not body_layout.error.is_empty():
				push_error("Prime text layout failed: %s:%d: %s %s" % [
					path, index, title_layout.error, body_layout.error])
				return
			var lines: Array[String] = []
			for line: Dictionary in body_layout.lines:
				lines.append(line.text)
			pages.append({"title": records[index].text, "lines": lines,
				"title_line": title_layout.lines[0], "rich_lines": body_layout.lines})
		_runtime.set_pages(target, pages)


func _present_state(paint: Dictionary) -> void:
	paint["number_pad_digit_held"] = _runtime != null and _runtime._held_key == NumberPad.Key.DIGIT
	_prime_view.sync_dialogs(paint)
	_render(paint)


func _render(paint: Dictionary) -> void:
	if int(paint.scene) != _rendered_scene:
		if _field == null and int(paint.scene) in [11, 12, 13, 14, 15, 16, 17]:
			_capture_title()
		elif _capture_viewport != null:
			_title.release_capture()
		_rendered_scene = int(paint.scene)
	_title.present(paint)
	_background.present(paint.scene, _captured_background)
	_prime_view.present(paint)
	# 只有野外独占推进时才压住 Prime 的陈旧页面／收框相位，避免进岛回包重新显示静止的覆盖层。
	# OPTION 主动打开的设置／帮助仍由 Prime 推进，必须保留画面与命中区（与 `_process` 同一判据）。
	if _field != null and not _field_prime_page:
		_prime_view.hide()
	else:
		_bind_hit_areas(paint)
	_last_paint = paint
	queue_redraw()


## 命中区（GUI 按钮池）按当前 paint 重摆。每帧都调：页面自己的 `present()` 只在 tick 里跑，
## 命中区不能等下一个 tick，否则状态刚切换时第一次点击会落在上一屏的旧区域上。
func _bind_hit_areas(paint: Dictionary) -> void:
	if paint.scene == PrimeTitleRuntime.TITLE:
		# 标题页的命中区是运行时自己产出的：菜单未开时是一整块「TOUCH THE SCREEN」，
		# 菜单开了才有逐项区域（用标题视图的实际矩形）。
		if bool(paint.menu_open):
			_prime_view.bind_regions(_title.menu_regions(int(paint.selected), self))
		else:
			var title_regions: Array[Dictionary] = []
			title_regions.assign(paint.regions)
			_prime_view.bind_regions(title_regions)
	elif paint.scene in [PrimeTitleRuntime.SETTINGS, PrimeTitleRuntime.SAVE_SELECT]:
		_prime_view.bind_regions(_prime_view.regions)
	if paint.scene == PrimeTitleRuntime.NETWORK and paint.get("network_battle_zone", false):
		_prime_view.bind_regions(_prime_view.regions)
	if paint.get("modal_state", 0) != 0 or paint.get("warning_kind", 0) != 0 or \
			paint.scene in [PrimeTitleRuntime.NOT_MEM, PrimeTitleRuntime.NOT_SPACE,
				PrimeTitleRuntime.NETWORK]:
		_prime_view.bind_regions(_prime_view.regions)


## `logo` 动画 1.55 s 的方法轨到这里：走 `AudioManager` 而不是在场景里塞 `AudioStreamPlayer`，
## 音量与声音模式（效果音关掉时不响）才跟设置一致。
func _on_logo_sound_requested(resource_id: int) -> void:
	_audio.play_effect(self, resource_id)


## `logo` 动画播完 = LOGO 状态结束：状态机只等这一声，不另计时。
func _on_logo_finished() -> void:
	if _runtime != null and _runtime.scene == PrimeTitleRuntime.LOGO:
		_runtime.complete_logo()


func _play_title_music() -> void:
	if _field == null and _audio.music_id != TITLE_MUSIC:
		_audio.play_music(self, TITLE_MUSIC, true)


func _apply_effects(effects: Array) -> void:
	_audio.apply_settings(self, _runtime.settings)
	for effect_value: Variant in effects:
		if not effect_value is Dictionary:
			continue
		var effect: Dictionary = effect_value
		match effect.get("kind", ""):
			"startup-storage-check":
				var error: int = _save_store.check_storage()
				if error == OK:
					_runtime.set_settings(PrimeSettingsStore.load_settings())
					_audio.apply_settings(self, _runtime.settings)
					_apply_display_setting(_runtime.settings)
				else:
					# exe 写不了日志文件时，这行是唯一能看到的现场：哪个目录、什么 errno。
					push_error("Save storage is not writable: %s (%s)" % [
						ProjectSettings.globalize_path(_save_store.directory), error_string(error)])
				_runtime.complete_storage_check(error)
			"application-exit":
				get_tree().quit()
			"setting-changed":
				for setting_effect: Dictionary in _setting_effects(_runtime.settings,
						String(effect.setting_key), int(effect.previous_value)):
					_apply_setting_effect(setting_effect, _runtime.settings)
			"audio-request", "audio-volume", "vibrate":
				_apply_setting_effect(effect, _runtime.settings)
			"audio-background":
				_audio.play_music(self, int(effect.resource_id), int(effect.resource_id) == TITLE_MUSIC)
			"title-music":
				_play_title_music()
			"audio-stop-all":
				_audio.stop_all(self, bool(effect.get("release", false)))
			"settings-save":
				_save_settings(effect.settings)
				_apply_display_setting(effect.settings)
			"save-slot-selected":
				_enter_field(effect)
			"save-slot-delete":
				var slot := int(effect.slot)
				var blocked := _market_slot_error(slot)
				var error: int
				if not blocked.is_empty():
					error = ERR_BUSY
				else:
					error = _save_store.delete_slot(slot)
				_runtime.complete_slot_delete(error)
				if not blocked.is_empty():
					_runtime.set_warning(1, blocked)
				if error == OK:
					_refresh_slots()
			"local-account":
				_begin_local_service_action({"action": "profile", "slot": _runtime.save_slot_selected})
			"local-service-request":
				_begin_local_service_action(effect)
			"local-service-detail-action":
				if effect.action.get("kind") == "market-buy":
					_begin_local_service_action({"action": "market-buy",
						"slot": _runtime.save_slot_selected, "id": effect.action.get("id", ""),
						"price": effect.action.get("price", 0), "detail": true})
				else:
					_begin_local_service_action({"action": "detail-action",
						"slot": _runtime.save_slot_selected, "detail": effect.action})


## 三种「设置效果」的落点：`audio-request`（`EFC_mdaPlayDATA`，123 号是音量试听）、
## `audio-volume`（`EFC_mdaVOLUME` 的总线音量）与 `vibrate`（`EX_mdaVibrator(1, 时长)`）。
## Prime 设置页与启动检查追加的效果不带自己的设置，用启动层当前那份；战斗内系统菜单把当场
## 那份一起带过来（`apply_setting_change`）。
func _apply_setting_effect(effect: Dictionary, settings: Dictionary) -> void:
	match effect.get("kind", ""):
		"audio-request":
			_audio.play_effect(self, int(effect.resource_id),
				int(effect.resource_id) == VOLUME_PREVIEW_RESOURCE_ID)
		"audio-volume":
			_audio.apply_settings(self, settings)
		"vibrate":
			Input.vibrate_handheld(int(effect.duration_ms))


## 一行设置改值当场产生的效果（`Menu_Setup_mKeyPressed`）：音量当场作用到总线、非 0 时
## 再试听 123 号音效，振动按档位振一次。速度只存（原生只在该画布是 `CANVAS_GAME` 时才
## `EFC_thrSPEED`）、声音模式与画面只改字节，原生都没有即时调用，所以这里也不产生效果。
## **全工程唯一的一张「哪一行 → 什么效果」映射表**：Prime 设置页（`prime/settings_runtime.gd`
## 只发 `setting-changed`）与战斗内系统菜单（`apply_setting_change`）都落到这里，不要在别处再写一份。
## 野外菜单的环境设定直接开 Prime 设置页（`shared_page_requested`），改值走同一条 `setting-changed`，
## 所以野外没有自己的「整份设置求差」入口。
func _setting_effects(settings: Dictionary, setting_key: String, previous_value: int) -> Array:
	var effects: Array = []
	if setting_key == "volume":
		effects.append({"kind": "audio-volume"})
		if int(settings.volume) > 0:
			effects.append({"kind": "audio-request", "resource_id": VOLUME_PREVIEW_RESOURCE_ID})
	elif setting_key == "vibration" and int(settings.vibration) != previous_value:
		var duration_ms := int(SETTING_VIBRATION_MS[int(settings.vibration)])
		if duration_ms > 0:
			effects.append({"kind": "vibrate", "duration_ms": duration_ms})
	return effects


## 进野外、野外菜单保存与战斗结束回地图三处共用的「按当前设置施加」：速度（`EFC_thrSPEED` 在工程里
## 就是 `Engine.time_scale`）与总线音量。原生 `EFC_thrSPEED` 只在该画布是 `CANVAS_GAME` 时才调
## （`Menu_Setup_mKeyPressed` 行0），所以战斗内只存的速度要到离开战斗回地图这一刻才落到实处。
## 画面档不在这里：原生 `ParamRes.menu_choice_4_bits` 只有 `Param_setupGET/SET/INIT` 读写，没有任何
## 绘制路径即时消费（`wiki\battle\battle-sysmenu.md` 第 9 节），本工程只在启动与设置写盘时换纹理过滤。
func _apply_current_settings() -> void:
	Engine.time_scale = _launch_time_scale * _runtime.speed_scale()
	_audio.apply_settings(self, _runtime.settings)


## 战斗结束回到野外画布：`completed`（胜利／败北）与 `abandoned`（逃跑／放弃）都走这里。
## 战斗内改速度只存不立即生效（原生行0 的 `CANVAS_GAME` 分支），到这一刻才落到实处；
## 败北与系统菜单「是」回标题那两条由 `_return_to_title` 复位倍速，那个时间点 `_field` 已经没了。
func _battle_finished(_outcome: Dictionary) -> void:
	if _field == null:
		return
	_apply_current_settings()


## 设置项改值当场生效的唯一入口：Prime 设置页的效果走 `_apply_effects`，战斗内系统菜单
## （`battle_ui/sys_menu.gd` 的 `_adjust_setting` → `battle_view.setting_changed`）转到这里，
## 两边共用 `_setting_effects` 与 `_apply_setting_effect`。写盘不在这里
## （原生 `Param_setupSAVE()` 只在 CLR 调）。
func apply_setting_change(settings: Dictionary, setting_key: String, previous_value: int) -> void:
	# 启动层每帧都会按自己那份 `_runtime.settings` 重放音量，所以改值同时把它同步过来，
	# 否则离开战斗后（回标题或回地图）会被旧值改回去。
	_runtime.set_settings(settings)
	for effect: Dictionary in _setting_effects(settings, setting_key, previous_value):
		_apply_setting_effect(effect, settings)


## 战斗视图由野外运行时自己实例化（`FieldRuntime.begin_battle` 的 `add_child`），启动层在它进入场景树
## 时接上设置项即时生效：音频所有者与总线音量都只在启动层这一份。速度在战斗内只存（原生一致），
## 所以两个战斗结局也要接一次，回地图时按新值重设倍速。
func _on_field_child_added(child: Node) -> void:
	if child.scene_file_path != BATTLE_SCENE_PATH:
		return
	child.connect("setting_changed", apply_setting_change)
	child.connect("completed", _battle_finished)
	child.connect("abandoned", _battle_finished)


## HTTP 客户端只报告活动状态；提示正文与全局 UI 的配对归宿主，传输层不依赖界面。
func _on_network_busy_changed(active: bool) -> void:
	_network_transport_busy = active
	if active:
		if _network_busy_task == 0:
			_network_timeout_message = ""
			_runtime.key_up()
			_network_busy_task = BusyOverlay.begin_task(
				AssetCatalog.text_message(Msg.SOURCE, Msg.Id.NETWORK_CONNECTING))
	elif _network_busy_task != 0:
		if _network_transition_waiting:
			return
		if not _network_timeout_message.is_empty():
			_network_timeout_task = _network_busy_task
		BusyOverlay.end_task(_network_busy_task, _network_timeout_message)
		_network_busy_task = 0
		_network_timeout_message = ""


func _on_network_timeout_confirmed(task: int) -> void:
	if task != _network_timeout_task:
		return
	_network_timeout_task = 0
	if _runtime.scene == PrimeTitleRuntime.NETWORK and _runtime.network_detail:
		_runtime.network_runtime.dismiss_result(_runtime)
		if _prime_view_configured:
			_present_state(_runtime._paint(0.0))


func _begin_local_service_action(action: Dictionary) -> void:
	_pending_local_action = action.duplicate(true)
	_local_service_auth_retried = false
	_mail_service_id = ""
	_mail_recovering = false
	_mail_request_inflight = false
	_mail_auth_retried = false
	_market_service_id = ""
	_market_recovering = false
	_market_auth_retried = false
	_island_box_recovering = false
	_island_box_auth_retried = false
	_battle_recovering = false
	_battle_auth_retried = false
	_battle_request_inflight = false
	_battle_starting = false
	_battle_live_report = false
	if action.has("slot") and str(action.get("action", "")) != "network-time":
		var blocked := _market_slot_error(int(action.slot))
		if not blocked.is_empty():
			_finish_local_service_error("local_save_blocked", blocked)
			return
	if not _local_service_configuration_error.is_empty():
		_finish_local_service_error("invalid_service_configuration",
			_local_service_configuration_error)
		return
	if action.get("action") == "battle-challenge":
		var saved: Dictionary = _save_store.load_slot(int(action.get("slot", -1)))
		var progress: Variant = saved.get("progress")
		if progress is Dictionary and progress.has(BattleChallenge.KEY):
			if _handle_existing_challenge(action, progress):
				return
	if action.get("action") == "network-time":
		var slot := int(action.get("slot", -1))
		var saved: Dictionary = _save_store.load_slot(slot)
		if saved.get("status") == "error":
			_finish_local_service_error("local_save_error",
				"无法读取存档：%s" % error_string(int(saved.get("error", ERR_FILE_CANT_READ))))
			return
		var progress: Variant = saved.get("progress")
		if saved.get("status") == "ready" and progress is Dictionary:
			var discarded := _discard_legacy_if_needed(slot, progress)
			if not discarded.ok:
				_finish_local_service_error("local_save_error", discarded.error)
				return
			progress = discarded.progress
		if progress is Dictionary and progress.has(MailTransaction.KEY):
			_mail_recovering = true
			_pending_local_action = {"action": progress[MailTransaction.KEY].action, "slot": action.slot}
			_local_service_client.request_json("mail-service-health", HTTPClient.METHOD_GET, "/health")
			return
		if progress is Dictionary and progress.has(BattleTransaction.KEY):
			_battle_recovering = true
			_pending_local_action = {"action": "battle-recovery", "slot": action.slot}
			_local_service_client.request_json("battle-service-health", HTTPClient.METHOD_GET, "/health")
			return
		if progress is Dictionary and progress.has(IslandBoxTransaction.KEY):
			_island_box_recovering = true
			_pending_local_action = {"action": "island-box-transaction", "slot": action.slot}
			_local_service_client.request_json("island-box-health", HTTPClient.METHOD_GET, "/health")
			return
		if progress is Dictionary and progress.has(IslandProgressTransaction.KEY):
			_island_progress_recovering = true
			_pending_local_action = {"action": "island-progress", "slot": action.slot}
			_local_service_client.request_json("island-progress-health", HTTPClient.METHOD_GET, "/health")
			return
		if progress is Dictionary and progress.has(MarketTransaction.KEY):
			var pending: Dictionary = progress[MarketTransaction.KEY]
			_market_recovering = true
			_pending_local_action = {"action": pending.action, "slot": action.slot}
			_start_market_health()
			return
	if action.get("action") == "battle-start":
		_battle_recovering = true
		_battle_starting = true
		_local_service_client.request_json("battle-service-health", HTTPClient.METHOD_GET, "/health")
		return
	if str(action.get("action", "")) in MarketTransaction.ACTIONS:
		_start_market_health()
		return
	if str(action.get("action", "")) in MailTransaction.ACTIONS:
		_local_service_client.request_json("mail-service-health", HTTPClient.METHOD_GET, "/health")
		return
	# 不探 /health、也不尝试拉起服务：直接发请求，连不上就由客户端的看门狗回错误。
	_begin_local_service_auth()


func _has_legacy_network_state(progress: Dictionary) -> bool:
	return progress.has(MarketTransaction.KEY) or progress.has(MailTransaction.KEY) or \
		progress.has(IslandBoxTransaction.KEY) or progress.has(BattleTransaction.KEY) or \
		progress.has(BattleChallenge.KEY) or progress.has(IslandProgressTransaction.KEY)


func _discard_legacy_if_needed(slot: int, progress: Dictionary) -> Dictionary:
	if not progress.has("networkIdentities") and \
			(progress.has("networkId") or not _has_legacy_network_state(progress)):
		return {"ok": true, "progress": progress}
	var discarded := _discard_legacy_network_state(slot, progress)
	if discarded.ok and _has_legacy_network_state(progress):
		_runtime.set_warning(1, "旧账户及未确认联网记录已放弃；旧服务上的操作可能已经执行。")
	return discarded


## 旧账户不再接入：仅还原本地预留，未知的服务端结果不当作失败回执。
func _discard_legacy_network_state(slot: int, progress: Dictionary) -> Dictionary:
	var next := progress.duplicate(true)
	if next.has(MarketTransaction.KEY):
		var abandoned := MarketTransactionRuntime.abandon(next)
		if not abandoned.ok:
			return abandoned
		next = abandoned.progress
	for key: String in [MailTransaction.KEY, IslandBoxTransaction.KEY,
			BattleTransaction.KEY, BattleChallenge.KEY, "networkIdentities"]:
		next.erase(key)
	if not Story.validate_progress(next, slot):
		return {"ok": false, "error": "无法放弃旧账户的联网记录：存档无效。"}
	var error: int = _save_store.save(slot, next)
	if error != OK:
		return {"ok": false, "error": "无法保存旧账户的处理结果：%s。" % error_string(error)}
	if slot >= 0 and slot < _slot_progress.size():
		_slot_progress[slot] = next
	return {"ok": true, "progress": next}


func _start_market_health() -> void:
	_local_service_client.request_json("market-service-health", HTTPClient.METHOD_GET, "/health")


func _market_fail(message: String) -> void:
	_market_request_inflight = false
	if _market_recovering:
		var slot := int(_pending_local_action.get("slot", -1))
		_market_recovering = false
		_pending_local_action = {"action": "network-time", "slot": slot}
		_on_local_service_response("network-time", 0, {"error": "market_recovery", "message": message})
		return
	var operation := str(_pending_local_action.get("action", "market"))
	_on_local_service_response(operation, 0, {"error": "market_transaction", "message": message})


func _finish_local_service_error(code: String, message: String) -> void:
	if _island_progress_live or _island_progress_recovering:
		_island_progress_fail(message)
		return
	if _market_recovering:
		_market_fail(message)
		return
	if _mail_recovering:
		_mail_fail(message)
		return
	if _battle_recovering:
		_battle_recovery_fail(message)
		return
	if _island_box_recovering or _island_box_live:
		_island_box_fail(message)
		return
	var action := str(_pending_local_action.get("action", "local-service"))
	if action == "island-random":
		action = "island-random-list"
	_on_local_service_response(action, 0, {
		"error": code, "message": message,
	})


func _handle_existing_challenge(action: Dictionary, progress: Dictionary) -> bool:
	var challenge: Variant = progress[BattleChallenge.KEY]
	var now := int(Time.get_unix_time_from_system()) + _runtime.network_server_time_delta_seconds
	if BattleChallenge.valid(challenge) and challenge.has("reward") and \
			(not challenge.reward.claimed or \
				Story.island_day(challenge.completed_at) == Story.island_day(now)):
		_pending_local_action.clear()
		_runtime.network_request_pending = false
		_finish_challenge_reward(int(action.slot), true)
		return true
	if BattleChallenge.valid(challenge) and challenge.completed_at > 0 and \
			Story.island_day(challenge.completed_at) == Story.island_day(now):
		var message := "今天已经完成挑战赛。"
		if not challenge.has("reward"):
			message += "旧记录未保存奖励明细，无法核实此前的发放结果。"
		_finish_local_service_error("challenge_completed", message)
		return true
	return false


func _battle_recovery_fail(message: String) -> void:
	var slot := int(_pending_local_action.get("slot", -1))
	_battle_recovering = false
	_battle_request_inflight = false
	var operation := "network-time"
	if _battle_starting or _battle_live_report:
		operation = "battle-start"
	_battle_starting = false
	_battle_live_report = false
	_pending_local_action = {"action": operation, "slot": slot}
	_on_local_service_response(operation, 0, {"error": "battle_recovery", "message": message})


## 使用所选存档的 ID 连接；切换 ID 或服务时不能复用旧令牌。
func _begin_local_service_auth() -> void:
	var slot := int(_pending_local_action.get("slot", -1))
	var id_result := _ensure_save_network_id(slot)
	if not id_result.ok:
		_finish_local_service_error("local_save_error", id_result.error)
		return
	_local_service_id = id_result.id
	if slot == _local_service_slot and _authenticated_id == _local_service_id and \
			_authenticated_service == _local_service_client.base_url and \
			not _local_service_client.token.is_empty():
		_send_local_service_action()
		return
	_local_service_client.token = ""
	_authenticated_id = ""
	_authenticated_service = ""
	_local_service_slot = slot
	_local_service_client.connect_save_id(_local_service_id)


func _ensure_save_network_id(slot: int) -> Dictionary:
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") != "ready":
		return {"ok": false, "error": "无法读取联网存档。"}
	var progress: Dictionary = saved.progress
	if progress.has("networkId"):
		if not progress.networkId is String or not IslandId.is_valid(progress.networkId):
			return {"ok": false, "error": "存档编号无效，未创建新编号。"}
		return {"ok": true, "id": progress.networkId}
	if _has_legacy_network_state(progress):
		return {"ok": false, "error": "存档有未完成的联网记录，无法生成新编号。"}
	if _field != null and _field_slot == slot:
		return {"ok": false, "error": "存档正在使用，无法生成编号。"}
	progress["networkId"] = Story.generate_network_id()
	var error: int = _save_store.save(slot, progress)
	if error != OK:
		return {"ok": false, "error": "无法保存存档编号：%s。" % error_string(error)}
	if slot >= 0 and slot < _slot_progress.size():
		_slot_progress[slot] = progress
	return {"ok": true, "id": progress.networkId}


func _selected_save_id_matches(slot: int) -> bool:
	var saved: Dictionary = _save_store.load_slot(slot)
	return saved.get("status") == "ready" and \
			saved.progress.get("networkId") == _local_service_id


func _send_local_service_action() -> void:
	if _pending_local_action.is_empty():
		return
	var action := str(_pending_local_action.get("action", "profile"))
	var slot := int(_pending_local_action.get("slot", 0))
	match action:
		"network-time":
			_local_service_client.request_json("network-time", HTTPClient.METHOD_GET, "/time")
		"profile":
			_local_service_client.request_json("profile", HTTPClient.METHOD_GET, "/profile")
		"upload-save":
			var saved: Dictionary = _save_store.load_slot(slot)
			if saved.get("status") == "error":
				_on_local_service_response("upload-save", 0, {
					"error": "local_save_error",
					"message": "本地存档无法读取：%s" % error_string(int(saved.get("error", ERR_FILE_CANT_READ))),
				})
			else:
				_local_service_client.upload_save(slot, saved.get("progress", {}))
		"download-save":
			_local_service_client.download_save(slot)
		"mail":
			_local_service_client.request_json("mail", HTTPClient.METHOD_GET, "/mail")
		"mail-list":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET, "/mailbox")
		"mail-present":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET, "/mailbox/present")
		"mail-send", "mail-claim", "mail-delete":
			_send_mail_transaction()
		"battle-records":
			_register_battle_team(slot)
		"battle-recovery", "battle-start":
			_send_battle_recovery()
		"battle-ranking":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET, "/ranking")
		"battle-friend-add":
			_local_service_client.request_json(action, HTTPClient.METHOD_POST,
				"/friends", {"username": str(_pending_local_action.get("username", ""))})
		"battle-friend-delete":
			_local_service_client.request_json(action, HTTPClient.METHOD_DELETE,
				"/friends/" + str(_pending_local_action.get("username", "")).uri_encode())
		"battle-quick", "battle-ranked", "battle-friendly", "battle-challenge":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET,
				"/battles/opponents?mode=" + action.trim_prefix("battle-"))
		"battle-target":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET,
				"/battles/teams/" + str(_pending_local_action.get("username", "")).uri_encode())
		"battle-log":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET, "/battles/records")
		"market":
			_local_service_client.request_json("market", HTTPClient.METHOD_GET, "/market")
		"market-prices":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET,
				"/market/prices?attr=%d" % int(_pending_local_action.get("attr", 1)))
		"market-list":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET, "/market?%s" %
				_market_query())
		"market-mine":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET, "/market/mine?%s" %
				_market_query())
		"market-create", "market-buy", "market-cancel", "market-collect":
			_send_market_transaction()
		"island-box-transaction":
			_send_island_box_transaction()
		"island-progress":
			_send_island_progress()
		"island-random":
			_local_service_client.request_json("island-random-list", HTTPClient.METHOD_GET,
				"/islands")
		"island-favorites":
			_local_service_client.request_json("island-favorites", HTTPClient.METHOD_GET,
				"/island/favorites")
		"island-logs":
			_local_service_client.request_json("island-logs", HTTPClient.METHOD_GET,
				"/island/logs")
		"island-entry":
			_send_island_entry(slot)
		"cash":
			_local_service_client.request_json("cash", HTTPClient.METHOD_GET, "/cash")
		"detail-action":
			_send_local_service_detail_action(_pending_local_action.get("detail", {}))
		_:
			_on_local_service_response(action, 0, {
				"error": "unsupported_action", "message": "此本地服务操作尚未接入。",
			})


func _send_local_service_detail_action(detail: Dictionary) -> void:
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
			_on_local_service_response("detail-action", 0, {
				"error": "unsupported_action", "message": "此本地服务操作尚未接入。",
			})
			return
	_local_service_client.request_json(operation, method, path, body)


## 原版进入战斗区域前上传出战三格；这里先保存原始存档记录，战斗初始化另负责恢复能力值。
func _register_battle_team(slot: int) -> void:
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") != "ready":
		_finish_local_service_error("local_save_error", "无法读取出战队伍的存档。")
		return
	var team := SaveData.party_monsters(saved.progress)
	_local_service_client.request_json("battle-team-register", HTTPClient.METHOD_PUT,
		"/battles/team", {"team": team})


func _on_local_service_response(operation: String, status: int, payload: Variant) -> void:
	if operation == "island-progress-health":
		if not _island_progress_live and not _island_progress_recovering:
			return
		var saved: Dictionary = _save_store.load_slot(int(_pending_local_action.get("slot", -1)))
		var progress: Variant = saved.get("progress")
		if status != 200 or not payload is Dictionary or \
				payload.get("island_progress_transactions") != true or \
				saved.get("status") != "ready" or not progress is Dictionary or \
				not IslandProgressTransaction.valid(progress.get(IslandProgressTransaction.KEY)) or \
				payload.get("service_id") != progress[IslandProgressTransaction.KEY].service_id:
			_island_progress_fail("无法确认未知岛结算所属服务；待结算记录已保留。")
			return
		_begin_local_service_auth()
		return
	if operation == "island-progress":
		if not _island_progress_inflight:
			return
		_island_progress_inflight = false
		if status == 401 and not _local_service_auth_retried:
			_local_service_auth_retried = true
			_local_service_client.token = ""
			_begin_local_service_auth()
			return
		var slot := int(_pending_local_action.get("slot", -1))
		var saved: Dictionary = _save_store.load_slot(slot)
		var progress: Variant = saved.get("progress")
		if saved.get("status") != "ready" or not progress is Dictionary or \
				not IslandProgressTransaction.receipt_matches(
					progress.get(IslandProgressTransaction.KEY, {}), status, payload):
			var detail := _island_receipt_detail(payload)
			_island_progress_fail("未知岛结算回执无法确认：%s；待结算记录已保留。" % detail)
			return
		var points := int(payload.result.standard_points)
		progress.parameter["standardProgressPoints"] = points
		progress.erase(IslandProgressTransaction.KEY)
		var error: int = _save_store.save(slot, progress)
		if error != OK:
			_island_progress_fail("未知岛结算已确认，但存档写入失败：%s。" % error_string(error))
			return
		if slot >= 0 and slot < _slot_progress.size():
			_slot_progress[slot] = progress
		if _island_progress_live:
			_island_progress_live = false
			_pending_local_action.clear()
			_field.finish_island_progress(points)
			_field.set_island_box_pending(false)
			return
		_island_progress_recovering = false
		_pending_local_action = {"action": "network-time", "slot": slot}
		_send_local_service_action()
		return
	if operation == "battle-create-team":
		if not _battle_request_inflight:
			return
		_battle_request_inflight = false
		if status == 401 and payload is Dictionary and payload.get("error") == "unauthorized" and \
				not _battle_auth_retried:
			_battle_auth_retried = true
			_local_service_client.token = ""
			_begin_local_service_auth()
			return
		if status != 200 or not payload is Dictionary or payload.get("registered") != true:
			_battle_recovery_fail("出战队伍登记失败；对局日志已保留，可重新连接后恢复。")
			return
		_send_battle_create()
		return
	if operation == "battle-team-register":
		if _pending_local_action.get("action") != "battle-records":
			return
		if status == 200 and payload is Dictionary and payload.get("registered") == true:
			_local_service_client.request_json("battle-records", HTTPClient.METHOD_GET,
				"/battles/records")
			return
		if status == 200:
			status = 0
			payload = {"error": "invalid_response", "message": "出战队伍登记响应无效。"}
		operation = "battle-records"
	# 先保留传输层的超时原因，再让原有失败分支完成事务／页面收尾；不能把不确定交易当作失败回滚。
	if payload is Dictionary and payload.get("error") == "request_timeout":
		_network_timeout_message = str(payload.get("message", "网络请求超时。"))
	if operation == "mail-service-health":
		if status != 200 or not payload is Dictionary or payload.get("mail_transactions") != true or \
				not MarketTransaction._hex(payload.get("service_id"), 32):
			_mail_fail("无法确认支持事务恢复的邮箱服务，未发送交易。")
			return
		_mail_service_id = payload.service_id
		var paid_required := int(_pending_local_action.get("price", 0)) > 0
		if _mail_recovering:
			var saved: Dictionary = _save_store.load_slot(int(_pending_local_action.get("slot", -1)))
			var progress: Variant = saved.get("progress")
			if saved.get("status") != "ready" or not progress is Dictionary or \
					not MailTransaction.valid(progress.get(MailTransaction.KEY)) or \
					progress[MailTransaction.KEY].service_id != _mail_service_id:
				_mail_fail("邮箱事务所属服务不匹配，存档未更改。")
				return
			var body: Variant = JSON.parse_string(progress[MailTransaction.KEY].body_json)
			paid_required = body is Dictionary and int(body.get("price", 0)) > 0
		if paid_required and payload.get("mail_paid_gifts") != true:
			_mail_fail("服务不支持要求付款的邮件交易，未发送请求。")
			return
		_begin_local_service_auth()
		return
	if _mail_request_inflight and operation == str(_pending_local_action.get("action", "")):
		_mail_request_inflight = false
		if status == 401 and payload is Dictionary and payload.get("error") == "unauthorized" and \
				not _mail_auth_retried:
			_mail_auth_retried = true
			_local_service_client.token = ""
			_begin_local_service_auth()
			return
		var slot := int(_pending_local_action.get("slot", -1))
		var saved: Dictionary = _save_store.load_slot(slot)
		if saved.get("status") != "ready":
			_mail_fail("无法读取邮箱事务，请重新进入网络页恢复。")
			return
		var claim_resources: Object = null
		var pending_mail: Variant = saved.progress.get(MailTransaction.KEY)
		if _mail_claim_needs_resources(status, pending_mail):
			claim_resources = WorldResources.new()
			if not claim_resources.initialize(AssetCatalog, event_scripts):
				_mail_fail("无法读取邮件附件所需的游戏资源。")
				return
		var settled := MailTransactionRuntime.settle(saved.progress, status, payload, claim_resources)
		if not settled.ok:
			_mail_fail(str(settled.error) + " 请重新进入网络页恢复。")
			return
		var save_error: int = _save_store.save(slot, settled.progress)
		if save_error != OK:
			_mail_fail("邮箱回执已确认，但存档写入失败：%s；请重新连接恢复。" % error_string(save_error))
			return
		if slot >= 0 and slot < _slot_progress.size():
			_slot_progress[slot] = settled.progress
		RewardGrant.present_effects(settled.gain_effects)
		payload = settled.result
		if _mail_recovering:
			_mail_recovering = false
			_pending_local_action = {"action": "network-time", "slot": slot}
			if status >= 400:
				_runtime.set_warning(1, "邮箱事务已恢复：%s" % str(payload.get("message", "")))
			_send_local_service_action()
			return
	if operation == "battle-service-health":
		if not _battle_recovering:
			return
		var saved: Dictionary = _save_store.load_slot(int(_pending_local_action.get("slot", -1)))
		var progress: Variant = saved.get("progress")
		if status != 200 or not payload is Dictionary or payload.get("battle_encounters") != true or \
				not MarketTransaction._hex(payload.get("service_id"), 32) or \
				saved.get("status") != "ready" or not progress is Dictionary:
			_battle_recovery_fail("无法确认对局所属的本地服务，存档未更改。")
			return
		if not _battle_starting and (not BattleTransaction.valid(progress.get(BattleTransaction.KEY)) or \
				progress[BattleTransaction.KEY].service_id != payload.service_id):
			_battle_recovery_fail("对局所属的本地服务不匹配，存档未更改。")
			return
		_battle_service_id = payload.service_id
		var pending: Variant = progress.get(BattleTransaction.KEY)
		if _pending_local_action.get("mode") == "challenge" or \
				(BattleTransaction.valid(pending) and pending.mode == "challenge"):
			_local_service_client.request_json("battle-service-time", HTTPClient.METHOD_GET, "/time")
			return
		_begin_local_service_auth()
		return
	if operation == "battle-service-time":
		if not _battle_recovering:
			return
		var timestamp: Variant = null
		if payload is Dictionary:
			timestamp = payload.get("server_time")
		if status != 200 or not (timestamp is int or timestamp is float) or \
				not is_finite(float(timestamp)) or timestamp != int(timestamp) or \
				timestamp <= 0 or timestamp > 2147483647:
			_battle_recovery_fail("无法确认服务器时间，挑战赛进度未更改。")
			return
		_runtime.network_server_time_delta_seconds = int(timestamp) - int(Time.get_unix_time_from_system())
		_begin_local_service_auth()
		return
	if operation == "battle-recovery":
		if not _battle_request_inflight:
			return
		_battle_request_inflight = false
		if status == 401 and payload is Dictionary and payload.get("error") == "unauthorized" and \
				not _battle_auth_retried:
			_battle_auth_retried = true
			_local_service_client.token = ""
			_begin_local_service_auth()
			return
		var slot := int(_pending_local_action.get("slot", -1))
		var saved: Dictionary = _save_store.load_slot(slot)
		if saved.get("status") != "ready":
			_battle_recovery_fail("无法读取待确认的对局。")
			return
		var pending: Variant = saved.progress.get(BattleTransaction.KEY)
		if not BattleTransaction.valid(pending):
			_battle_recovery_fail("对局日志无效。")
			return
		if pending.phase == "active":
			if not BattleTransactionRuntime.matches_active(saved.progress, status, payload):
				_battle_recovery_fail("服务器对局快照不匹配，存档未更改。")
				return
			_open_network_battle(slot)
			return
		var confirmed: Dictionary
		if pending.phase == "create":
			confirmed = BattleTransactionRuntime.activate(saved.progress, status, payload)
		else:
			confirmed = BattleTransactionRuntime.acknowledge(saved.progress, status, payload)
		if not confirmed.ok:
			_battle_recovery_fail(str(confirmed.error))
			return
		var save_error: int = _save_store.save(slot, confirmed.progress)
		if save_error != OK:
			_battle_recovery_fail("对局回执已确认，但存档写入失败：%s。" % error_string(save_error))
			return
		if slot >= 0 and slot < _slot_progress.size():
			_slot_progress[slot] = confirmed.progress
		if pending.phase == "create":
			_open_network_battle(slot)
			return
		_battle_recovering = false
		if _battle_live_report:
			_battle_live_report = false
			# 联网战果确认后刷新战绩并返回开战前页面；不走单机回标题的出口（Game_out）。
			_pending_local_action = {"action": "battle-records", "slot": slot}
			_local_service_client.request_json("battle-records", HTTPClient.METHOD_GET, "/battles/records")
			return
		_pending_local_action = {"action": "network-time", "slot": slot}
		_send_local_service_action()
		return
	if operation == "island-box-health":
		if not _island_box_recovering:
			return
		var saved: Dictionary = _save_store.load_slot(int(_pending_local_action.get("slot", -1)))
		var progress: Variant = saved.get("progress")
		if status != 200 or not payload is Dictionary or payload.get("island_box_transactions") != true or \
				not IslandBoxTransaction._hex(payload.get("service_id"), 32) or \
				saved.get("status") != "ready" or not progress is Dictionary:
			_island_box_fail("无法确认宝箱事务所属的本地服务，存档未更改。")
			return
		if not IslandBoxTransaction.valid(
				progress.get(IslandBoxTransaction.KEY)) or \
				progress[IslandBoxTransaction.KEY].service_id != payload.service_id:
			_island_box_fail("宝箱事务所属的本地服务不匹配。")
			return
		_island_box_service_id = payload.service_id
		_begin_local_service_auth()
		return
	if operation == "island-box-transaction":
		if not _island_box_inflight:
			return
		_island_box_inflight = false
		if status == 401 and payload is Dictionary and payload.get("error") == "unauthorized" and \
				not _island_box_auth_retried:
			_island_box_auth_retried = true
			_local_service_client.token = ""
			_begin_local_service_auth()
			return
		var slot := int(_pending_local_action.get("slot", -1))
		var saved: Dictionary = _save_store.load_slot(slot)
		if saved.get("status") != "ready":
			_island_box_fail("无法读取待确认的宝箱事务。")
			return
		var pending: Dictionary = saved.progress.get(IslandBoxTransaction.KEY, {})
		var box_resources: Object = null
		if status == 200 and pending.get("deferred_grant", false):
			box_resources = WorldResources.new()
			if not box_resources.initialize(AssetCatalog, event_scripts):
				_island_box_fail("无法读取宝箱奖励所需的游戏资源。")
				return
		var settled := IslandBoxRuntime.settle(saved.progress, status, payload, box_resources)
		if not settled.ok:
			_island_box_fail(str(settled.error))
			return
		var save_error: int = _save_store.save(slot, settled.progress)
		if save_error != OK:
			_island_box_fail("宝箱回执已确认，但存档写入失败：%s。" % error_string(save_error))
			return
		if slot >= 0 and slot < _slot_progress.size():
			_slot_progress[slot] = settled.progress
		if _island_box_live:
			_island_box_live = false
			_island_box_journal_saved = false
			_pending_local_action.clear()
			if status == 200 and not _field.finish_island_box(
					_island_box_map, _island_box_tile, pending.item, pending.added):
				_return_to_title()
				_runtime.set_warning(1, "宝箱奖励已保存，但野外状态不一致；已返回标题。")
				return
			if status >= 400:
				_return_to_title()
				_runtime.set_warning(1, "宝箱未领取：%s。请重新进入未知岛。" %
					str(settled.result.get("message", "")))
				return
			_field.set_island_box_pending(false)
			return
		RewardGrant.present_effects(settled.gain_effects)
		_island_box_recovering = false
		_pending_local_action = {"action": "network-time", "slot": slot}
		if status >= 400:
			_runtime.set_warning(1, "宝箱事务已恢复：%s" % str(settled.result.get("message", "")))
		_send_local_service_action()
		return
	if operation in MarketTransaction.ACTIONS and not _market_request_inflight and \
			operation != str(_pending_local_action.get("action", "")):
		return
	if operation == "market-service-health":
		if status != 200 or not payload is Dictionary or payload.get("market_transactions") != true or \
				not MarketTransaction._hex(payload.get("service_id"), 32):
			_market_fail("无法确认支持事务恢复的本地服务，未发送市场交易。")
			return
		_market_service_id = payload.service_id
		if _market_recovering:
			var saved: Dictionary = _save_store.load_slot(int(_pending_local_action.get("slot", -1)))
			var progress: Variant = saved.get("progress")
			if saved.get("status") != "ready" or not progress is Dictionary or \
					not MarketTransaction.valid(progress.get(MarketTransaction.KEY)) or \
					progress[MarketTransaction.KEY].service_id != _market_service_id:
				_market_fail("本地服务与待恢复交易不匹配，存档未更改。")
				return
		_begin_local_service_auth()
		return
	if _market_request_inflight and operation == str(_pending_local_action.get("action", "")):
		_market_request_inflight = false
		if status == 401 and payload is Dictionary and payload.get("error") == "unauthorized" and \
				not _market_auth_retried:
			_market_auth_retried = true
			_local_service_client.token = ""
			_begin_local_service_auth()
			return
		var slot := int(_pending_local_action.get("slot", -1))
		var saved: Dictionary = _save_store.load_slot(slot)
		if saved.get("status") != "ready":
			_market_fail("无法读取待确认交易；请重新进入网络页恢复。")
			return
		var settled := MarketTransactionRuntime.settle(saved.progress, status, payload)
		if not settled.ok:
			_market_fail(str(settled.error) + " 请重新进入网络页恢复。")
			return
		var save_error: int = _save_store.save(slot, settled.progress)
		if save_error != OK:
			_market_fail("市场回执已确认，但存档写入失败：%s；请重新进入网络页恢复。" %
				error_string(save_error))
			return
		if slot >= 0 and slot < _slot_progress.size():
			_slot_progress[slot] = settled.progress
		payload = settled.result
		RewardGrant.present_effects(settled.gain_effects)
		if _market_recovering:
			_market_recovering = false
			_pending_local_action = {"action": "network-time", "slot": slot}
			if status >= 400:
				_runtime.set_warning(1, "市场交易已恢复：%s" % str(payload.get("message", "")))
			_send_local_service_action()
			return
	if operation != "save-id" and status == 401 and payload is Dictionary and \
			payload.get("error") == "unauthorized" and not _pending_local_action.is_empty() and \
			not _local_service_auth_retried:
		_local_service_auth_retried = true
		_local_service_client.token = ""
		_begin_local_service_auth()
		return
	if operation == "save-id":
		if status >= 200 and status < 300 and payload is Dictionary and \
				payload.get("token") is String:
			if not payload.get("user") is Dictionary or \
					payload.user.get("island_id") != _local_service_id:
				_finish_local_service_error("identity_mismatch",
					"服务器账户编号与存档不一致；联网操作未执行。")
				return
			_local_service_client.token = payload.token
			_authenticated_id = _local_service_id
			_authenticated_service = _local_service_client.base_url
			_send_local_service_action()
			return
		if _island_progress_recovering or _island_progress_live:
			_island_progress_fail("未知岛结算账户认证失败；待结算记录已保留。")
			return
		if _island_box_recovering or _island_box_live:
			_island_box_fail("宝箱事务账户认证失败，未创建新账户。")
			return
		if _battle_recovering:
			_battle_recovery_fail("对局原账户登录失败，未创建新账户。")
			return
		if _mail_recovering or (_mail_auth_retried and \
				str(_pending_local_action.get("action", "")) in MailTransaction.ACTIONS):
			_mail_fail("邮箱事务原账户登录失败，未创建新账户。")
			return
		operation = str(_pending_local_action.get("action", "local-account"))
	elif operation == "download-save" and status >= 200 and status < 300:
		var cloud_save: Variant = null
		if payload is Dictionary:
			cloud_save = payload.get("save")
		var save_data: Variant = null
		if cloud_save is Dictionary:
			save_data = cloud_save.get("data")
		var slot := int(_pending_local_action.get("slot", -1))
		save_data = Story.normalize_integer_types(save_data)
		var blocked := _market_slot_error(slot)
		if not blocked.is_empty():
			status = 409
			payload = {"error": "local_save_blocked", "message": blocked}
		elif not _selected_save_id_matches(slot):
			status = 409
			payload = {"error": "local_save_changed", "message": "联网期间所选存档已更换；本地存档未更改。"}
		elif not save_data is Dictionary:
			status = 422
			payload = {"error": "invalid_save", "message": "服务器存档格式无效；本地存档未更改。"}
		else:
			save_data["networkId"] = _local_service_id
		if status >= 200 and status < 300 and (not Story.validate_progress(save_data, slot) or \
				save_data.has(MarketTransaction.KEY) or save_data.has(IslandBoxTransaction.KEY) or \
				save_data.has(BattleTransaction.KEY) or save_data.has(MailTransaction.KEY) or \
				save_data.has(IslandProgressTransaction.KEY)):
			status = 422
			payload = {"error": "invalid_save", "message": "服务器存档格式无效；本地存档未更改。"}
		elif status >= 200 and status < 300:
			save_data.erase("networkIdentities")
			var save_error: int = _save_store.save(slot, save_data)
			if save_error != OK:
				status = 500
				payload = {"error": "local_save_error",
					"message": "下载成功，但写入本地存档失败：%s" % error_string(save_error)}
			else:
				_refresh_slots()
				payload = {"slot": slot, "downloaded": true}
	var response_slot := int(_pending_local_action.get("slot", -1))
	if operation == "island-entry" and status == 200:
		var value: Variant = null
		if payload is Dictionary:
			value = payload.get("standard_points")
		var saved: Dictionary = _save_store.load_slot(response_slot)
		if not (value is int or value is float) or not is_finite(float(value)) or \
				float(value) != float(int(value)) or value < 0 or value > IslandProgressTransaction.MAX_POINTS or \
				saved.get("status") != "ready" or not _selected_save_id_matches(response_slot):
			status = 422
			payload = {"error": "invalid_island_progress", "message": "服务器未知岛进度无效，未更新存档。"}
		else:
			saved.progress.parameter["standardProgressPoints"] = int(value)
			var error: int = _save_store.save(response_slot, saved.progress)
			if error != OK:
				status = 500
				payload = {"error": "local_save_error", "message": "未知岛进度保存失败：%s" % error_string(error)}
			elif response_slot >= 0 and response_slot < _slot_progress.size():
				_slot_progress[response_slot] = saved.progress
	_pending_local_action.clear()
	if _runtime.scene == PrimeTitleRuntime.NETWORK and _runtime.network_request_pending:
		_runtime.complete_network_request(operation, int(status), payload)
		if operation == "battle-records" and status == 200 and not _runtime.network_detail:
			_configure_challenge_after_records(response_slot)
		elif operation == "network-time" and status == 200 and not _runtime.network_detail:
			_finish_challenge_reward(response_slot)
		_apply_island_results()
		_apply_market_results()
		# 失败或空结果没有目标页时，重新展开发起请求的页面。
		if not _runtime.network_request_pending and _runtime.window_state == PrimeLayout.WINDOW_PHASE.CLOSED:
			_runtime.window_state = PrimeLayout.WINDOW_PHASE.BAR_FADED
		if _network_busy_task != 0 and _runtime.network_runtime.transition_pending():
			_network_transition_waiting = true
		# 回包产生的后续请求须在 HTTP 客户端更新忙碌状态前启动，避免等待窗闪收。
		var effects := _runtime.take_pending_effects()
		if not effects.is_empty():
			_apply_effects(effects)
		var paint := _runtime._paint(0.0)
		_present_state(paint)


## 奖励与领取标记同一笔写盘；失败保留原奖项，不重抽、不丢弃，也不提前显示已获得。
static func _island_receipt_detail(payload: Variant) -> String:
	if not payload is Dictionary:
		return ""
	var result: Variant = payload.get("result")
	if result is Dictionary:
		return str(result.get("message", ""))
	return str(payload.get("message", ""))


static func _mail_claim_needs_resources(status: int, pending_mail: Variant) -> bool:
	if status != 200 or not pending_mail is Dictionary or not pending_mail.get("deferred_claim", false):
		return false
	var body: Variant = JSON.parse_string(str(pending_mail.get("body_json", "")))
	return body is Dictionary and body.get("gift") is Dictionary and body.gift.get("kind") != "money"


func _configure_challenge_after_records(response_slot: int) -> void:
	var saved: Dictionary = _save_store.load_slot(response_slot)
	var progress: Variant = saved.get("progress")
	var now := int(Time.get_unix_time_from_system()) + _runtime.network_server_time_delta_seconds
	if saved.get("status") != "ready" or not progress is Dictionary or \
			not _runtime.battle_zone_runtime.configure_challenge(progress, now):
		_runtime.set_warning(1, "无法读取挑战赛的今日完成状态。")
	elif BattleChallenge.reward_notice_pending(progress.get(BattleChallenge.KEY)):
		_finish_challenge_reward(response_slot)
	elif BattleChallenge.can_continue(progress.get(BattleChallenge.KEY), Story.island_day(now)):
		var zone := _runtime.battle_zone_runtime
		if zone.page == zone.Page.TARGET and zone.target_source == zone.Page.CHALLENGE:
			zone.prepare_next_challenge(_runtime)


func _finish_challenge_reward(slot: int, force_notice := false) -> void:
	if not force_notice and _runtime.warning_kind != 0:
		return
	var saved: Dictionary = _save_store.load_slot(slot)
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary:
		_runtime.set_warning(1, "无法读取挑战赛奖励存档。")
		return
	var challenge: Variant = progress.get(BattleChallenge.KEY)
	if not BattleChallenge.reward_notice_pending(challenge) and not force_notice:
		return
	if not BattleChallenge.valid(challenge) or not challenge.has("reward") or \
			progress.has(BattleTransaction.KEY):
		_runtime.set_warning(1, "挑战赛奖励无效或战果尚未确认。")
		return
	var reward: Dictionary = challenge.reward
	var label: String
	if ItemKind.kind_of(reward.item) == InventoryRules.Pseudo.MONEY:
		label = AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MONEY_LABEL)
	else:
		var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
		var record: ItemDefinition = null
		if catalog != null:
			record = catalog.item(reward.item)
		if record == null:
			_runtime.set_warning(1, "无法读取挑战赛奖励道具 %d。" % reward.item)
			return
		label = ""
		if not record.name_record.is_empty():
			var source := "common/item_basic.dat"
			if record.name_record.begins_with("item_skill."):
				source = "common/item_skill.dat"
			label = str(AssetCatalog.text_message(source, record.name_record))
	if label.is_empty():
		_runtime.set_warning(1, "挑战赛奖励缺少名称。")
		return
	if not reward.claimed:
		if ItemKind.kind_of(reward.item) == InventoryRules.Pseudo.MONEY and \
				Story.money_of(progress) > RewardGrant.MONEY_MAX - reward.count:
			_runtime.set_warning(1, "金币将超过上限；挑战赛奖励已保留，请消费金币后再领取。")
			return
		var resources := WorldResources.new()
		if not resources.initialize(AssetCatalog, event_scripts):
			_runtime.set_warning(1, "无法载入挑战赛奖励资源：" + resources.last_error)
			return
		var story := Story.new(resources, progress, StoryBattle)
		if not story._add_inventory_item(reward.item, reward.count, false):
			story.dispose()
			_runtime.set_warning(1, "挑战赛奖励%s：%d。\n未能入包，已保留；整理背包后再领取。" %
				[label, reward.count])
			return
		progress = story.progress.duplicate(true)
		story.dispose()
	progress[BattleChallenge.KEY].reward.claimed = true
	progress[BattleChallenge.KEY].reward.announced = true
	if not Story.validate_progress(progress, slot):
		_runtime.set_warning(1, "挑战赛奖励领取后的存档无效，奖励未发放。")
		return
	var error: int = _save_store.save(slot, progress)
	if error != OK:
		_runtime.set_warning(1, "挑战赛奖励保存失败：%s；奖励已保留。" % error_string(error))
		return
	if slot >= 0 and slot < _slot_progress.size():
		_slot_progress[slot] = progress
	_runtime.set_warning(1, "挑战赛十连胜完成！\n获得%s：%d。" % [label, reward.count])


func _refresh_slots() -> void:
	var slots: Array = [_save_store.load_slot(0), _save_store.load_slot(1)]
	_runtime.save_slots = [bool(slots[0].occupied), bool(slots[1].occupied)]
	_slot_progress.clear()
	var recovered_slots: Array[String] = []
	for slot: Dictionary in slots:
		if slot.status == "error":
			push_error("Prime slot %d could not be loaded: %s" % [slot.slot, error_string(slot.error)])
		if slot.get("recovered_from_backup", false) and not _reported_slot_recovery.has(slot.slot):
			_reported_slot_recovery[slot.slot] = true
			recovered_slots.append(str(int(slot.slot) + 1))
		elif not slot.get("recovered_from_backup", false):
			_reported_slot_recovery.erase(slot.slot)
		if slot.occupied:
			_slot_progress.append(slot.get("progress", {}))
		else:
			_slot_progress.append({})
	if not recovered_slots.is_empty():
		_runtime.set_warning(1, "存档槽 %s 的主文件缺失，已读取上一次保存前的备份；最近一次进度可能未保存。" %
			"、".join(recovered_slots))
	if _prime_view_configured:
		_prime_view.slot_progress = _slot_progress


func _enter_field(effect: Dictionary) -> bool:
	if _field != null or _runtime.scene != PrimeTitleRuntime.SAVE_SELECT or \
			int(effect.get("slot", -1)) not in [0, 1] or \
			int(effect.get("target", -1)) not in [12, 13]:
		return false
	return _start_field(int(effect.slot))


## 建野外并读档。`start` 非空时直接落在指定地图与格子上：未知岛从网络页进岛走这条
## （原生 `Online_Unknown_Target_mRun` 的进岛分支在切回 GameCanvas 前就写好了
## `MapData.map_id` 与 `hero_tile`，所以不是「先读档再传送」）。
func _start_field(slot: int, start: Dictionary = {}) -> bool:
	var blocked := _market_slot_error(slot)
	if not blocked.is_empty():
		_runtime.set_warning(1, blocked)
		return false
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") == "ready":
		var id_result := _ensure_save_network_id(slot)
		if not id_result.ok:
			_runtime.set_warning(1, id_result.error)
			return false
	var resources := WorldResources.new()
	if not resources.initialize(AssetCatalog, event_scripts):
		push_error(resources.last_error)
		return false
	_audio.stop_all(self)
	_field = FIELD_SCENE.instantiate()
	add_child(_field)
	BigScenes.enter_field(_field)
	# 消息提示栈（原生 `Game_infoDraw`）是 `GameCanvas` 顶层浮层，交给野外运行时推消息与让位。
	_field.set_messages(_messages)
	_apply_current_settings()
	_field.title_requested.connect(_return_to_title)
	_field.shared_page_requested.connect(_open_field_page)
	_field.music_requested.connect(_field_music_requested)
	_field.effect_requested.connect(_field_effect_requested)
	_field.exclusive_effect_requested.connect(_field_exclusive_effect_requested)
	_field.evolution_requested.connect(_queue_evolution.bind(slot, _field.get_instance_id()))
	_field.audio_stop_requested.connect(_field_audio_stop_requested)
	_field.island_box_requested.connect(_on_island_box_requested)
	_field.island_progress_requested.connect(_on_island_progress_requested)
	_field.child_entered_tree.connect(_on_field_child_added)
	# 读档失败必须回报：野外已经显示出来但 `story` 为空，画面就是黑屏死屏（看着像卡死）。
	if not _field.start_slot(_save_store, slot, resources, AssetCatalog, start):
		push_error("野外载入失败：存档槽 %d" % slot)
		remove_child(_field)
		_field.queue_free()
		_field = null
		BigScenes.enter_menu()
		return false
	_field_slot = slot
	_evolution_blocked = false
	queue_redraw()
	return true


func _market_slot_error(slot: int) -> String:
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") == "error":
		return "无法读取存档：%s" % error_string(int(saved.get("error", ERR_FILE_CANT_READ)))
	var progress: Variant = saved.get("progress", {})
	if not progress is Dictionary:
		return "存档内容无效，无法检查市场交易。"
	if saved.get("status") == "ready":
		var discarded := _discard_legacy_if_needed(slot, progress)
		if not discarded.ok:
			return discarded.error
		progress = discarded.progress
	if progress.has(MarketTransaction.KEY):
		return "该存档有待确认的市场交易，请连接原本地服务恢复交易后再操作。"
	if progress.has(IslandBoxTransaction.KEY):
		return "该存档有待确认的未知岛宝箱，请连接原本地服务恢复交易后再操作。"
	if progress.has(IslandProgressTransaction.KEY):
		return "该存档有待确认的未知岛战斗结算，请连接原服务恢复后再操作。"
	if progress.has(BattleTransaction.KEY):
		return "该存档有待确认的联网对局，不能继续其他操作。"
	if progress.has(MailTransaction.KEY):
		return "该存档有待确认的邮箱交易，请连接原服务恢复后再操作。"
	return ""


func _mail_fail(message: String) -> void:
	_mail_request_inflight = false
	var operation := str(_pending_local_action.get("action", "mail-list"))
	if _mail_recovering:
		var slot := int(_pending_local_action.get("slot", -1))
		_mail_recovering = false
		operation = "network-time"
		_pending_local_action = {"action": operation, "slot": slot}
	_on_local_service_response(operation, 0, {"error": "mail_transaction", "message": message})


func _send_mail_transaction() -> void:
	var slot := int(_pending_local_action.get("slot", -1))
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") != "ready":
		_mail_fail("无法读取邮箱事务的存档。")
		return
	var progress: Dictionary = saved.progress
	var action := str(_pending_local_action.get("action", ""))
	var pending: Variant = progress.get(MailTransaction.KEY)
	if pending == null:
		if _mail_recovering:
			_mail_fail("待恢复的邮箱事务已不存在。")
			return
		var resources: Object = null
		var gift: Variant = _pending_local_action.get("gift")
		if gift is Dictionary and (action == "mail-claim" and gift.get("kind") != "money" or \
				action == "mail-send" and gift.get("kind") == "monster"):
			resources = WorldResources.new()
			if not resources.initialize(AssetCatalog, event_scripts):
				_mail_fail("无法读取邮件附件所需的游戏资源。")
				return
		var id := Crypto.new().generate_random_bytes(16).hex_encode()
		var prepared := MailTransactionRuntime.prepare(progress, action, _pending_local_action,
			_mail_service_id, _local_service_id, id, resources)
		if not prepared.ok:
			_mail_fail(str(prepared.error))
			return
		var error: int = _save_store.save(slot, prepared.progress)
		if error != OK:
			_mail_fail("无法保存邮箱事务：%s；未发送请求。" % error_string(error))
			return
		saved = _save_store.load_slot(slot)
		if saved.get("status") != "ready":
			_mail_fail("邮箱事务已写入，但无法重新读取；请重新连接恢复。")
			return
		progress = saved.progress
		pending = progress.get(MailTransaction.KEY)
	if not MailTransaction.valid(pending) or pending.action != action or \
			pending.service_id != _mail_service_id or \
			pending.username != _local_service_id:
		_mail_fail("邮箱事务的账户或服务身份不匹配，未发送请求。")
		return
	if slot >= 0 and slot < _slot_progress.size():
		_slot_progress[slot] = progress
	var path := "/mailbox"
	if action != "mail-send":
		var endpoint := "delete"
		if action == "mail-claim":
			endpoint = "claim"
		path += "/%s/%s" % [pending.mail_id, endpoint]
	_mail_request_inflight = true
	_local_service_client.request_json(action, HTTPClient.METHOD_POST, path, {}, pending.id,
		pending.body_json, pending.service_id)


## 未知岛进模块：把自己的等级进度当快照发上去（`PUT /island`），回执就是信息卡的数据。
## 等级／本级剩余点数／阈值由 `StoryRuntime.standard_progress` 从存档的标准进度点数折算
## （原生进未知岛菜单时发 `Net_unknown_3REQUEST(nullptr, ParamData.standard_progress+3, 0)`）。
func _send_island_entry(slot: int) -> void:
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") == "error":
		_finish_local_service_error("local_save_error",
			"本地存档无法读取：%s；未上传未知岛资料。" %
			error_string(int(saved.get("error", ERR_FILE_CANT_READ))))
		return
	var progress: Dictionary = saved.get("progress", {})
	var parameter: Variant = progress.get("parameter")
	var points := 0
	if parameter is Dictionary and parameter.get("standardProgressPoints") is int:
		points = int(parameter.standardProgressPoints)
	var level_progress: Dictionary = Story.standard_progress(points)
	# 每日刷新（原生 `Game_saveIsRefresh` → `Game_saveRefresh`）：用同步过的服务器时间算日号，
	# 跨天则重掷两组货架并让 25 张岛图的宝箱恢复；刷完就写盘（原版刷完也存档）。
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	if catalog == null or catalog.items.is_empty():
		_finish_local_service_error("island_content_error", "未知岛道具数据不可用；未刷新或上传岛屿资料。")
		return
	var day := Story.island_day(Time.get_unix_time_from_system() +
		float(_runtime.network_server_time_delta_seconds))
	var roll := func(limit: int) -> int: return randi() % maxi(limit, 1)
	var items: Array = catalog.items
	if not progress.is_empty() and Story.refresh_island(progress, day, items, roll):
		var save_error: int = _save_store.save(slot, progress)
		if save_error != OK:
			_finish_local_service_error("local_save_error",
				"未知岛每日刷新后写盘失败：%s；未上传未知岛资料。" % error_string(save_error))
			return
	var snapshot := {"level": int(level_progress.level),
		"experience": [int(level_progress.point_remainder), int(level_progress.next_level_threshold)],
		"day": day, "stock": progress.get("islandStock", {}),
		"boxes": Story.island_box_bitmap(progress)}
	_local_service_client.request_json("island-entry", HTTPClient.METHOD_PUT, "/island",
		{"snapshot": snapshot, "boxes": Story.island_box_bitmap(progress),
			"standard_points": points})


## 未知岛回包引起的两件页面外的事：结果提示（原生 `Game_infoInit` 的消息框，本工程用 Prime 警告框）
## 与进岛（原生把 `map_id = 97`、`hero_tile = (15, 13)` 写进 MapData 后切回 GameCanvas）。
## 精灵市场的请求参数：原生 `Net_auction_3REQUEST` 的 (种类, 属性, —, —, 页, 条数, 排序)。
## 本地服务按这组参数在服务端筛选/排序/分页，客户端不再二次过滤。
func _market_query() -> String:
	return "page=%d&limit=%d&sort=%d&attr=%d&species=%d" % [
		maxi(1, int(_pending_local_action.get("page", 1))),
		maxi(1, int(_pending_local_action.get("limit", 5))),
		int(_pending_local_action.get("sort", 2)),
		int(_pending_local_action.get("attr", 0)),
		int(_pending_local_action.get("species", -1))]


## 胜利后的角色数据与待上报意图一起落盘；回包丢失时用同一事务号重发。
func _on_island_progress_requested(map_id: int) -> void:
	if _field == null or _island_progress_live:
		return
	_field.set_island_box_pending(true)
	var slot := _field_slot
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") != "ready":
		_return_to_title()
		_runtime.set_warning(1, "无法读取存档，未知岛战斗未结算。")
		return
	var progress: Dictionary = _field.island_progress_snapshot(saved.progress)
	if progress.is_empty():
		_return_to_title()
		_runtime.set_warning(1, "战斗后野外状态不稳定，无法保存未知岛结算。")
		return
	var visit: Variant = progress.get("islandVisit")
	var username: Variant = progress.get("networkId")
	if not visit is Dictionary or not username is String or \
			not IslandId.is_valid(username) or not visit.get("island_id") is String or \
			not IslandId.is_valid(visit.island_id) or \
			not IslandProgressTransaction._hex(visit.get("service_id")):
		_return_to_title()
		_runtime.set_warning(1, "缺少未知岛访问身份，无法结算；请重新进入未知岛。")
		return
	var pending := {"version": IslandProgressTransaction.VERSION,
		"id": Crypto.new().generate_random_bytes(16).hex_encode(),
		"service_id": visit.service_id, "username": username,
		"island_id": visit.island_id, "map": map_id}
	progress[IslandProgressTransaction.KEY] = pending
	if not IslandProgressTransaction.valid(pending) or not Story.validate_progress(progress, slot):
		_return_to_title()
		_runtime.set_warning(1, "未知岛战斗状态无效，未发送结算。")
		return
	var error: int = _save_store.save(slot, progress)
	if error != OK:
		_return_to_title()
		_runtime.set_warning(1, "未知岛战斗保存失败：%s；未发送结算。" % error_string(error))
		return
	_island_progress_live = true
	_local_service_auth_retried = false
	_pending_local_action = {"action": "island-progress", "slot": slot}
	if not _local_service_configuration_error.is_empty():
		_island_progress_fail(_local_service_configuration_error)
		return
	_local_service_client.request_json("island-progress-health", HTTPClient.METHOD_GET, "/health")


func _send_island_progress() -> void:
	var saved: Dictionary = _save_store.load_slot(int(_pending_local_action.get("slot", -1)))
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary or \
			not IslandProgressTransaction.valid(progress.get(IslandProgressTransaction.KEY)):
		_island_progress_fail("无法读取未知岛待结算记录。")
		return
	var pending: Dictionary = progress[IslandProgressTransaction.KEY]
	if pending.username != _local_service_id:
		_island_progress_fail("未知岛结算账户不匹配。")
		return
	_island_progress_inflight = true
	_local_service_client.request_json("island-progress", HTTPClient.METHOD_POST,
		"/island/progress", {"island_id": pending.island_id, "map": pending.map},
		pending.id, "", pending.service_id)


func _island_progress_fail(message: String) -> void:
	_island_progress_inflight = false
	if _island_progress_live:
		_island_progress_live = false
		_pending_local_action.clear()
		_return_to_title()
		_runtime.set_warning(1, message + " 请连接原服务恢复结算。")
		return
	var slot := int(_pending_local_action.get("slot", -1))
	_island_progress_recovering = false
	_pending_local_action = {"action": "network-time", "slot": slot}
	_on_local_service_response("network-time", 0,
		{"error": "island_progress_recovery", "message": message})


## 操作和回执必须先分别持久化；失败时保留槽内日志，之后进入网络页重发同一请求。
func _island_box_fail(message: String) -> void:
	_island_box_inflight = false
	if _island_box_live:
		_island_box_live = false
		_pending_local_action.clear()
		if _island_box_journal_saved:
			_island_box_journal_saved = false
			_return_to_title()
			_runtime.set_warning(1, message + " 请进入网络页恢复宝箱事务。")
		else:
			_field.set_island_box_pending(false)
			MessageStack.say(message)
		return
	var slot := int(_pending_local_action.get("slot", -1))
	_island_box_recovering = false
	_pending_local_action = {"action": "network-time", "slot": slot}
	_on_local_service_response("network-time", 0,
		{"error": "island_box_recovery", "message": message + " 请重新进入网络页恢复。"})


func _send_island_box_transaction() -> void:
	var slot := int(_pending_local_action.get("slot", -1))
	var saved: Dictionary = _save_store.load_slot(slot)
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary:
		_island_box_fail("无法读取待确认的宝箱事务。")
		return
	if _island_box_live and not _island_box_journal_saved and progress.has(IslandBoxTransaction.KEY):
		_island_box_fail("存档已有待确认的宝箱事务，请先恢复。")
		return
	if _island_box_live and not progress.has(IslandBoxTransaction.KEY):
		if _current_island_username.is_empty() or \
				_current_island_username != _local_service_id:
			_island_box_fail("当前账户与访问未知岛的账户不匹配。")
			return
		var preview: Dictionary = _field.prepare_island_box(progress, _island_box_map,
			_island_box_tile, _island_box_interior)
		if not preview.get("ok", false):
			_island_box_fail(str(preview.get("error", "无法预演宝箱奖励。")))
			return
		var details := {"id": Crypto.new().generate_random_bytes(16).hex_encode(),
			"service_id": _island_box_service_id,
			"username": _local_service_id,
			"island_id": _current_island_id, "map": _island_box_map, "day": _current_island_day,
			"item": preview.item, "added": preview.added, "deferred_grant": true}
		var prepared := IslandBoxRuntime.prepare(preview.base, preview.rewarded, details)
		if not prepared.ok:
			_island_box_fail(str(prepared.error))
			return
		var save_error: int = _save_store.save(slot, prepared.progress)
		if save_error != OK:
			_island_box_fail("无法保存宝箱事务：%s；未发送领取请求。" % error_string(save_error))
			return
		_island_box_journal_saved = true
		progress = prepared.progress
		if slot >= 0 and slot < _slot_progress.size():
			_slot_progress[slot] = progress
	if not IslandBoxTransaction.valid(progress.get(IslandBoxTransaction.KEY)):
		_island_box_fail("无法读取待确认的宝箱事务。")
		return
	var pending: Dictionary = progress[IslandBoxTransaction.KEY]
	if pending.service_id != _island_box_service_id or \
			pending.username != _local_service_id:
		_island_box_fail("宝箱事务的账户或服务身份不匹配。")
		return
	_island_box_inflight = true
	_local_service_client.request_json("island-box-transaction", HTTPClient.METHOD_POST,
		"/islands/%s/box-claim" % pending.island_id.uri_encode(),
		{"map": pending.map, "day": pending.day}, pending.id, "", pending.service_id)


func _send_battle_recovery() -> void:
	var slot := int(_pending_local_action.get("slot", -1))
	var saved: Dictionary = _save_store.load_slot(slot)
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary:
		_battle_recovery_fail("无法读取待确认的对局。")
		return
	if _battle_starting and not progress.has(BattleTransaction.KEY):
		var prepared := BattleTransactionRuntime.prepare(progress, _battle_service_id,
			_local_service_id,
			Crypto.new().generate_random_bytes(16).hex_encode(),
			str(_pending_local_action.get("opponent", "")), str(_pending_local_action.get("mode", "")),
			int(Time.get_unix_time_from_system()) + _runtime.network_server_time_delta_seconds)
		if not prepared.ok:
			_battle_recovery_fail(str(prepared.error))
			return
		var error: int = _save_store.save(slot, prepared.progress)
		if error != OK:
			_battle_recovery_fail("无法保存对局日志：%s；未发送对局请求。" % error_string(error))
			return
		progress = prepared.progress
		if slot >= 0 and slot < _slot_progress.size():
			_slot_progress[slot] = progress
	if not BattleTransaction.valid(progress.get(BattleTransaction.KEY)):
		_battle_recovery_fail("无法读取待确认的对局。")
		return
	var pending: Dictionary = progress[BattleTransaction.KEY]
	if pending.service_id != _battle_service_id or \
			pending.username != _local_service_id:
		_battle_recovery_fail("对局的账户或服务身份不匹配。")
		return
	if pending.phase == "create":
		_battle_request_inflight = true
		_local_service_client.request_json("battle-create-team", HTTPClient.METHOD_PUT,
			"/battles/team", {"team": SaveData.party_monsters(progress)})
		return
	var method: int = HTTPClient.METHOD_GET
	var body := {}
	if pending.phase == "result":
		method = HTTPClient.METHOD_POST
		body = {"username": pending.username, "result": pending.result}
	_battle_request_inflight = true
	_local_service_client.request_json("battle-recovery", method,
		"/battles/encounters/" + pending.id, body,
		pending.id, "", pending.service_id)


func _send_battle_create() -> void:
	var saved: Dictionary = _save_store.load_slot(int(_pending_local_action.get("slot", -1)))
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary or \
			not BattleTransaction.valid(progress.get(BattleTransaction.KEY)):
		_battle_recovery_fail("无法读取待创建的对局。")
		return
	var pending: Dictionary = progress[BattleTransaction.KEY]
	if pending.phase != "create" or pending.service_id != _battle_service_id or \
			pending.username != _local_service_id:
		_battle_recovery_fail("待创建对局的账户或服务身份不匹配。")
		return
	_battle_request_inflight = true
	_local_service_client.request_json("battle-recovery", HTTPClient.METHOD_PUT,
		"/battles/encounters/" + pending.id,
		{"username": pending.username, "opponent": pending.opponent, "mode": pending.mode},
		pending.id, "", pending.service_id)


func _open_network_battle(slot: int) -> void:
	var resources := WorldResources.new()
	if not resources.initialize(AssetCatalog, event_scripts):
		_battle_recovery_fail("无法载入对战资源：" + resources.last_error)
		return
	var session := BattleSession.new()
	add_child(session)
	if not session.prepare(_save_store, slot, resources, AssetCatalog, _runtime.network_server_time_delta_seconds):
		var error: String = session.last_error
		session.queue_free()
		_battle_recovery_fail(error)
		return
	_battle_session = session
	session.finished.connect(_network_battle_finished.bind(slot))
	session.effect_requested.connect(_field_effect_requested)
	session.exclusive_effect_requested.connect(_field_exclusive_effect_requested)
	session.evolution_requested.connect(_queue_evolution.bind(slot, session.get_instance_id()))
	session.audio_stop_requested.connect(_field_audio_stop_requested)
	_battle_transition = BattleTransition.instantiate()
	# PrimeView 位于 z=900；准备动画和交接后的淡出都必须盖住菜单与战斗画面。
	_battle_transition.z_index = RenderingServer.CANVAS_ITEM_Z_MAX
	_battle_transition.hide()
	add_child(_battle_transition)
	_battle_transition.effect_requested.connect(_field_effect_requested)
	_battle_transition.battle_ready.connect(_network_battle_ready)
	_battle_transition.completed.connect(_network_battle_transition_finished)
	call_deferred("_capture_network_battle")


func _capture_network_battle() -> void:
	if _battle_transition != null:
		_battle_transition.capture(get_viewport().get_visible_rect().get_center())


func _network_battle_ready() -> void:
	if not _battle_session.start_view():
		var error: String = _battle_session.last_error
		_battle_session.queue_free()
		_battle_session = null
		_battle_transition.queue_free()
		_battle_transition = null
		_battle_recovery_fail(error)
		return
	_battle_recovering = false
	_battle_starting = false
	_pending_local_action.clear()
	_runtime.network_request_pending = false
	_runtime.network_entry_request = false
	_runtime.network_menu_open = true
	_runtime.network_detail = false
	_runtime._clear_input()
	BigScenes.enter_battle(_battle_session.battle_view)
	_audio.stop_all(self)
	_audio.play_music(self, _battle_session.story.battle_music_id(false))


func _network_battle_transition_finished() -> void:
	_battle_transition.queue_free()
	_battle_transition = null


func _network_battle_finished(result: String, error: String, slot: int) -> void:
	call_deferred("_close_network_battle", result, error, slot)


func _close_network_battle(_result: String, error: String, slot: int) -> void:
	if _battle_session == null:
		return
	if not error.is_empty():
		var source := _battle_session.get_instance_id()
		_evolution_queue = _evolution_queue.filter(func(item: Dictionary) -> bool:
			return int(item.source) != source)
	_audio.stop_all(self)
	_battle_session.queue_free()
	_battle_session = null
	BigScenes.enter_menu()
	_runtime.window_state = 1
	_runtime._clear_input()
	if not error.is_empty():
		_runtime.set_warning(1, error)
		_present_state(_runtime._paint(0.0))
		return
	_battle_recovering = true
	_battle_live_report = true
	_battle_auth_retried = false
	_pending_local_action = {"action": "battle-recovery", "slot": slot}
	_runtime.network_request_pending = true
	_local_service_client.request_json("battle-service-health", HTTPClient.METHOD_GET, "/health")
	_present_state(_runtime._paint(0.0))


func _send_market_transaction() -> void:
	var slot := int(_pending_local_action.get("slot", -1))
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") != "ready":
		_market_fail("无法读取市场交易的存档。")
		return
	var progress: Dictionary = saved.progress
	var action := str(_pending_local_action.get("action", ""))
	var pending: Variant = progress.get(MarketTransaction.KEY)
	if pending == null:
		if _market_recovering:
			_market_fail("待恢复的市场交易已不存在。")
			return
		var id := Crypto.new().generate_random_bytes(16).hex_encode()
		var prepared := MarketTransactionRuntime.prepare(progress, action, _pending_local_action,
			_market_service_id, _local_service_id, id)
		if not prepared.ok:
			_market_fail(str(prepared.error))
			return
		var error: int = _save_store.save(slot, prepared.progress)
		if error != OK:
			_market_fail("无法保存市场事务：%s；未发送请求。" % error_string(error))
			return
		saved = _save_store.load_slot(slot)
		if saved.get("status") != "ready":
			_market_fail("市场事务已写入，但无法重新读取；请重新进入网络页恢复。")
			return
		progress = saved.progress
		pending = progress.get(MarketTransaction.KEY)
	if not MarketTransaction.valid(pending) or pending.action != action or \
			pending.service_id != _market_service_id or \
			pending.username != _local_service_id:
		_market_fail("市场事务的账户或服务身份不匹配，未发送请求。")
		return
	if slot >= 0 and slot < _slot_progress.size():
		_slot_progress[slot] = progress
	var identifier: String = pending.listing_id
	var method := HTTPClient.METHOD_POST
	var path := "/market"
	match action:
		"market-buy":
			path = "/market/%s:buy" % identifier
		"market-collect":
			path = "/market/%s:collect" % identifier
		"market-cancel":
			method = HTTPClient.METHOD_DELETE
			path = "/market/%s" % identifier
	_market_request_inflight = true
	_local_service_client.request_json(action, method, path, {}, pending.id,
		pending.body_json, pending.service_id)


## 市场修改的那份 progress：当前选中槽的内存副本（`_refresh_slots` 填的）。
func _market_progress() -> Dictionary:
	var slot := int(_runtime.save_slot_selected)
	if slot < 0 or slot >= _slot_progress.size():
		return {}
	var progress: Variant = _slot_progress[slot]
	if progress is Dictionary:
		return progress
	return {}


## 市场状态机排队的结果提示（286／289／295／79／555）与失败正文落到 Prime 提示层。
func _apply_market_results() -> bool:
	var market: Object = _runtime.market_runtime
	var notices: Array[int] = market.take_notices()
	for notice_id: int in notices:
		_runtime.set_warning(1, AssetCatalog.text_message(Msg.SOURCE, notice_id))
	var failure: Dictionary = market.pending_error
	if failure.is_empty():
		return not notices.is_empty()
	market.pending_error = {}
	_runtime.network_runtime.show_result(_runtime,
		{"operation": "market", "status": 0, "payload": failure})
	return true


func _prepare_island_error() -> void:
	var island: Object = _runtime.island_runtime
	if island.error_return_to_list:
		island.error_return_to_list = false
		island.page = island.Page.LIST


func _enter_island_after_close(request: Dictionary) -> void:
	var island: Object = _runtime.island_runtime
	island.page = island.Page.LIST
	island.selected = 0
	_runtime.window_state = PrimeLayout.WINDOW_PHASE.BAR_FADED
	_enter_island(request)


## 本地编号校验不发请求，必须与网络回包一样收取结果，不能只等回包显示反馈。
func _apply_island_results() -> bool:
	var changed := false
	var island: Object = _runtime.island_runtime
	for notice_id: int in island.take_notices():
		_runtime.set_warning(1, AssetCatalog.text_message(Msg.SOURCE, notice_id))
		changed = true
	var failure: Dictionary = island.pending_error
	if not failure.is_empty():
		island.pending_error = {}
		_runtime.network_runtime.show_result(_runtime,
			{"operation": "island", "status": 0, "payload": failure}, _prepare_island_error)
		changed = true
	var request: Dictionary = island.enter_request
	if not request.is_empty():
		island.enter_request = {}
		_runtime.network_runtime.switch_after_close(_runtime, _enter_island_after_close.bind(request))
		changed = true
	return changed


## 进岛：未知岛是野外地图（`m97`），所以要用网络页选定的存档把野外开起来并直接落在岛上。
## 没选存档就没法开图——这时访问已经计在服务端，只把边界说清楚。
func _enter_island(request: Dictionary) -> void:
	if _field != null:
		return
	var slot := int(_runtime.save_slot_selected)
	if slot not in [0, 1] or slot >= _runtime.save_slots.size() or \
			not _runtime.save_slots[slot]:
		_runtime.set_warning(1, "没有可用的存档槽，无法打开未知岛地图；本次访问已记录。")
		return
	var blocked := _market_slot_error(slot)
	if not blocked.is_empty():
		_runtime.set_warning(1, blocked)
		return
	var save_error := _apply_island_state(request)
	if save_error != OK:
		_runtime.set_warning(1, "未知岛状态保存失败：%s；无法进入，本次访问已记录。" %
			error_string(save_error))
		return
	if not _start_field(slot, request):
		_runtime.set_warning(1, "未知岛地图加载失败；本次访问已记录。")
		return
	_current_island_id = str(request.get("island_id", ""))
	_current_island_day = int(request.get("island_day", -1))
	_current_island_service_id = str(request.get("service_id", ""))
	_current_island_username = _local_service_id
	_close_prime_for_field()


## 进岛时把「岛的状态」落到存档：先让岛群内部互相可通行（原生 `Map_warpIsEnable` 只拦没开放的
## 目标图），再按回包那 25 位换上对方的每日宝箱（原生 `Map_boxSetData`）。改完写盘。
func _apply_island_state(request: Dictionary) -> int:
	var slot := int(_runtime.save_slot_selected)
	if slot not in [0, 1]:
		return ERR_INVALID_PARAMETER
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") == "error":
		return int(saved.get("error", ERR_FILE_CANT_READ))
	var progress: Dictionary = saved.get("progress", {})
	if progress.is_empty():
		return ERR_INVALID_DATA
	var island_id: Variant = request.get("island_id")
	var service_id: Variant = request.get("service_id")
	if not island_id is String or not IslandId.is_valid(island_id) or \
			not IslandProgressTransaction._hex(service_id) or \
			progress.get("networkId") != _local_service_id or _local_service_id.is_empty():
		return ERR_INVALID_DATA
	Story.enable_island_cluster(progress)
	progress["islandVisit"] = {"island_id": island_id, "service_id": service_id}
	var bits := int(request.get("boxes", -1))
	if bits >= 0:
		Story.apply_island_boxes(progress, bits)
	return _save_store.save(slot, progress)


## 野外接管后 `_process` 只推进野外、不再 tick Prime 运行时：模态相位与网络页状态必须在这里
## 收干净。否则 `modal_state` 会停在 −1…−3（模态框永远播不完收框动画），
## 而 `island_runtime.modal_id` 又把每一个键都丢给那个收不掉的框——表现就是全屏卡死、什么都不响应。
func _close_prime_for_field() -> void:
	_runtime.modal_state = 0
	_runtime.modal_selection = 0
	_runtime.island_runtime.reset()
	_runtime.network_menu_open = false
	_runtime.network_request_pending = false
	_runtime.network_detail = false
	_runtime.network_result = {}
	_runtime.network_entry_request = false
	_runtime.window_state = 0
	_prime_view.hide()
	var no_regions: Array[Dictionary] = []
	_prime_view.bind_regions(no_regions)


func _open_field_page(page: int) -> void:
	_field.set_focused(false)
	_runtime.key_up()
	_runtime._reset_page_state()
	_runtime.scene = page
	_runtime.window_state = 1
	_runtime.modal_state = 0
	if page == PrimeTitleRuntime.SETTINGS:
		_runtime.set_settings(_field.menu_view._settings)
		_runtime.settings_selected = 0
		# 游戏内 OPTION 的环境设定：`EFC_mainTouchSTYLE` 对 `MENU_STATE_OPTION` 的层 4 返回 35，
		# 底部只有半透明摇杆 + OK/CLR（没有窗口内图标）。
		_runtime.settings_touch_style = TouchControls.Style.PAD_KEYS
	_present_state(_runtime._paint(0.0))


func _finish_field_page() -> void:
	_prime_view.hide()
	_field.menu_view.finish_shared_page(_runtime.settings)
	_field.set_focused(true)


func _return_to_title() -> void:
	if _field == null:
		return
	var source := _field.get_instance_id()
	_evolution_queue = _evolution_queue.filter(func(item: Dictionary) -> bool:
		return int(item.source) != source)
	_audio.stop_all(self)
	_field.music_requested.disconnect(_field_music_requested)
	_field.effect_requested.disconnect(_field_effect_requested)
	_field.exclusive_effect_requested.disconnect(_field_exclusive_effect_requested)
	_field.audio_stop_requested.disconnect(_field_audio_stop_requested)
	remove_child(_field)
	_field.queue_free()
	_field = null
	_current_island_id = ""
	_current_island_day = -1
	_current_island_service_id = ""
	_current_island_username = ""
	BigScenes.enter_menu()
	Engine.time_scale = _launch_time_scale
	_runtime.key_up()
	_runtime.scene = PrimeTitleRuntime.TITLE
	_runtime.menu_open = true
	_runtime.selected = 0
	_runtime.title_runtime.skip_menu_entrance()
	_play_title_music()
	_refresh_slots()
	_present_state(_runtime._paint(0.0))
	queue_redraw()


func _save_settings(values: Dictionary) -> void:
	var path: String = PrimeSettingsStore.SETTINGS_PATH
	if _field_prime_page:
		path = _field.menu_view.settings_path
	var error := PrimeSettingsStore.save_settings(values, path)
	if error != OK:
		var message := "Could not save Prime settings: %s" % error_string(error)
		push_error(message)
		if _field_prime_page:
			_runtime.window_state = 4
			_field.menu_view.notice = "环境设定保存失败：%s；原设置文件未更改。" % error_string(error)
			_field.menu_view._render_content()
	elif _field_prime_page:
		_field.menu_view.notice = ""
		_field.menu_view._render_content()


func _apply_display_setting(values: Dictionary) -> void:
	if not values.has("display"):
		return
	var filter := Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	if int(values.display) == 0:
		filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	get_viewport().canvas_item_default_texture_filter = filter


func _field_music_requested(resource_id: int) -> void:
	if resource_id > 0:
		_audio.play_music(self, resource_id)
	else:
		_audio.stop_music(self)


func _field_effect_requested(resource_id: int) -> void:
	_audio.play_effect(self, resource_id)


func _field_exclusive_effect_requested(resource_id: int) -> void:
	_audio.play_effect_exclusive(self, resource_id)


## 原版在 Game_Evolve_Set 时播音效；队列在回到 GameCanvas 后从末尾消费。
func _queue_evolution(species: int, nickname: int, slot: int, source: int) -> void:
	_evolution_queue.append({"species": species, "nickname": nickname, "slot": slot, "source": source})
	_field_exclusive_effect_requested(EVOLUTION_SOUND)


func _start_queued_evolution() -> bool:
	if _evolution_blocked:
		return false
	var index := _evolution_queue.size() - 1
	while index >= 0 and int(_evolution_queue[index].slot) != _field_slot:
		index -= 1
	if index < 0:
		return false
	var evolution: Dictionary = _evolution_queue[index]
	var background: Image = UiWindows.last_background()
	_evolution_field_visible = _field.visible
	_field.visible = false
	_evolution_view = EVOLUTION_SCENE.instantiate()
	add_child(_evolution_view)
	if not _evolution_view.start(int(evolution.species), int(evolution.nickname), AssetCatalog,
			background):
		_evolution_view.hide()
		_evolution_view.queue_free()
		_evolution_view = null
		_field.visible = _evolution_field_visible
		_evolution_blocked = true
		push_error("进化演出无法加载，队列尚未消费")
		_field.release_input()
		return false
	_evolution_queue.remove_at(index)
	_evolution_source = int(evolution.source)
	_evolution_field_mode = _field.process_mode
	_field.release_input()
	_field.process_mode = Node.PROCESS_MODE_DISABLED
	if _messages != null:
		_evolution_message_mode = _messages.process_mode
		_evolution_message_visible = _messages.visible
		_messages.process_mode = Node.PROCESS_MODE_DISABLED
		_messages.visible = false
	_evolution_hints_visible = _gamepad_hints.visible
	_gamepad_hints.visible = false
	_evolution_view.finished.connect(_evolution_finished)
	return true


func _evolution_finished() -> void:
	_evolution_view.hide()
	_evolution_view.queue_free()
	_evolution_view = null
	if _field != null:
		_field.visible = _evolution_field_visible
		_field.process_mode = _evolution_field_mode
		if _field.get_instance_id() == _evolution_source:
			_field.evolution_finished()
	if _messages != null:
		_messages.process_mode = _evolution_message_mode
		_messages.visible = _evolution_message_visible
	_gamepad_hints.visible = _evolution_hints_visible


func _field_audio_stop_requested() -> void:
	_audio.stop_all(self, false)


## 岛上宝箱只在开箱时请求；服务身份来自进岛回包，不额外探测或轮询。
func _on_island_box_requested(map_id: int, tile: Vector2i, interior: bool) -> void:
	if _field == null or _island_box_live:
		return
	_field.set_island_box_pending(true)
	_island_box_live = true
	_island_box_journal_saved = false
	_island_box_auth_retried = false
	_island_box_map = map_id
	_island_box_tile = tile
	_island_box_interior = interior
	_pending_local_action = {"action": "island-box-transaction", "slot": _field.story.progress.slot}
	if _current_island_id.is_empty() or _current_island_day < 0 or \
			not IslandBoxTransaction._hex(_current_island_service_id, 32):
		_island_box_fail("缺少未知岛的身份、访问日期或服务标识，未领取宝箱。")
		return
	if not _local_service_configuration_error.is_empty():
		_island_box_fail(_local_service_configuration_error)
		return
	_island_box_service_id = _current_island_service_id
	_begin_local_service_auth()


func _capture_title() -> void:
	_title._capture_title()

func _render_menu(items: Array) -> void:
	_title._render_menu(items)
