extends "res://game/prime/data/runtime_state/runtime_state.gd"
## 标题选单的状态机：场景切换、动画相位、请求与提示。
## 不含绘制；视图由 PrimeView 与各 *_view 消费。
##
## `tick(delta)` 只处理逻辑与按键；演出由实际页面播放器自行推进，入口只回传播放状态。
## 这里没有暂停位：
## 窗口失焦只调 `release_input()` 丢掉按住的键，计时照走（切后台冻结是 OS 的事，不进游戏逻辑）。
## 请求队列也接收两帧之间的异步回包；tick 取出后才清空，不能在帧开始时丢弃尚未交给宿主的请求。


const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")
var cloud_runtime := preload("res://game/prime/network/cloud_runtime/cloud_runtime.gd").new()

const NumberPad = preload("res://engine/input/virtual_number_pad.gd")

## 环境设定页底部的形态由原生 `EFC_mainTouchSTYLE` 决定：Prime 画布的 4131 让
## `Menu_win_Box_DrawKeyInfo` 画窗口内 OK／BACK，游戏内 OPTION 层 4 的 35 只留摇杆与 OK／CLR。
## 两条入口各自赋值：`main._open_field_page` 打开 SETTINGS 时写 35，其余走这里的默认值。
var settings_touch_style := TouchControls.Style.PRIME_WINDOW


func key_down(key: int) -> void:
	key = normalize_key(key)
	if _held_key == key:
		return
	_held_key = key
	if key != -13 and key != -14:
		_push_key(key)


func key_up() -> void:
	_held_key = 0
	_push_key(0)


## 命中区一次点击连按同一个键（原生 `EFC_mainTouchSET` 的 `press_count`）：
## 直接把 N 次按键排进队列，交给页面一次 tick 里连续 dispatch。
## 不要逐次 `key_down`：中间夹的 0 键会把队列撑到 20 条上限，长距离跳格（种类页 17 格）会丢步。
func key_repeat(key: int, repeats: int) -> void:
	key = normalize_key(key)
	for _index in range(clampi(repeats, 1, 20)):
		_push_key(key)
	_held_key = 0


func set_settings(values: Dictionary) -> void:
	settings_runtime.set_settings(values)


func speed_scale() -> float:
	return settings_runtime.speed_scale()


func select_setting(index: int) -> void:
	settings_runtime.select_setting(index)


func set_pages(target: int, pages: Array) -> void:
	text_page_runtime.set_pages(target, pages)


func set_notice(target: int, notice: Dictionary) -> void:
	notice_runtime.set_notice(target, notice)


func complete_network_request(operation: String, status: int, payload: Dictionary) -> Error:
	return network_runtime.complete_network_request(self, operation, status, payload)


func start() -> void:
	startup_runtime.start(self)


func complete_storage_check(error: int) -> void:
	startup_runtime.complete_storage_check(self, error)


## `logo` 动画播完（`title_visual.logo_finished`）：下一帧切 TITLE。
func complete_logo() -> void:
	startup_runtime.complete_logo(self)


func complete_slot_delete(error: int) -> void:
	slot_runtime.complete_slot_delete(self, error)


func tick(delta: float) -> Dictionary:
	if not is_finite(delta) or delta < 0.0:
		push_error("Prime runtime delta must be finite and nonnegative.")
		return {}

	var elapsed_ms := delta * 1000.0
	while not _keys.is_empty():
		_dispatch_key(_keys.pop_front())

	var effects: Array[Dictionary] = []
	var run_passes := 0
	var changed := true
	while changed:
		changed = startup_runtime.run(self, effects)
		text_page_runtime.run(self)
		settings_runtime.run(self)
		if scene == CLOUD_SAVE:
			cloud_runtime.run(self)
		else:
			network_runtime.run(self)
		notice_runtime.run(self)
		slot_runtime.run(self)
		if scene in [LOGO, TITLE, SAVE_SELECT, SETTINGS, METHOD, INFO, NETWORK, CLOUD_SAVE, PRESENT, ZONE]:
			run_passes += 1

	# 模态框收框（−4 → 0）必须在各页的 `run()` 之后统一收尾：见 `runtime_state.close_modal_phase`。
	close_modal_phase()
	if _modal_suspended and warning_kind == 0 and not _pending_warnings.is_empty():
		if modal_state == 4:
			modal_state = -1
		elif modal_state == 0:
			var pending: Dictionary = _pending_warnings.pop_front()
			warning_kind = int(pending.kind)
			warning_text = String(pending.text)
			warning_state = 1
	if not _pending_warnings.is_empty() and warning_state == 4:
		warning_state = -1
	var paint := _paint(delta)
	if warning_kind != 0:
		paint["warning_kind"] = warning_kind
		paint["warning_state"] = warning_state
		paint["warning_text"] = warning_text
		if warning_state == -4:
			_advance_warning_queue()
	effects.append_array(take_pending_effects())
	return {
		"elapsed_ms": elapsed_ms,
		"run_passes": run_passes,
		"effects": effects,
		"paint": paint,
	}


func _advance_warning_queue() -> void:
	if not _pending_warnings.is_empty():
		var next: Dictionary = _pending_warnings.pop_front()
		warning_kind = int(next.kind)
		warning_text = String(next.text)
		warning_state = 1
		_clear_input()
	else:
		warning_kind = 0
		warning_state = 0
		warning_text = ""
		if _modal_suspended:
			_modal_suspended = false
			modal_state = 1


func take_pending_effects() -> Array[Dictionary]:
	var effects: Array[Dictionary] = _pending_effects.duplicate()
	_pending_effects.clear()
	return effects


static func version_text() -> String:
	return "V%s" % ProjectSettings.get_setting("application/config/version")


static func normalize_key(key: int) -> int:
	match key:
		50: return -1
		52: return -3
		53: return -5
		54: return -4
		56: return -2
		_: return key


static func keycode_to_native(keycode: int) -> int:
	match keycode:
		KEY_UP: return -1
		KEY_DOWN: return -2
		KEY_LEFT: return -3
		KEY_RIGHT: return -4
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: return -5
		KEY_ESCAPE, KEY_BACKSPACE: return -16
		KEY_B: return UI.PanelKey.MIDDLE
		KEY_M, KEY_P: return 42
		KEY_S, KEY_L: return 35
		_: return 0


## Physical controls navigate the visible number pad; touch retains its existing region codes.
func device_keycode_to_native(keycode: int) -> int:
	if id_input_selected() and not number_pad_active() and keycode == KEY_SPACE:
		return 0
	if scene == NETWORK and market_runtime.is_open() and \
			(market_runtime.page in [market_runtime.Page.BUY_LIST, market_runtime.Page.SELL_LIST] or \
			(market_runtime.page == market_runtime.Page.SELL_ITEM and \
			market_runtime.sell_substate == market_runtime.SellSubstate.BROWSE)) and \
			keycode in [KEY_0, KEY_KP_0]:
		return UI.PanelKey.MIDDLE
	if scene == NETWORK and network_runtime.network_mail_open and \
			network_runtime.mail_runtime.page == network_runtime.mail_runtime.Page.MONSTERS and \
			keycode in [KEY_0, KEY_KP_0]:
		return network_runtime.mail_runtime.EQUIPMENT_KEY
	if number_pad_active():
		var pad_key := NumberPad.from_keycode(keycode)
		if pad_key != 0:
			return pad_key
	return keycode_to_native(keycode)


## 编号行只在编辑状态启用数字导航；选中状态的 OK 由页面转入编辑。
func id_input_active() -> bool:
	return number_pad_active() and (scene == CLOUD_SAVE or
		(island_runtime.is_open() and island_runtime.page == island_runtime.Page.FAVORITE and
			island_runtime.input_editing) or
		(network_battle_zone and battle_zone_runtime.page == battle_zone_runtime.Page.FRIENDLY and
			battle_zone_runtime.friend_editing))


func id_input_selected() -> bool:
	if scene == CLOUD_SAVE:
		return cloud_runtime.page == cloud_runtime.Page.INPUT
	return scene == NETWORK and (
		(island_runtime.is_open() and island_runtime.page == island_runtime.Page.FAVORITE and
			island_runtime.input_open) or
		(network_battle_zone and battle_zone_runtime.page == battle_zone_runtime.Page.FRIENDLY and
			battle_zone_runtime.friend_input))


func number_pad_active() -> bool:
	if scene == CLOUD_SAVE:
		return cloud_runtime.editing and not cloud_runtime.pending and window_state == UI.WINDOW_PHASE.STABLE \
			and warning_state == 0 and modal_state == 0
	if scene == NETWORK and window_state == UI.WINDOW_PHASE.STABLE and warning_state == 0 and modal_state == 0 \
			and not network_detail and not network_runtime.network_request_pending:
		var island_pad: bool = island_runtime.is_open() and \
			island_runtime.page == island_runtime.Page.FAVORITE and island_runtime.input_editing
		var market_pad: bool = market_runtime.is_open() and \
			market_runtime.page == market_runtime.Page.SELL_ITEM and \
			market_runtime.sell_substate == market_runtime.SellSubstate.PRICE and \
			market_runtime.sell_price_input.state == market_runtime.NumericInput.State.EDITING and \
			market_runtime.sell_price_transition == market_runtime.PriceTransition.NONE
		var mail_pad: bool = network_runtime.network_mail_open and \
			network_runtime.mail_runtime.number_pad_active()
		var battle_pad: bool = network_battle_zone and \
			battle_zone_runtime.page == battle_zone_runtime.Page.FRIENDLY and \
			battle_zone_runtime.friend_editing
		return island_pad or market_pad or mail_pad or battle_pad
	return false


func select_number_pad_digit(digit: int) -> void:
	if not number_pad_active():
		return
	var index := NumberPad.DIGITS.find(digit)
	if index < 0:
		return
	if scene == CLOUD_SAVE:
		cloud_runtime.editor.cursor = index
	elif island_runtime.is_open() and island_runtime.page == island_runtime.Page.FAVORITE and \
			island_runtime.input_editing:
		island_runtime.input_cursor = index
	elif network_battle_zone and battle_zone_runtime.page == battle_zone_runtime.Page.FRIENDLY and \
			battle_zone_runtime.friend_editing:
		battle_zone_runtime.friend_input_cursor = index
	elif market_runtime.is_open() and market_runtime.page == market_runtime.Page.SELL_ITEM and \
			market_runtime.sell_substate == market_runtime.SellSubstate.PRICE and \
			market_runtime.sell_price_input.state == market_runtime.NumericInput.State.EDITING:
		market_runtime.sell_price_cursor = index
	elif network_runtime.network_mail_open:
		network_runtime.mail_runtime.cursor = index


static func title_layout(selection: int, opening: int, highlight: int) -> Dictionary:
	return TitleRuntime.title_layout(selection, opening, highlight)


func _dispatch_key(raw_key: int) -> void:
	if warning_kind > 0:
		if warning_state == 4 and normalize_key(raw_key) in [TouchCode.Key.OK, TouchCode.Key.BACK]:
			warning_state = -1
		return
	if _modal_suspended:
		return
	if scene == NOT_MEM:
		if normalize_key(raw_key) == TouchCode.Key.OK and startup_ready:
			if startup_runtime.notice == StartupRuntime.Notice.WELCOME:
				startup_runtime.notice = StartupRuntime.Notice.SUPPORT
			else:
				scene = NET_DSP
			_clear_input()
		return
	if scene == NOT_SPACE:
		if normalize_key(raw_key) in [TouchCode.Key.OK, TouchCode.Key.BACK]:
			_pending_effects.append({"kind": "application-exit"})
			_clear_input()
		return
	if scene == SETTINGS:
		settings_runtime._dispatch_settings_key(self, normalize_key(raw_key))
		return
	if scene == SAVE_SELECT:
		slot_runtime._dispatch_save_select_key(self, normalize_key(raw_key))
		return
	if scene in [METHOD, INFO]:
		text_page_runtime._dispatch_page_key(self, normalize_key(raw_key))
		return
	if scene in [PRESENT, ZONE]:
		notice_runtime._dispatch_notice_key(self, normalize_key(raw_key))
		return
	if scene == CLOUD_SAVE:
		cloud_runtime.dispatch(self, normalize_key(raw_key))
		return
	if scene == NETWORK:
		network_runtime._dispatch_network_key(self, normalize_key(raw_key))
		return
	if scene != TITLE:
		return
	title_runtime.dispatch(self, normalize_key(raw_key))


func _reset_page_state() -> void:
	settings_selected = 0
	settings_touch_style = TouchControls.Style.PRIME_WINDOW
	page_index = 0
	page_scroll = 0
	window_state = UI.WINDOW_PHASE.HIDDEN
	modal_state = 0
	modal_selection = 0
	slot_substate = 0
	deletion_pending = false
	_clear_input()


var _pending_warnings: Array[Dictionary] = []


func set_warning(kind: int, text: String = "") -> void:
	if kind not in range(1, 8) or (kind == 1 and text.is_empty()):
		push_error("Invalid original Game warning.")
		return
	if warning_kind != 0 or _modal_suspended:
		_pending_warnings.append({"kind": kind, "text": text})
		return
	if modal_state > 0:
		_modal_suspended = true
		_pending_warnings.append({"kind": kind, "text": text})
		_clear_input()
		return
	warning_kind = kind
	warning_text = text
	warning_state = 1
	_clear_input()


func _return_to_title(selection: int) -> void:
	var previous := scene
	scene = TITLE
	selected = mini(selection, TITLE_TARGETS.size() - 1)
	menu_open = true
	title_runtime.skip_menu_entrance()
	window_state = UI.WINDOW_PHASE.HIDDEN
	modal_state = 0
	_clear_input()
	_pending_effects.append({"kind": "scene-change", "from": previous, "to": TITLE})
	_pending_effects.append({"kind": "title-music"})


func _paint(delta: float) -> Dictionary:
	var items: Array[Dictionary] = []
	var regions: Array[Dictionary] = []
	var slot_positions := slot_runtime.positions(self)
	if scene == TITLE:
		var title_paint := title_runtime.prepare_paint(self, delta)
		items.assign(title_paint.items)
		regions.assign(title_paint.regions)
	var paint := {
		"scene": scene,
		"menu_open": menu_open,
		"skip_menu_entrance": title_runtime.skip_entrance,
		"selected": selected,
		"save_slot_selected": save_slot_selected,
		"save_slots": save_slots.duplicate(),
		"slot_positions": slot_positions,
		"items": items,
		"regions": regions,
		"settings": {},
		"settings_selected": -1,
		"settings_touch_style": settings_touch_style,
	}
	if scene in [NOT_MEM, NOT_SPACE]:
		paint["startup_progress"] = startup_progress
		paint["startup_ready"] = startup_ready
		paint["startup_load_ratio"] = startup_load_ratio
		paint["startup_notice"] = startup_runtime.notice
	if scene == SETTINGS:
		settings_runtime.paint_page(self, paint)
	if scene in [METHOD, INFO]:
		text_page_runtime.paint_page(self, paint)
	if scene in [PRESENT, ZONE]:
		notice_runtime.paint_page(self, paint)
	if scene == NETWORK:
		network_runtime.paint_page(self, paint)
	if scene in [SAVE_SELECT, CLOUD_SAVE]:
		slot_runtime.paint_page(self, paint)
	return paint


func _push_key(key: int) -> void:
	if _keys.size() == 20:
		_keys.pop_front()
	_keys.push_back(key)


func _clear_input() -> void:
	_keys.clear()
	_held_key = 0
