extends RefCounted
## 标题主菜单的状态机。

const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const WindowPhase = preload("res://engine/ui/window_transition/window_transition.gd").BoxPhase

var menu_open := false
var selected := 0
var skip_entrance := false
var menu_interactive := false


func skip_menu_entrance() -> void:
	skip_entrance = true
	menu_interactive = true
## 布局中的静态数据供场景绑定；入场和选中演出由标题视图播放器控制。
func prepare_paint(_context: RefCounted, _delta: float) -> Dictionary:
	if menu_open:
		var layout := title_layout(selected, 7, 4)
		if not menu_interactive:
			layout.regions.clear()
		return {"items": layout.items, "regions": layout.regions}
	return {"items": [], "regions": [{
		"x": 0, "y": 0, "width": C.LOGICAL_SIZE.x, "height": C.LOGICAL_SIZE.y,
		"key": -5, "repeats": 1,
	}]}


static func title_layout(selection: int, opening: int, highlight: int) -> Dictionary:
	var items: Array[Dictionary] = []
	var regions: Array[Dictionary] = []
	if opening < 2:
		return {"items": items, "regions": regions}

	var interactive := opening >= 7
	var spread := 100
	match opening:
		3: spread = 40
		4: spread = 120
		5: spread = 90
		6: spread = 110
	var first_index := 4
	if opening == 2:
		first_index = 0
	for index in range(first_index, -1, -1):
		var center_y := 120
		if opening != 2:
			center_y += int(float(spread * (63 + 28 * index - 120)) / 100.0)
		var active := interactive and selection == index
		# 源码 `*p_n2` 每帧加一；`Prime_Title_DrawItem` 只处理 n2=0..3，之后不画。
		var flash := -1
		if active and highlight < 4:
			flash = highlight

		var offset := 11
		if active:
			match highlight:
				0: offset = 8
				1: offset = 12
				2: offset = 10
				_: offset = 12
		var y := center_y - offset
		var opacity := 1.0
		if opening == 2:
			opacity = 0.5
		var image := 1
		if active and highlight >= 2:
			image = 0
		items.append({
			"x": 200,
			"y": y,
			"index": index,
			"selected": active,
			"text_id": C.TITLE_TEXT_IDS[index],
			"opacity": opacity,
			# 源码：n2<=1 用底条 frame 1（文字 0x7B7B7B），n2>=2 才切 frame 0（白字）。
			"image": image,
			"flash_phase": flash,

		})
		if interactive:
			var key: int = TouchCode.Pad.DOWN
			var repeats := absi(index - selection)
			if index == selection:
				key = TouchCode.Key.OK
				repeats = 1
			elif index < selection:
				key = TouchCode.Pad.UP
			regions.append({
				"x": 150,
				"y": y - 3,
				"width": 100,
				"height": 29,
				"key": key,
				"repeats": repeats,
			})
	return {"items": items, "regions": regions}


func dispatch(context: RefCounted, key: int) -> void:
	if not menu_open:
		if key != 0:
			menu_open = true
			selected = 0
			skip_entrance = false
			menu_interactive = false
			context._pending_effects.append({"kind": "title-music"})
	elif not menu_interactive:
		return
	elif key == TouchCode.Key.OK:
		if selected == 1:
			context._reset_page_state()
			context.scene = C.SETTINGS
			context._pending_effects.append({"kind": "audio-stop-all", "release": true})
			context.settings_selected = 0
			context.window_state = WindowPhase.BAR_FADED
			context.modal_state = 0
			context._clear_input()
			context._pending_effects.append({"kind": "scene-change", "from": C.TITLE, "to": C.SETTINGS})
		elif selected == 0:
			context._reset_page_state()
			context.scene = C.SAVE_SELECT
			context.save_slot_selected = _default_save_slot(context)
			context.slot_substate = 0
			context.window_state = WindowPhase.BAR_FADED
			context.modal_state = 0
			context._clear_input()
			context._pending_effects.append({"kind": "scene-change", "from": C.TITLE, "to": C.SAVE_SELECT})
		elif selected in [2, 3]:
			var target: int = C.TITLE_TARGETS[selected]
			if not context._pages.has(target):
				push_error("Prime page resource is unavailable for scene %d." % target)
				return
			context._reset_page_state()
			context.scene = target
			context._pending_effects.append({"kind": "audio-stop-all", "release": true})
			context.page_index = 0
			context.page_scroll = 0
			context.window_state = WindowPhase.BAR_FADED
			context.modal_state = 0
			context._clear_input()
			context._pending_effects.append({"kind": "scene-change", "from": C.TITLE, "to": context.scene})
		elif selected in [4, 6, 7]:
			var target: int = C.ZONE
			if selected == 4:
				target = C.NETWORK
			elif selected == 6:
				target = C.PRESENT
			if not context._notices.has(target):
				push_error("Prime notice resource is unavailable for scene %d." % target)
				return
			context._reset_page_state()
			context.scene = target
			context._pending_effects.append({"kind": "audio-stop-all", "release": true})
			context.window_state = WindowPhase.BAR_FADED
			context.modal_state = 0
			context.modal_selection = 0
			if target == C.NETWORK:
				context.save_slot_selected = _default_save_slot(context)
				context.network_selected = 0
				context.network_slot_page = false
				context.network_menu_open = false
				context.network_battle_zone = false
				context.network_battle_selected = 0
				context.network_battle_stats.clear()
				context.network_detail = false
				context.network_detail_action.clear()
				context.network_action_confirming = false
				context.network_request_pending = false
				context.network_entry_request = false
				context.network_result = {}
				context.market_runtime.reset()

				context.island_runtime.reset()
				context.modal_state = 0
				context.network_runtime.network_mail_open = false
				context.network_runtime.network_mail_selected = 0
			context._clear_input()
			context._pending_effects.append({"kind": "scene-change", "from": C.TITLE, "to": context.scene})
	elif key == TouchCode.Pad.UP or key == TouchCode.Pad.DOWN:
		var step := 1
		if key == TouchCode.Pad.UP:
			step = 4
		selected = posmod(selected + step, C.TITLE_TARGETS.size())


static func _default_save_slot(context: RefCounted) -> int:
	if context.save_slots[1] and not context.save_slots[0]:
		return 1
	return 0
