extends RefCounted
## 标题主菜单的状态机。

const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const WindowPhase = preload("res://engine/ui/window_transition/window_transition.gd").BoxPhase

var menu_open := false
var selected := 0
## 菜单入场已走的时间（秒）。原生按 50 ms 一步放菜单项，这里把它当时间轴：帧号不再保存，
## 每次绘制由时间算出当前这一步，任何一帧掉帧都不会改变节奏。
var menu_time_s := 0.0
## 进入标题页后的累计时间（秒）：TOUCH THE SCREEN 的淡入淡出节奏用它。
var title_time_s := 0.0
## 选中项的弹跳／闪光已经走了多久（秒）：换选项、打开菜单、从子页回标题都清零；原生按 50 ms 一步。
var bounce_time_s := 0.0

## 原生 `Prime_Title_DrawItem` 的入场节奏：一步 50 ms，第 7 步起可交互。
const MENU_STEP_S := FramePacing.NATIVE_FRAME_SECONDS
const MENU_INTERACTIVE_STEP := 7


## 返回「跳过入场」状态：从子页／野外回到标题时菜单已经开着，不该再播一遍入场
## （原生 `PrimeCanvas_SetNext` 对「进入 11–18」与「从 11–18 回 10」都把展开计数置 99）。
## 但选中项的弹跳／闪光计数要归零：同一函数清 `run_counter+4`（外层同样清 `+0…+4`），
## 所以返回后选中那颗按钮仍会弹一下、再闪四帧，不是整屏一动不动。
## 跳过入场后直接落在可交互那一步之后：0.35 s 正好压在步边界上，浮点除回来是 6.999…，
## 会被截成第 6 步（按钮还差 10% spread）。多走一步不影响画面，但不会再差一帧。
func skip_menu_entrance() -> void:
	menu_time_s = MENU_STEP_S * (MENU_INTERACTIVE_STEP + 1)
	bounce_time_s = 0.0


func prepare_paint(_context: RefCounted, delta: float) -> Dictionary:
	title_time_s += delta
	if menu_open:
		menu_time_s += delta
		var opening := clampi(int(menu_time_s / MENU_STEP_S), 0, 99)
		# 高亮计数先取用再自增：原生 `Prime_Title_DrawMenu` 用 `*p_n2` 画这一帧，到 default
		# 分支末尾才 `++*p_n2`，所以归零后的第一帧是第 0 步（弹到最高、闪光第 0 帧）。
		var highlight := int(bounce_time_s / MENU_STEP_S)
		if opening >= MENU_INTERACTIVE_STEP:
			bounce_time_s += delta
		var layout := title_layout(selected, opening, highlight)
		if opening >= 2 and opening < MENU_INTERACTIVE_STEP:
			var next_layout := title_layout(selected, opening + 1, highlight)
			var fraction := clampf(menu_time_s / MENU_STEP_S - float(opening), 0.0, 1.0)
			var eased: float = Tween.interpolate_value(0.0, 1.0, fraction, 1.0,
				Tween.TRANS_SINE, Tween.EASE_IN_OUT)
			for item: Dictionary in layout.items:
				for next_item: Dictionary in next_layout.items:
					if item.index == next_item.index:
						item.y = lerpf(float(item.y), float(next_item.y), eased)
						item.opacity = lerpf(float(item.opacity), float(next_item.opacity), eased)
						break
		return {"items": layout.items, "regions": layout.regions, "title_time_s": title_time_s}
	menu_time_s = 0.0
	return {"items": [], "title_time_s": title_time_s, "regions": [{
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
	var first_index := 0 if opening == 2 else 4
	for index in range(first_index, -1, -1):
		var center_y := 120
		if opening != 2:
			center_y += int(float(spread * (63 + 28 * index - 120)) / 100.0)
		var active := interactive and selection == index
		# 源码 `*p_n2` 每帧加一；`Prime_Title_DrawItem` 只处理 n2=0..3，之后不画。
		var flash := highlight if active and highlight < 4 else -1

		var offset := 11
		if active:
			match highlight:
				0: offset = 8
				1: offset = 12
				2: offset = 10
				_: offset = 12
		var y := center_y - offset
		items.append({
			"x": 200,
			"y": y,
			"index": index,
			"selected": active,
			"text_id": C.TITLE_TEXT_IDS[index],
			"opacity": 0.5 if opening == 2 else 1.0,
			# 源码：n2<=1 用底条 frame 1（文字 0x7B7B7B），n2>=2 才切 frame 0（白字）。
			"image": 0 if active and highlight >= 2 else 1,
			"flash_phase": flash,

		})
		if interactive:
			var key: int = TouchCode.Key.OK if index == selection else (
				TouchCode.Pad.UP if index < selection else TouchCode.Pad.DOWN)
			regions.append({
				"x": 150,
				"y": y - 3,
				"width": 100,
				"height": 29,
				"key": key,
				"repeats": 1 if index == selection else absi(index - selection),
			})
	return {"items": items, "regions": regions}


func dispatch(context: RefCounted, key: int) -> void:
	if not menu_open:
		if key != 0:
			menu_open = true
			selected = 0
			# 原生 `Prime_Title_mKeyPressed` 第 44–45 行：展开计数与高亮计数一起归零。
			menu_time_s = 0.0
			bounce_time_s = 0.0
	elif key == TouchCode.Key.OK:
		if selected == 1:
			context._reset_page_state()
			context.scene = C.SETTINGS
			context._pending_effects.append({"kind": "audio-stop-all", "release": true})
			context.settings_selected = 0
			context.window_state = WindowPhase.BAR_FADED
			context.modal_state = 0
			context._clear_input()
		elif selected == 0:
			context._reset_page_state()
			context.scene = C.SAVE_SELECT
			context.save_slot_selected = 1 if context.save_slots[1] and not context.save_slots[0] else 0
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
			var target := C.NETWORK if selected == 4 else (C.PRESENT if selected == 6 else C.ZONE)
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
				context.save_slot_selected = 1 if context.save_slots[1] and not context.save_slots[0] else 0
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
		selected = posmod(selected + (4 if key == TouchCode.Pad.UP else 1), C.TITLE_TARGETS.size())
		bounce_time_s = 0.0
