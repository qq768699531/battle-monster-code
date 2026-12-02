extends Node2D
const GameKeys = preload("res://engine/input/game_keys.gd")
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
const PrimeSettingsStore = preload("res://game/prime/settings/prime_settings_store/prime_settings_store.gd")
const LocalServiceClient = preload("res://game/field/network/local_service_client/local_service_client.gd")
const LocalServiceProcess = preload("res://game/field/network/local_service_process/local_service_process.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")
## 发布版 `user://` 走产品自己的目录（`use_custom_user_dir`），老玩家的档在默认布局里，首次启动搬一次。
const UserDirMigration = preload("res://engine/data/user_dir_migration/user_dir_migration.gd")
const Story = preload("res://engine/data/story/story.gd")
const WorldResources = preload("res://engine/data/world_resources/world_resources.gd")
const EventScripts = preload("res://game/field/runtime/event_scripts/event_scripts.gd")
const FIELD_SCENE = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const PrimeLayout = preload("res://game/prime/ui/layout/layout.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const NativeTextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const StartupPreload = preload("res://engine/data/startup_preload/startup_preload.gd")
## 振动档位 → 时长（毫秒）：档位是 `MdaData.vibration_option` 的 `&3` 取值（0 档不振）。
## `Menu_Setup_mKeyPressed` 行3 改完档位随即 `EFC_mdaVIBRATE()` 按档位振一次。
const SETTING_VIBRATION_MS := [0, 60, 100, 200]
## 音量试听的音效：`Menu_Setup_mKeyPressed` 改音量后调 `EFC_mdaPlayDATA(123)`。
## 编号 123 在 `audio/ogg` 里是 `23_effe9.ogg`；同一编号也是试听绕过声音模式的例外
## （`wiki\index.md`「音量 0–5、声音模式及标题 101／试听 123 的既有模式例外」）。
const VOLUME_PREVIEW_RESOURCE_ID := 123
## 战斗视图由野外运行时自己实例化，启动层按这个场景路径认出它来接设置项即时生效的信号。
const BATTLE_SCENE_PATH := "res://game/battle/combat/battle.tscn"
## 事件脚本总表由本场景声明（`main.tscn` 里指向 `assets/events.tres`），运行时不再按 id 拼路径。
@export var event_scripts: EventScripts

@onready var _title = $Title
@onready var _background = $Background
@onready var _prime_view: Node2D = $PrimeView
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
var _local_service_process: Node
var _local_service_credentials := {}
var _pending_local_action := {}
var _local_service_configuration_error := ""
var _service_probe_count := 0
var _service_probe_running := false
var _field: Node2D
## 当前进的未知岛（岛主编号）：开箱要按它上报（原生包 293 的第一个参数）。
var _current_island_id := ""
var _field_prime_page: bool:
	get:
		return _field != null and _field.menu_open and \
			(_field.menu_view.settings_open or _field.menu_view.help_open)
var _prime_view_configured := false
var _slot_window_state := 0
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
var _title_flash: Node2D:
	get: return _title._title_flash
	set(value): _title._title_flash = value


func _ready() -> void:
	_prime_view.region_pressed.connect(_on_region_pressed)
	_prime_view.region_released.connect(_on_region_released)
	_launch_time_scale = Engine.time_scale
	_runtime = PrimeTitleRuntime.new()
	_startup_preload = StartupPreload.new()
	_save_store = SaveStore.new()
	# 在读写任何用户文件（存档槽、设置）之前先搬：只看默认布局那一份，搬过一次就再也不碰。
	var migrated := UserDirMigration.migrate()
	if migrated > 0:
		print("User files migrated to %s: %d" % [OS.get_user_data_dir(), migrated])
	_local_service_process = LocalServiceProcess.new()
	add_child(_local_service_process)
	if _local_service_process.configure() != OK:
		_local_service_configuration_error = _local_service_process.last_error
	_local_service_client = LocalServiceClient.new()
	_local_service_client.base_url = "http://127.0.0.1:%d/api/v1" % _local_service_process.port
	_local_service_client.response_received.connect(_on_local_service_response)
	add_child(_local_service_client)
	_refresh_slots()
	_runtime.set_settings(PrimeSettingsStore.load_settings())
	_apply_display_setting(_runtime.settings)
	Engine.time_scale = _launch_time_scale
	_audio.activate(self)
	# 精灵市场买卖要改当前存档槽的金币与球袋：Prime 层没有常驻 Story 实例，
	# 所以把「读槽内 progress」与「写盘」两个钩子交给 `market_runtime`。
	_runtime.market_read_progress = _market_progress
	_runtime.market_write_progress = _store_market_progress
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
	set_process(true)


func _process(delta: float) -> void:
	_advance_startup_preload()
	if _field != null and not _field_prime_page:
		_field.advance(delta)
		return
	var tick: Dictionary = _runtime.tick(delta)
	if tick.is_empty():
		# 命中区按「最新状态」每帧重摆：状态刚切换时按钮池不能还挂着上一屏的区域，
		# 否则新画面刚出现的第一次点击会落在旧区域外面。
		if not _last_paint.is_empty():
			_bind_hit_areas(_last_paint)
		return
	_apply_effects(tick.effects)
	if _field != null:
		if not _field_prime_page:
			return
		if _runtime.scene == PrimeTitleRuntime.TITLE:
			_finish_field_page()
			return
		Engine.time_scale = _launch_time_scale * _runtime.speed_scale()
	_render(tick.paint)


## 预载推进：每帧由 `StartupPreload.advance()` 同步装 3 个资源（没有工作线程；Web 单线程导出同样这么跑）。
## 欢迎页期间装共用组件、标题 ANI、音频、战斗 UI、菜单、野外与地图，之后片头／标题／野外继续装
## 角色与怪物 ANI。等欢迎页首帧画出来（`_rendered_scene` 由 `_render()` 写入）再开始，免得解码负载挤进首帧。
func _advance_startup_preload() -> void:
	if _rendered_scene < 0 or _startup_preload.is_finished():
		return
	_startup_preload.advance()
	_runtime.startup_load_ratio = _startup_preload.ratio()


## 键盘与手柄都经 InputMap 动作进来（`GameKeys`）：野外／菜单交给 `_field.handle_key`，
## Prime 页交给运行时。鼠标与触控走 Control 的 `gui_input`（命中区按钮池）。
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey or event is InputEventJoypadButton):
		return
	if _field != null and not _field_prime_page:
		if _field.handle_key(event):
			get_viewport().set_input_as_handled()
		return
	if _handle_prime_key_event(event):
		get_viewport().set_input_as_handled()


func _handle_prime_key_event(event: InputEvent) -> bool:
	if (_field != null and not _field_prime_page) or _runtime == null:
		return false
	if event is InputEventKey and event.echo:
		return false
	var key := PrimeTitleRuntime.keycode_to_native(GameKeys.keycode_of(event))
	if key == 0:
		return false
	if GameKeys.is_pressed(event):
		_runtime.key_down(key)
	else:
		_runtime.key_up()
	return true


## 命中区按钮被点到：按原生键码派发（`repeats` = 同一区域连按次数，等价原生触点的 press_count）。
func _on_region_pressed(key: int, repeats: int) -> void:
	if _runtime == null:
		return
	_runtime.key_repeat(key, repeats)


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
		var path := "skt/method.fxt" if target == PrimeTitleRuntime.METHOD else "common/info.fxt"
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
			var body_layout := NativeTextLayout.layout(body, font, PrimeLayout.FONT_SIZE,
				0.0 if classification else 173.0, not classification)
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


func _render(paint: Dictionary) -> void:
	if int(paint.scene) != _rendered_scene:
		if _field == null and int(paint.scene) in [11, 12, 13, 14, 15, 16, 17]:
			_capture_title()
		elif _capture_viewport != null:
			_title.release_capture()
		_rendered_scene = int(paint.scene)
	if paint.scene == PrimeTitleRuntime.SAVE_SELECT or \
			(paint.scene == PrimeTitleRuntime.TITLE and (bool(paint.menu_open) or _title.title_ready)):
		_audio.play_music(self, 101, true)
	_title.present(paint)
	if paint.scene == PrimeTitleRuntime.SAVE_SELECT or (paint.scene == PrimeTitleRuntime.NETWORK and paint.get("network_slot_page", false) and not paint.get("network_menu_open", false) and not paint.get("network_detail", false)):
		_slot_window_state = int(paint.get("window_state", 4))
	_background.present(paint.scene, _captured_background, _slot_window_state)
	_prime_view.present(paint)
	# 野外已经接管画面时，Prime 层必须保持隐藏：`present()` 会按「有页面可见」或「模态相位未走完」
	# 把整层重新显示出来，而那一帧之后 `_process` 只推进野外、再没人关它——野外面就被一张静止
	# 的 Prime 页盖住，表现正是「进岛后卡死、地图迟迟不出来」。进岛确认框还在收框（`modal_state`
	# 为负）时回包到达，就正好撞上这个时间点。
	if _field != null:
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
				_audio.play_music(self, int(effect.resource_id), int(effect.resource_id) == 101)
			"audio-stop-all":
				_audio.stop_all(self, bool(effect.get("release", false)))
			"settings-save":
				_save_settings(effect.settings)
				_apply_display_setting(effect.settings)
			"save-slot-selected":
				_enter_field(effect)
			"save-slot-delete":
				var error: int = _save_store.delete_slot(int(effect.slot))
				_runtime.complete_slot_delete(error)
				if error == OK:
					_refresh_slots()
			"local-account":
				_begin_local_service_action({"action": "profile"})
			"local-service-request":
				_begin_local_service_action(effect)
			"local-service-detail-action":
				_begin_local_service_action({"action": "detail-action",
					"detail": effect.action})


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


func _begin_local_service_action(action: Dictionary) -> void:
	_pending_local_action = action.duplicate(true)
	_service_probe_count = 0
	if not _local_service_configuration_error.is_empty():
		_finish_local_service_error("invalid_service_configuration",
			_local_service_configuration_error)
		return
	if not _local_service_client.request_json("service-health", HTTPClient.METHOD_GET, "/health"):
		_start_local_service()


func _start_local_service() -> void:
	if _service_probe_running:
		return
	if not _local_service_configuration_error.is_empty():
		_finish_local_service_error("invalid_service_configuration",
			_local_service_configuration_error)
		return
	if _service_probe_count >= 12:
		_finish_local_service_error("service_unavailable",
			"本地服务启动失败；请安装 Python 3 或手动启动 script/local_service/local_server.py。")
		return
	if _local_service_process.process_id <= 0 or \
			not OS.is_process_running(_local_service_process.process_id):
		# 本地服务脚本随仓库走：`tools/` 带 `.gdignore`，不会被引擎当资源扫描。
		var project_dir := ProjectSettings.globalize_path("res://")
		var script_path := project_dir.path_join("tools/local_service/local_server.py").simplify_path()
		var start_error: int = _local_service_process.start(script_path)
		if start_error == ERR_FILE_NOT_FOUND:
			_finish_local_service_error("service_script_missing",
				"本地服务脚本不存在：%s\n请把旧仓库的 script/local_service/ 放到项目上一级目录。" % script_path)
			return
		if start_error != OK:
			var message: String = _local_service_process.last_error
			if start_error == ERR_CANT_CREATE:
				message += " 请安装 Python 3 并加入 PATH。"
			_finish_local_service_error("service_start_failed", message)
			return
	_service_probe_count += 1
	_service_probe_running = true
	_probe_local_service.call_deferred()


func _probe_local_service() -> void:
	await get_tree().create_timer(0.25).timeout
	_service_probe_running = false
	if _runtime.scene == PrimeTitleRuntime.NETWORK and _runtime.network_request_pending:
		if not _local_service_client.request_json("service-health", HTTPClient.METHOD_GET, "/health"):
			_start_local_service()


func _finish_local_service_error(code: String, message: String) -> void:
	_pending_local_action.clear()
	_runtime.complete_network_request("local-service", 0, {
		"error": code, "message": message,
	})
	_render(_runtime._paint(0.0))


func _begin_local_service_auth() -> void:
	if not _local_service_client.token.is_empty():
		_send_local_service_action()
		return
	var config := ConfigFile.new()
	var load_error := config.load("user://local-prime-account.cfg")
	if load_error == OK:
		var username: Variant = config.get_value("account", "username", "")
		var password: Variant = config.get_value("account", "password", "")
		if username is String and password is String and not username.is_empty() and \
				not password.is_empty():
			_local_service_credentials = {"username": username, "password": password}
			_local_service_client.login(username, password)
			return
	elif load_error != ERR_FILE_NOT_FOUND:
		_finish_local_service_error("credentials_unavailable",
			"本地账户设置无法读取：%s" % error_string(load_error))
		return
	var random_bytes := Crypto.new().generate_random_bytes(24)
	var random_value := random_bytes.hex_encode()
	_local_service_credentials = {
		"username": "player_" + random_value.substr(0, 12),
		"password": random_value,
	}
	_local_service_client.register(_local_service_credentials.username,
		_local_service_credentials.password)


func _send_local_service_action() -> void:
	if _pending_local_action.is_empty():
		return
	var action := str(_pending_local_action.get("action", "profile"))
	var slot := int(_pending_local_action.get("slot", 0))
	match action:
		"network-time":
			if not _local_service_client.request_json("network-time", HTTPClient.METHOD_GET, "/time"):
				_finish_local_service_error("request_failed", "无法发送服务器时间请求。")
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
		"battle-records":
			_local_service_client.request_json("battle-records", HTTPClient.METHOD_GET,
				"/battles/records")
		"battle-quick", "battle-ranked", "battle-ranking":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET, "/ranking")
		"battle-friendly":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET, "/friends")
		"battle-log":
			_local_service_client.request_json(action, HTTPClient.METHOD_GET, "/battles/records")
		"battle-challenge":
			_on_local_service_response(action, 0, {
				"error": "unsupported_action", "message": "挑战赛后续界面尚未还原。",
			})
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
		"market-create":
			if not _local_service_client.request_json(action, HTTPClient.METHOD_POST, "/market", {
					"monster": _pending_local_action.get("monster", {}),
					"price": int(_pending_local_action.get("price", 0))}):
				_on_local_service_response(action, 0, {
					"error": "request_failed", "message": "无法发送本地服务请求。"})
		"market-buy", "market-cancel", "market-collect":
			_send_market_detail(action)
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
		"buy-market":
			operation = "buy-market"
			path = "/market/%s:buy" % identifier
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
	if not _local_service_client.request_json(operation, method, path, body):
		_on_local_service_response(operation, 0, {
			"error": "request_failed", "message": "无法发送本地服务请求。",
		})


func _on_local_service_response(operation: String, status: int, payload: Variant) -> void:
	if operation == "service-health":
		if status == 200 and payload is Dictionary and payload.get("ok", false):
			_service_probe_count = 0
			if _pending_local_action.get("action") == "network-time" or \
					not _local_service_client.token.is_empty():
				_send_local_service_action()
			else:
				_begin_local_service_auth()
		else:
			_start_local_service()
		return
	if operation in ["register", "login"]:
		if status >= 200 and status < 300 and payload is Dictionary and \
				payload.get("token") is String:
			_local_service_client.token = payload.token
			var config := ConfigFile.new()
			config.set_value("account", "username", _local_service_credentials.username)
			config.set_value("account", "password", _local_service_credentials.password)
			var save_error := config.save("user://local-prime-account.cfg")
			if save_error != OK:
				push_error("Could not save local service credentials: %s" % error_string(save_error))
			_send_local_service_action()
			return
		if operation == "login" and int(status) == 401:
			_local_service_client.register(_local_service_credentials.username,
				_local_service_credentials.password)
			return
		operation = str(_pending_local_action.get("action", "local-account"))
	elif operation == "download-save" and status >= 200 and status < 300:
		var save_data: Variant = payload.get("save", {}).get("data") \
			if payload is Dictionary else null
		var slot := int(_pending_local_action.get("slot", -1))
		save_data = Story.normalize_integer_types(save_data)
		if not save_data is Dictionary or not Story.validate_progress(save_data, slot):
			status = 422
			payload = {"error": "invalid_save", "message": "服务器存档格式无效；本地存档未更改。"}
		else:
			var save_error: int = _save_store.save(slot, save_data)
			if save_error != OK:
				status = 500
				payload = {"error": "local_save_error",
					"message": "下载成功，但写入本地存档失败：%s" % error_string(save_error)}
			else:
				_refresh_slots()
				payload = {"slot": slot, "downloaded": true}
	_pending_local_action.clear()
	if _runtime.scene == PrimeTitleRuntime.NETWORK and _runtime.network_request_pending:
		_runtime.complete_network_request(operation, int(status), payload)
		_apply_island_results()
		_apply_market_results()
		var paint := _runtime._paint(0.0)
		_render(paint)


func _refresh_slots() -> void:
	var slots: Array = [_save_store.load_slot(0), _save_store.load_slot(1)]
	_runtime.save_slots = [bool(slots[0].occupied), bool(slots[1].occupied)]
	_slot_progress.clear()
	for slot: Dictionary in slots:
		if slot.status == "error":
			push_error("Prime slot %d could not be loaded: %s" % [slot.slot, error_string(slot.error)])
		_slot_progress.append(slot.get("progress", {}) if slot.occupied else {})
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
	_field.island_box_opened.connect(_on_island_box_opened)
	_field.child_entered_tree.connect(_on_field_child_added)
	# 读档失败必须回报：野外已经显示出来但 `story` 为空，画面就是黑屏死屏（看着像卡死）。
	if not _field.start_slot(_save_store, slot, resources, AssetCatalog, start):
		push_error("野外载入失败：存档槽 %d" % slot)
		remove_child(_field)
		_field.queue_free()
		_field = null
		BigScenes.enter_menu()
		return false
	queue_redraw()
	return true


## 未知岛进模块：把自己的等级进度当快照发上去（`PUT /island`），回执就是信息卡的数据。
## 等级／本级剩余点数／阈值由 `StoryRuntime.standard_progress` 从存档的标准进度点数折算
## （原生进未知岛菜单时发 `Net_unknown_3REQUEST(nullptr, ParamData.standard_progress+3, 0)`）。
func _send_island_entry(slot: int) -> void:
	var saved: Dictionary = _save_store.load_slot(slot)
	var progress: Dictionary = saved.get("progress", {}) if saved.get("status") != "error" else {}
	var parameter: Variant = progress.get("parameter")
	var points := 0
	if parameter is Dictionary and parameter.get("standardProgressPoints") is int:
		points = int(parameter.standardProgressPoints)
	var level_progress: Dictionary = Story.standard_progress(points)
	# 每日刷新（原生 `Game_saveIsRefresh` → `Game_saveRefresh`）：用同步过的服务器时间算日号，
	# 跨天则重掷两组货架并让 25 张岛图的宝箱恢复；刷完就写盘（原版刷完也存档）。
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var day := Story.island_day(Time.get_unix_time_from_system() +
		float(_runtime.network_server_time_delta_seconds))
	var roll := func(limit: int) -> int: return randi() % maxi(limit, 1)
	var items: Array = catalog.items if catalog != null else []
	if not progress.is_empty() and Story.refresh_island(progress, day, items, roll):
		var save_error: int = _save_store.save(slot, progress)
		if save_error != OK:
			push_error("未知岛每日刷新后写盘失败：%s" % error_string(save_error))
	var snapshot := {"level": int(level_progress.level),
		"experience": [int(level_progress.point_remainder), int(level_progress.next_level_threshold)],
		"day": day, "stock": progress.get("islandStock", {}),
		"boxes": Story.island_box_bitmap(progress)}
	if not _local_service_client.request_json("island-entry", HTTPClient.METHOD_PUT, "/island",
			{"snapshot": snapshot, "boxes": Story.island_box_bitmap(progress)}):
		_finish_local_service_error("request_failed", "无法发送未知岛资料请求。")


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


## 对某条挂单的两条请求（原生 4REQUEST 撤销／收款、5REQUEST 购买）：
## 取消走 DELETE，购买与收款都是 POST。
func _send_market_detail(action: String) -> void:
	var identifier := str(_pending_local_action.get("id", "")).uri_encode()
	var method := HTTPClient.METHOD_POST
	var path := "/market/%s" % identifier
	match action:
		"market-buy":
			path = "/market/%s:buy" % identifier
		"market-collect":
			path = "/market/%s:collect" % identifier
		"market-cancel":
			method = HTTPClient.METHOD_DELETE
	if not _local_service_client.request_json(action, method, path):
		_on_local_service_response(action, 0, {
			"error": "request_failed", "message": "无法发送本地服务请求。"})


## 市场修改的那份 progress：当前选中槽的内存副本（`_refresh_slots` 填的）。
func _market_progress() -> Dictionary:
	var slot := int(_runtime.save_slot_selected)
	if slot < 0 or slot >= _slot_progress.size():
		return {}
	var progress: Variant = _slot_progress[slot]
	return progress if progress is Dictionary else {}


## 市场改完存档就写盘（原生买/卖/销/收款四处都会 `Game_saveSAVE`）。
func _store_market_progress(progress: Dictionary) -> void:
	var slot := int(_runtime.save_slot_selected)
	if slot not in [0, 1] or progress.is_empty():
		return
	var error: int = _save_store.save(slot, progress)
	if error != OK:
		push_error("精灵市场写入存档失败：%s" % error_string(error))


## 市场状态机排队的结果提示（286／289／295／79／555）与失败正文落到 Prime 提示层。
func _apply_market_results() -> void:
	var market: Object = _runtime.market_runtime
	for notice_id: int in market.take_notices():
		_runtime.set_warning(1, AssetCatalog.text_message(Msg.SOURCE, notice_id))
	var failure: Dictionary = market.pending_error
	if failure.is_empty():
		return
	market.pending_error = {}
	_runtime.network_detail = true
	_runtime.network_detail_action.clear()
	_runtime.network_result = {"operation": "market", "status": 0, "payload": failure}


func _apply_island_results() -> void:
	var island: Object = _runtime.island_runtime
	for notice_id: int in island.take_notices():
		_runtime.set_warning(1, AssetCatalog.text_message(Msg.SOURCE, notice_id))
	var failure: Dictionary = island.pending_error
	if not failure.is_empty():
		island.pending_error = {}
		_runtime.network_detail = true
		_runtime.network_result = {"operation": "island", "status": 0, "payload": failure}
	var request: Dictionary = island.enter_request
	if not request.is_empty():
		island.enter_request = {}
		_enter_island(request)


## 进岛：未知岛是野外地图（`m97`），所以要用网络页选定的存档把野外开起来并直接落在岛上。
## 没选存档就没法开图——这时访问已经计在服务端，只把边界说清楚。
func _enter_island(request: Dictionary) -> void:
	if _field != null:
		return
	_apply_island_state(request)
	_current_island_id = str(request.get("island_id", ""))
	var slot := int(_runtime.save_slot_selected)
	if slot not in [0, 1] or slot >= _runtime.save_slots.size() or \
			not _runtime.save_slots[slot]:
		_runtime.set_warning(1, "没有可用的存档槽，无法打开未知岛地图；本次访问已记录。")
		return
	if not _start_field(slot, request):
		_runtime.set_warning(1, "未知岛地图加载失败；本次访问已记录。")
		return
	_close_prime_for_field()


## 进岛时把「岛的状态」落到存档：先让岛群内部互相可通行（原生 `Map_warpIsEnable` 只拦没开放的
## 目标图），再按回包那 25 位换上对方的每日宝箱（原生 `Map_boxSetData`）。改完写盘。
func _apply_island_state(request: Dictionary) -> void:
	var slot := int(_runtime.save_slot_selected)
	if slot not in [0, 1]:
		return
	var saved: Dictionary = _save_store.load_slot(slot)
	if saved.get("status") == "error":
		return
	var progress: Dictionary = saved.get("progress", {})
	if progress.is_empty():
		return
	Story.enable_island_cluster(progress)
	var bits := int(request.get("boxes", -1))
	if bits >= 0:
		Story.apply_island_boxes(progress, bits)
	var save_error: int = _save_store.save(slot, progress)
	if save_error != OK:
		push_error("未知岛状态写盘失败：%s" % error_string(save_error))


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
	_render(_runtime._paint(0.0))


func _finish_field_page() -> void:
	_prime_view.hide()
	_field.menu_view.finish_shared_page(_runtime.settings)
	_field.set_focused(true)


func _return_to_title() -> void:
	if _field == null:
		return
	_audio.stop_all(self)
	_field.music_requested.disconnect(_field_music_requested)
	_field.effect_requested.disconnect(_field_effect_requested)
	remove_child(_field)
	_field.queue_free()
	_field = null
	_current_island_id = ""
	BigScenes.enter_menu()
	Engine.time_scale = _launch_time_scale
	_runtime.key_up()
	_runtime.scene = PrimeTitleRuntime.TITLE
	_runtime.menu_open = true
	_runtime.selected = 0
	_runtime.title_runtime.skip_menu_entrance()
	_refresh_slots()
	_render(_runtime._paint(0.0))
	queue_redraw()


func _save_settings(values: Dictionary) -> void:
	var path: String = _field.menu_view.settings_path if _field_prime_page \
		else PrimeSettingsStore.SETTINGS_PATH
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
	get_viewport().canvas_item_default_texture_filter = \
		Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST if int(values.display) == 0 \
		else Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR


func _field_music_requested(resource_id: int) -> void:
	if resource_id > 0:
		_audio.play_music(self, resource_id)
	else:
		_audio.stop_music(self)


func _field_effect_requested(resource_id: int) -> void:
	_audio.play_effect(self, resource_id)


## 未知岛每日宝箱开启（原生 `Field_Box_mRun` 相位 5 → 包 293）：把新的「该图宝箱已取走」
## 上报给岛主那份位图。自己岛上开箱也上报，服务端只多置一位，读回来一致。
func _on_island_box_opened(map_id: int) -> void:
	if _current_island_id.is_empty():
		return
	_local_service_client.request_json("island-box", HTTPClient.METHOD_POST,
		"/islands/%s/box" % _current_island_id.uri_encode(), {"map": map_id})


func _capture_title() -> void:
	_title._capture_title()

func _render_menu(items: Array) -> void:
	_title._render_menu(items)
