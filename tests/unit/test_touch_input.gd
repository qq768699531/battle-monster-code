extends "res://tests/unit/gut_case.gd"

## 触控面板：方向盘按触点取四向、按钮按下／抬起报键、抬起丢失后自愈，以及全局触控反馈的首帧。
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


func _press(controls: Node2D, control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = control.size * 0.5
	event.device = 0
	controls._on_control_input(event, control)


func _release(controls: Node2D, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	event.position = point
	event.device = 0
	controls._input(event)


func test_touch_feedback_draws_first_frame() -> void:
	await get_tree().process_frame
	var feedback := get_tree().root.get_node("NativeTouchFeedback")
	feedback.set_process(false)
	_mouse(Vector2(50, 60), true)
	var effect: Dictionary = feedback._effects.back()
	assert_true(effect.frame == 4 and effect.sprites[0].visible and
		effect.sprites[0].texture.get_size() == Vector2(46, 45),
		"global touch feedback draws the native first frame at the press point")
	_mouse(Vector2(50, 60), false)
	feedback._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)


## 面板是真实控件：方向盘按触点方位取四向、其它按钮用自己的 `key`，没有坐标命中表。
func test_pad_maps_points_to_directions() -> void:
	var controls := _panel()
	var pad: Control = controls.get_node("Pad")
	assert_eq([controls.key_at(pad, Vector2(83, 40)), controls.key_at(pad, Vector2(30, 10))],
		[TouchCode.Pad.RIGHT, TouchCode.Pad.UP], "方向盘按触点方位给四向键")
	var ok: Control = controls.get_node("Confirm")
	assert_eq(controls.key_at(ok, Vector2(20, 20)), int(ok.get("key")),
		"普通按钮用自己的 `key`")


## 按下报 key_pressed，抬起报 key_released（野外靠这两个信号开始/结束按住的方向）。
func test_press_and_release_emit_keys() -> void:
	var controls := _panel()
	var pad: Control = controls.get_node("Pad")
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
	var menu: Control = controls.get_node("Menu")
	var clear: Control = controls.get_node("Clear")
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
	var menu: Control = controls.get_node("Menu")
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
	var pad: Control = controls.get_node("Pad")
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
	var menu: Control = controls.get_node("Menu")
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
	var pad: Control = controls.get_node("Pad")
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
