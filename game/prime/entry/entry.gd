extends Node2D
const ContentMount = preload("res://engine/ui/content_mount/content_mount.gd")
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
const BusyOverlayView = preload("res://engine/ui/busy_overlay/busy_overlay.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const PrimeSettingsStore = preload("res://game/prime/settings/prime_settings_store/prime_settings_store.gd")
const ServiceRouter = preload("res://game/prime/network/service_router/service_router.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")

const BattleSession = preload("res://game/prime/network/battle_session/battle_session.gd")
const BattleTransition = preload("res://game/battle/presentation/battle_transition/encounter_transition.tscn")
## 发布版 `user://` 走产品自己的目录（`use_custom_user_dir`），老玩家的档在默认布局里，首次启动搬一次。
const UserDirMigration = preload("res://engine/data/user_dir_migration/user_dir_migration.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const EventScripts = preload("res://engine/data/event_scripts/event_scripts.gd")
const FIELD_SCENE = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const EVOLUTION_SCENE = preload("res://game/growth/monster_evolution/monster_evolution.tscn")
const EVOLUTION_SOUND := 119
const TITLE_MUSIC := 101
const SCENE_TRANSITION_Z := RenderingServer.CANVAS_ITEM_Z_MAX - 2
const PrimeLayout = preload("res://game/prime/ui/layout/layout.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const TextPageRuntime = preload("res://game/prime/pages/text_page_runtime/text_page_runtime.gd")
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
var services := ServiceRouter.new()

## 事件脚本总表可由本场景覆盖；未指定时使用资源目录配置的内容。
@export var event_scripts: EventScripts:
	set(value):
		event_scripts = value
		services.event_scripts = value

@onready var _title = $Title
@onready var _background = $Background
@onready var _prime_view: Node2D = $PrimeView
@onready var _dynamic_content: Node2D = $DynamicContent
@onready var _busy_overlay: BusyOverlayView = $BusyOverlay
@onready var _gamepad_hints: CanvasLayer = GamepadHints
## 消息栈是 autoload（`Messages`）：全局唯一浮层，这里只取引用传给野外运行时。
@onready var _messages: CanvasLayer = get_node_or_null("/root/Messages") as CanvasLayer
@onready var _audio: Node = get_node("/root/AudioManager")

var _runtime: PrimeTitleRuntime:
	set(value):
		_runtime = value
		services.runtime = value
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
var _save_store: RefCounted:
	set(value):
		_save_store = value
		services.store = value
var _network_busy_task := 0
var _network_transport_busy := false
var _network_transition_waiting := false
var _network_timeout_task := 0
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
var _field: Node2D
var _island_return := {}
var _field_prime_page: bool:
	get:
		return _field != null and _field.menu_open and \
			(_field.menu_view.settings_open or _field.menu_view.help_open)
var _prime_view_configured := false
## 最近一次 tick 产出的 paint：命中区每帧都按它重摆，不等到下一个 50 ms tick。
var _last_paint: Dictionary = {}
var _slot_progress: Array[Dictionary] = []:
	set(value):
		_slot_progress = value
		services.slot_progress = value
var _reported_slot_recovery := {}
var _title_flash: Node2D:
	get: return _title._title_flash
	set(value): _title._title_flash = value


func _init() -> void:
	services.open_battle = _open_network_battle
	services.return_to_title = _return_to_title
	services.refresh_slots = _refresh_slots
	services.page_completed = _on_network_page_completed
	services.slot_progress = _slot_progress


func _ready() -> void:
	_prime_view.region_pressed.connect(_on_region_pressed)
	_prime_view.region_hovered.connect(_on_region_hovered)
	_prime_view.region_released.connect(_on_region_released)
	_prime_view.market_price_transition_finished.connect(
		func(opened: bool) -> void: _runtime.market_runtime.finish_price_transition(_runtime, opened))
	_launch_time_scale = Engine.time_scale
	_runtime = PrimeTitleRuntime.new()
	_prime_view.bind_runtime(_runtime)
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
	services.configure()
	services.client.busy_changed.connect(_on_network_busy_changed)
	_busy_overlay.confirmation_closed.connect(_on_network_timeout_confirmed)
	add_child(services.client)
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


func finish_launch() -> void:
	_prime_view.finish_launch()
	_process(0.0)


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
## 角色与怪物 ANI。等欢迎页首帧画出来再开始，免得解码负载挤进首帧。
func _advance_startup_preload() -> void:
	if _last_paint.is_empty() or _startup_preload.is_finished():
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
		if not _busy_overlay.is_active() and _battle_session == null and \
				_field != null and not _field_prime_page and _field.battle_view == null and \
				_field.handle_stick(event):
			get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey or event is InputEventJoypadButton):
		return
	if _busy_overlay.is_active() and event.is_pressed():
		_busy_overlay.handle_key_event(event)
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
	elif _runtime != null and _runtime.scene in [PrimeTitleRuntime.NETWORK, PrimeTitleRuntime.CLOUD_SAVE]:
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
	if _busy_overlay.is_active() and event.is_pressed():
		return _busy_overlay.handle_key_event(event)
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
	if _runtime == null or _busy_overlay.is_active():
		return
	_runtime.key_repeat(key, repeats)


func _on_region_hovered(key: int) -> void:
	if _runtime == null or _busy_overlay.is_active():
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

	for text_id: int in PrimeTitleRuntime.TITLE_TEXT_IDS:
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
				body += "\n[color=#F0F0F0]%s[/color]" % PrimeTitleRuntime.version_text()
			var page: Dictionary = TextPageRuntime.layout_page(target, index, records[index].text, body)
			if page.is_empty():
				return
			pages.append(page)
		_runtime.set_pages(target, pages)


func _present_state(paint: Dictionary) -> void:
	paint["number_pad_digit_held"] = _runtime != null and _runtime._held_key == NumberPad.Key.DIGIT
	var requests: Dictionary = _runtime.take_dialog_requests(paint)
	if not requests.is_empty():
		_prime_view.apply_dialog_requests(requests, paint)
	_render(paint)


func _render(paint: Dictionary) -> void:
	_title.present(paint)
	_background.present(paint.scene, _title._captured_background)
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
				PrimeTitleRuntime.NETWORK, PrimeTitleRuntime.CLOUD_SAVE]:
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
			"scene-change":
				if effect.from == PrimeTitleRuntime.TITLE and _field == null:
					_capture_title()
				elif effect.to == PrimeTitleRuntime.TITLE:
					_title.release_capture()
			"audio-stop-all":
				_audio.stop_all(self, bool(effect.get("release", false)))
			"settings-save":
				_save_settings(effect.settings)
				_apply_display_setting(effect.settings)
			"save-slot-selected":
				_enter_field(effect)
			"save-slot-delete":
				var slot := int(effect.slot)
				if services.slot_network_blocked(slot):
					return
				var error: int = _save_store.delete_slot(slot)
				_runtime.complete_slot_delete(error)
				if error == OK:
					_refresh_slots()
			"cloud-open", "cloud-receipt-read", "cloud-transfer":
				services.cloud.handle(effect)
			"local-account", "service-request", "service-detail-action":
				_begin_service_action(services.action_for_effect(effect))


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
## `EFC_thrSPEED`）。声音模式变更时更新播放策略，不触发试听。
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
	elif setting_key == "sound_mode":
		effects.append({"kind": "audio-volume"})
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
	# 战斗结束回到地图时仍使用这份设置。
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
			services.timeout_message = ""
			_runtime.key_up()
			_network_busy_task = _busy_overlay.begin_task(
				AssetCatalog.text_message(Msg.SOURCE, Msg.Id.NETWORK_CONNECTING))
	elif _network_busy_task != 0:
		if _network_transition_waiting:
			return
		if not services.timeout_message.is_empty():
			_network_timeout_task = _network_busy_task
		_busy_overlay.end_task(_network_busy_task, services.timeout_message)
		_network_busy_task = 0
		services.timeout_message = ""


func _on_network_timeout_confirmed(task: int) -> void:
	if task != _network_timeout_task:
		return
	_network_timeout_task = 0
	if _runtime.scene == PrimeTitleRuntime.NETWORK and _runtime.network_detail:
		_runtime.network_runtime.dismiss_result(_runtime)
		if _prime_view_configured:
			_present_state(_runtime._paint(0.0))


func _begin_service_action(action: Dictionary) -> void:
	services.begin(action)


func _on_network_page_completed() -> void:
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


func _on_island_progress_requested(map_id: int) -> void:
	services.report_island_progress(_field, _field_slot, map_id)


func _on_island_box_requested(map_id: int, tile: Vector2i, interior: bool) -> void:
	services.open_island_box(_field, map_id, tile, interior)


func _report_battle_result(slot: int) -> void:
	services.report_battle_result(slot)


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
	if services.slot_network_blocked(slot):
		return false
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") == "ready":
		if start.is_empty() and not services.refresh_saved_island(slot, saved.progress, services.island_day()):
			return false
		var id_result := services.ensure_save_network_id(slot)
		if not id_result.ok:
			_runtime.set_warning(1, id_result.error)
			return false
	return _mount_field(slot, start)


func _mount_field(slot: int, start: Dictionary) -> bool:
	var resources := WorldResources.new()
	if not resources.initialize(AssetCatalog, event_scripts):
		return false
	_audio.stop_all(self)
	_field = FIELD_SCENE.instantiate()
	_dynamic_content.add_child(_field)
	BigScenes.enter_field(_field)
	_apply_current_settings()
	_field.title_requested.connect(_return_to_title)
	_field.island_battle_exit_requested.connect(_leave_field.bind(true))
	_field.shared_page_requested.connect(_open_field_page)
	_field.shared_page_touch_pressed.connect(_on_field_page_touch_pressed)
	_field.shared_page_touch_released.connect(_on_field_page_touch_released)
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
		ContentMount.retire(_field)
		_field = null
		BigScenes.enter_menu()
		return false
	_title.release_capture()
	_field_slot = slot
	services.active_slot = slot
	_evolution_blocked = false
	queue_redraw()
	return true


func _open_network_battle(slot: int) -> void:
	var resources := WorldResources.new()
	if not resources.initialize(AssetCatalog, event_scripts):
		return
	var session := BattleSession.new()
	_dynamic_content.add_child(session)
	_battle_session = session
	if not session.prepare(_save_store, slot, resources, AssetCatalog, _runtime.network_server_time_delta_seconds):
		return
	session.finished.connect(_network_battle_finished.bind(slot))
	session.effect_requested.connect(_field_effect_requested)
	session.exclusive_effect_requested.connect(_field_exclusive_effect_requested)
	session.evolution_requested.connect(_queue_evolution.bind(slot, session.get_instance_id()))
	session.audio_stop_requested.connect(_field_audio_stop_requested)
	_battle_transition = BattleTransition.instantiate()
	# PrimeView 位于 z=900；准备动画和交接后的淡出都必须盖住菜单与战斗画面。
	_battle_transition.z_index = SCENE_TRANSITION_Z
	_battle_transition.hide()
	_dynamic_content.add_child(_battle_transition)
	_battle_transition.effect_requested.connect(_field_effect_requested)
	_battle_transition.battle_ready.connect(_network_battle_ready)
	_battle_transition.completed.connect(_network_battle_transition_finished)
	call_deferred("_capture_network_battle")


func _capture_network_battle() -> void:
	if _battle_transition != null:
		_battle_transition.capture(get_viewport().get_visible_rect().get_center())


func _network_battle_ready() -> void:
	if not _battle_session.start_view():
		return
	services.battle_view_started()
	_runtime.network_request_pending = false
	_runtime.network_entry_request = false
	_runtime.network_menu_open = true
	_runtime.network_detail = false
	_runtime._clear_input()
	BigScenes.enter_battle(_battle_session.battle_view)
	_audio.stop_all(self)
	_audio.play_music(self, _battle_session.story.battle_music_id())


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
	# GameCanvas_mdaPlay:100–101，战斗返回联网外壳（状态 27）即恢复 101。
	_audio.play_music(self, TITLE_MUSIC)
	_runtime.window_state = 1
	_runtime._clear_input()
	if not error.is_empty():
		_runtime.set_warning(1, error)
		_present_state(_runtime._paint(0.0))
		return
	_report_battle_result(slot)
	_present_state(_runtime._paint(0.0))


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
	var slot: int = int(_runtime.save_slot_selected)
	if slot not in [0, 1] or slot >= _runtime.save_slots.size() or \
			not _runtime.save_slots[slot]:
		push_error("没有可用的存档槽，无法打开未知岛地图；本次访问已记录。")
		return
	if services.slot_network_blocked(slot):
		return
	var save_error: int = services.save_visit(request)
	if save_error != OK:
		push_error("未知岛状态保存失败：%s；无法进入，本次访问已记录。" %
			error_string(save_error))
		return
	if not _start_field(slot, request):
		return
	services.set_visit(request)
	_island_return = {"profile": _runtime.island_runtime.my.duplicate(true),
		"origin": int(_runtime.island_runtime.target_origin)}
	_close_prime_for_field()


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
		_audio.apply_settings(self, _runtime.settings)
		_runtime.settings_selected = 0
		# 游戏内 OPTION 的环境设定：`EFC_mainTouchSTYLE` 对 `MENU_STATE_OPTION` 的层 4 返回 35，
		# 底部只有半透明摇杆 + OK/CLR（没有窗口内图标）。
		_runtime.settings_touch_style = TouchControls.Style.PAD_KEYS
	_present_state(_runtime._paint(0.0))


func _on_field_page_touch_pressed(key: int) -> void:
	if _field_prime_page and _runtime.scene == PrimeTitleRuntime.SETTINGS and \
			_runtime.window_state == PrimeLayout.WINDOW_PHASE.STABLE and \
			_runtime.modal_state == 0 and _runtime.warning_kind == 0:
		_on_region_pressed(key, 1)


func _on_field_page_touch_released(_key: int) -> void:
	if _field_prime_page and _runtime.scene == PrimeTitleRuntime.SETTINGS:
		_on_region_released()


func _finish_field_page() -> void:
	_prime_view.hide()
	_field.menu_view.finish_shared_page(_runtime.settings)
	_field.set_focused(true)


func _return_to_title() -> void:
	_leave_field(false)


func _leave_field(from_island_battle: bool) -> void:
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
	ContentMount.retire(_field)
	_field = null
	services.active_slot = -1
	services.set_visit({})
	BigScenes.enter_menu()
	Engine.time_scale = _launch_time_scale
	_runtime.key_up()
	if from_island_battle and not _island_return.is_empty():
		_runtime.island_runtime.resume_visit(_runtime, _island_return.profile, _island_return.origin)
	else:
		_runtime.scene = PrimeTitleRuntime.TITLE
		_runtime.menu_open = true
		_runtime.selected = 0
		_runtime.title_runtime.skip_menu_entrance()
	_island_return.clear()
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
	_dynamic_content.add_child(_evolution_view)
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


func _capture_title() -> void:
	_title._capture_title()

func _render_menu(items: Array) -> void:
	_title._render_menu(items)
