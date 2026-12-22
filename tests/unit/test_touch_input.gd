extends "res://tests/unit/gut_case.gd"

## 触控面板：方向盘按触点取四向、按钮按下／抬起报键、按住时转向、抬起丢失后自愈，
## 以及全局触控反馈的首帧。
## 原先抬起规则单独放在 `test_touch_release.gd`，与被测的是同一份 `touch_controls`，这里并成一份。

const FIELD_TOUCH_SCENE = preload("res://game/field/runtime/touch_controls/touch_controls.tscn")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
## PAD|BACK|OK|MENU 的位：让方向盘与 MENU／CLR 两种键都可见。
const PANEL_WITH_MENU_KEYS := 39


func _mouse(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	get_tree().root.push_input(event, true)


func _panel(style := TouchControls.Style.FIELD_WILD) -> Node2D:
	var controls: Node2D = FIELD_TOUCH_SCENE.instantiate()
	add_child_autofree(controls)
	controls.present(style, 0)
	return controls


func test_direction_pad_hit_area_follows_style_mask() -> void:
	var controls := _panel(TouchControls.Mask.OK | TouchControls.Mask.BACK)
	assert_false(controls.get_node("InteractionLayer/Pad").visible)
	controls.present(TouchControls.Style.PAD_KEYS, 0)
	assert_true(controls.get_node("InteractionLayer/Pad").visible)


func _press(controls: Node2D, control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = control.size * 0.5
	event.device = 0
	controls._on_control_input(event, control)


## 键事件按发生顺序记成 `[pressed|released, key]`：换向时报键的先后决定野外跑步状态能不能保住。
func _key_log(controls: Node2D) -> Array:
	var log: Array = []
	controls.key_pressed.connect(func(key: int) -> void: log.append(["pressed", key]))
	controls.key_released.connect(func(key: int) -> void: log.append(["released", key]))
	return log


func _release(controls: Node2D, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	event.position = point
	event.device = 0
	controls._input(event)


## 真实路由的触摸事件：位置是视口坐标，由 GUI 自己分发到指针下的控件。
func _touch(point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 0
	event.pressed = pressed
	event.position = point
	get_tree().root.push_input(event, true)


func _drag(point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = 0
	event.position = point
	get_tree().root.push_input(event, true)


func _motion(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	get_tree().root.push_input(event, true)


func test_touch_feedback_draws_first_frame() -> void:
	await get_tree().process_frame
	var feedback := get_tree().root.get_node("NativeTouchFeedback")
	_mouse(Vector2(50, 60), true)
	var effect: Node2D = feedback._effects.back()
	effect.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var frame: Sprite2D = effect.get_node("Touch/Layer000")
	var extra_layers: Node2D = effect.get_node("Touch/FeedbackLayers")
	assert_true(effect.position == Vector2(50, 60) and frame.visible and
		frame.texture.get_size() == Vector2(46, 45),
		"global touch feedback draws the native first frame at the press point")
	assert_true(extra_layers.visible and extra_layers.get_child_count() == 3,
		"首拍同时显示另外三个原生图层")
	effect.player.advance(0.05)
	assert_eq(frame.texture.get_size(), Vector2(20, 20), "第二拍显示末帧")
	assert_false(extra_layers.visible)
	effect.player.advance(0.05)
	assert_false(effect.visible, "播放结束后隐藏")
	effect.show()
	effect.player.play(&"action_000")
	effect.player.advance(0.0)
	assert_eq(frame.texture.get_size(), Vector2(46, 45))
	assert_false(extra_layers.visible, "普通动画不显示反馈专用图层")
	_mouse(Vector2(50, 60), false)
	feedback._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)


func test_touch_feedback_drag_capacity_and_speed() -> void:
	var feedback := get_tree().root.get_node("NativeTouchFeedback")
	feedback._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	feedback.frame_interval_ms = 100
	feedback._accept_position(Vector2(50, 60), false)
	feedback._accept_position(Vector2(57, 67), true)
	assert_eq(feedback._effects.size(), 1, "七像素内的拖动不新建触环")
	for x in [58, 66, 74, 82]:
		feedback._accept_position(Vector2(x, 60), true)
	assert_eq(feedback._effects.size(), 4, "环形容量保持四个")
	var effect: Node2D = feedback._effects.back()
	effect.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	effect.player.advance(0.1)
	var frame: Sprite2D = effect.get_node("Touch/Layer000")
	assert_eq(frame.texture.get_size(), Vector2(20, 20), "速度档位改变原生拍间隔")
	var batch: Array = feedback._effects.duplicate()
	effect.player.advance(0.1)
	assert_true(feedback._effects.is_empty())
	await get_tree().process_frame
	assert_false(batch.any(func(node): return is_instance_valid(node)))
	feedback.frame_interval_ms = feedback.DEFAULT_FRAME_INTERVAL_MS


## 面板是真实控件：方向盘按触点方位取四向、其它按钮用自己的 `key`，没有坐标命中表。
func test_pad_maps_points_to_directions() -> void:
	var controls := _panel()
	var pad: Control = controls.get_node("InteractionLayer/Pad")
	assert_eq([controls.key_at(pad, Vector2(83, 40)), controls.key_at(pad, Vector2(30, 10))],
		[TouchCode.Pad.RIGHT, TouchCode.Pad.UP], "方向盘按触点方位给四向键")
	var ok: Control = controls.get_node("InteractionLayer/Confirm")
	assert_eq(controls.key_at(ok, Vector2(20, 20)), int(ok.get("key")),
		"普通按钮用自己的 `key`")


func test_noninteractive_panel_does_not_dispatch_mouse_or_touch() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var controls: Node2D = FIELD_TOUCH_SCENE.instantiate()
	controls.set_interactive(false)
	viewport.add_child(controls)
	controls.present(TouchControls.Style.PAD_KEYS, 0)
	var extras := Node2D.new()
	viewport.add_child(extras)
	controls.set_extra_buttons(extras)
	var pressed: Array[int] = []
	controls.key_pressed.connect(func(key: int) -> void: pressed.append(key))
	await get_tree().process_frame
	var point: Vector2 = controls.get_node("InteractionLayer/Clear").get_global_rect().get_center()
	for touch in [false, true]:
		for down in [true, false]:
			if touch:
				var event := InputEventScreenTouch.new()
				event.position = point
				event.pressed = down
				viewport.push_input(event, true)
			else:
				var event := InputEventMouseButton.new()
				event.position = point
				event.global_position = point
				event.button_index = MOUSE_BUTTON_LEFT
				event.pressed = down
				viewport.push_input(event, true)
		await get_tree().process_frame
	assert_eq(pressed, [], "仅用于绘制的面板不能响应鼠标或触摸")
	controls.set_interactive(true)
	var motion := InputEventMouseMotion.new()
	motion.position = point
	viewport.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		viewport.push_input(event, true)
	await get_tree().process_frame
	assert_eq(pressed, [TouchCode.Key.BACK], "重新启用后 CLR 仍可使用")


## 按下报 key_pressed，抬起报 key_released（野外靠这两个信号开始/结束按住的方向）。
func test_press_and_release_emit_keys() -> void:
	var controls := _panel()
	var pad: Control = controls.get_node("InteractionLayer/Pad")
	var pressed: Array = []
	var released: Array = []
	controls.key_pressed.connect(func(key: int) -> void: pressed.append(key))
	controls.key_released.connect(func(key: int) -> void: released.append(key))
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(83, 40)
	controls._on_control_input(event, pad)
	controls._release_pointer()
	assert_eq([pressed, released], [[TouchCode.Pad.RIGHT], [TouchCode.Pad.RIGHT]],
		"按下与抬起各报一次同一个键")


## 面板按钮是点按：按下只画按下态，**正确的抬起**（同一次按下、还在同一颗控件里）才报键；
## 没有 checked／保持状态，抬起后一律回 idle。MENU 与 CLR 同键码，只点亮手指下那颗。
func test_press_paints_and_correct_release_reports_the_key() -> void:
	var controls := _panel(PANEL_WITH_MENU_KEYS)
	var menu: Control = controls.get_node("InteractionLayer/Menu")
	var clear: Control = controls.get_node("InteractionLayer/Clear")
	var pressed: Array = []
	controls.key_pressed.connect(func(key: int) -> void: pressed.append(key))
	assert_eq(int(menu.get("key")), int(clear.get("key")), "MENU 与 CLR 共用 -16")
	_press(controls, menu)
	assert_true(bool(menu.get("_pressed")), "按下只画按下态")
	assert_false(bool(clear.get("_pressed")), "同键码的另一颗不跟着点亮")
	assert_eq(pressed, [], "按下不触发后续事件")
	_release(controls, menu.get_global_rect().get_center())
	await get_tree().process_frame
	assert_eq(pressed, [int(menu.get("key"))], "抬起画面画出去之后才报键")
	assert_false(bool(menu.get("_pressed")), "抬起后回 idle，没有保持")


func test_release_outside_the_control_does_not_report() -> void:
	var controls := _panel(PANEL_WITH_MENU_KEYS)
	var menu: Control = controls.get_node("InteractionLayer/Menu")
	var pressed: Array = []
	controls.key_pressed.connect(func(key: int) -> void: pressed.append(key))
	_press(controls, menu)
	_release(controls, Vector2(5, 5))
	await get_tree().process_frame
	assert_eq(pressed, [], "抬手点已经不在按钮里：不触发")
	assert_false(bool(menu.get("_pressed")), "按下态照样清掉")


## 抬起事件丢失（页面被收起／`process_mode` 关掉时）不能让面板一直卡在「按住」。
## 方向盘是按住走：下一次按下自愈后要重新报键，否则玩家会觉得点一次之后面板就死了。
func test_lost_release_on_the_pad_still_reports_the_next_press() -> void:
	var controls := _panel()
	var pad: Control = controls.get_node("InteractionLayer/Pad")
	var pressed: Array = []
	controls.key_pressed.connect(func(key: int) -> void: pressed.append(key))
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(83, 40)
	controls._on_control_input(event, pad)
	controls._on_control_input(event, pad)
	assert_eq(pressed, [TouchCode.Pad.RIGHT, TouchCode.Pad.RIGHT],
		"没有收到抬起时，下一次按下仍能报键")


## 普通按钮走的是「抬起才报」：丢掉的那次抬起只清状态，不会在自愈时补报一次，
## 下一次正确的抬起仍然只报一个键。
func test_lost_release_on_a_button_does_not_double_report() -> void:
	var controls := _panel(PANEL_WITH_MENU_KEYS)
	var menu: Control = controls.get_node("InteractionLayer/Menu")
	var pressed: Array = []
	controls.key_pressed.connect(func(key: int) -> void: pressed.append(key))
	_press(controls, menu)
	_press(controls, menu)
	_release(controls, menu.get_global_rect().get_center())
	await get_tree().process_frame
	assert_eq(pressed, [int(menu.get("key"))], "上一次的抬起丢了也不影响下一次点按")


## 面板只是隐藏（页面切换）时不替用户松开：手指还没抬，按住状态要保留；
## 真正的抬起由 `_input` 送来（页面隐藏时它照样收鼠标事件）。
func test_hiding_the_panel_keeps_the_pointer_until_release() -> void:
	var controls := _panel()
	var pad: Control = controls.get_node("InteractionLayer/Pad")
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(83, 40)
	controls._on_control_input(event, pad)
	assert_ne(controls.held_key, 0, "按下后面板处于按住状态")
	controls.hide()
	assert_ne(controls.held_key, 0, "面板隐藏不替用户松开")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.device = 0
	controls._input(release)
	assert_eq(controls.held_key, 0, "抬手后按住状态复原")


## 按住不放要能转向：指针在面板里换到别的方向，**先按下新键再松开旧键**（鼠标与触屏同一条路）。
## 顺序是接口契约：野外走位的方向栈一旦清空就把跑步状态清掉，先按新的才不会跑着换向掉回走。
## 这里用真实触摸事件而不是直调 `_on_control_input`：按在右箭头的贴图上必须落到 `Pad` 的
## 命中区，否则拖动事件会被那颗箭头锁住（鼠标／触控的拖动只发给按下时那颗），拖到上箭头
## 上也换不了向。
func test_touch_drag_turns_while_held() -> void:
	await get_tree().process_frame
	var controls := _panel()
	assert_eq([(controls.get_node("InteractionLayer/Right") as Control).mouse_filter,
		(controls.get_node("InteractionLayer/Pad") as Control).mouse_filter],
		[Control.MOUSE_FILTER_IGNORE, Control.MOUSE_FILTER_STOP], "方向键只是贴图，命中区在 Pad 上")
	var log := _key_log(controls)
	_touch(Vector2(83, 190), true)
	_drag(Vector2(50, 157))
	assert_eq(log, [["pressed", TouchCode.Pad.RIGHT], ["pressed", TouchCode.Pad.UP],
		["released", TouchCode.Pad.RIGHT]],
		"按住拖到上半边：先按下上，再松开右")
	_touch(Vector2(50, 157), false)
	assert_eq([log, controls.held_key], [[["pressed", TouchCode.Pad.RIGHT], ["pressed", TouchCode.Pad.UP],
		["released", TouchCode.Pad.RIGHT], ["released", TouchCode.Pad.UP]], 0],
		"抬起收尾当前方向，面板不留按住态")


## 鼠标按住不放同样要能转向（真实事件路由，不是直调）：拖动只发给按下时那颗控件，
## 所以按住期间的方向必须由 `Pad` 按指针位置重算。
func test_mouse_drag_turns_while_held() -> void:
	await get_tree().process_frame
	var controls := _panel()
	var log := _key_log(controls)
	_mouse(Vector2(20, 190), true)
	_motion(Vector2(83, 190))
	assert_eq(log, [["pressed", TouchCode.Pad.LEFT], ["pressed", TouchCode.Pad.RIGHT],
		["released", TouchCode.Pad.LEFT]],
		"按住拖到右半边：先按下右，再松开左")
	_mouse(Vector2(83, 190), false)
	assert_eq([log, controls.held_key], [[["pressed", TouchCode.Pad.LEFT], ["pressed", TouchCode.Pad.RIGHT],
		["released", TouchCode.Pad.LEFT], ["released", TouchCode.Pad.RIGHT]], 0],
		"抬起收尾当前方向")


## 按住时拖出方向盘：方向**不松开**，点亮态也保持（原生拖动点命中不到任何响应区时一个键都不发）；
## 拖回来落进左半边才换向；抬手只收尾当前方向，不补报第二次。
func test_held_direction_survives_leaving_the_pad() -> void:
	var controls := _panel()
	var pad: Control = controls.get_node("InteractionLayer/Pad")
	var log := _key_log(controls)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.device = 0
	press.position = Vector2(86, 53)
	controls._on_control_input(press, pad)
	var out := InputEventMouseMotion.new()
	out.device = 0
	out.position = Vector2(-20, 53)
	controls._on_control_input(out, pad)
	assert_eq([log, controls.held_key, (controls.get_node("InteractionLayer/Right") as Control).get("_pressed")],
		[[["pressed", TouchCode.Pad.RIGHT]], TouchCode.Pad.RIGHT, true], "拖出响应区仍保持按下")
	var back := InputEventMouseMotion.new()
	back.device = 0
	back.position = Vector2(20, 53)
	controls._on_control_input(back, pad)
	assert_eq(log, [["pressed", TouchCode.Pad.RIGHT], ["pressed", TouchCode.Pad.LEFT],
		["released", TouchCode.Pad.RIGHT]], "拖进左半边才换向")
	controls._release_pointer()
	assert_eq([log, controls.held_key], [[["pressed", TouchCode.Pad.RIGHT], ["pressed", TouchCode.Pad.LEFT],
		["released", TouchCode.Pad.RIGHT], ["released", TouchCode.Pad.LEFT]], 0],
		"抬起只收尾当前方向")
