extends "res://tests/unit/gut_case.gd"

const FIELD_TOUCH_SCENE = preload("res://game/field/runtime/touch_controls/touch_controls.tscn")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")


func _mouse(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	get_tree().root.push_input(event, true)


func _panel() -> Node2D:
	var controls: Node2D = FIELD_TOUCH_SCENE.instantiate()
	add_child_autofree(controls)
	controls.present(TouchControls.Style.FIELD_WILD, 0)
	return controls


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

## 抬起事件丢失（页面被收起／`process_mode` 关掉时）不能让面板一直卡在「按住」：
## 下一次按下要自愈，并且仍然报出键码，否则玩家会觉得点一次之后面板就死了。
func test_lost_release_does_not_wedge_the_panel() -> void:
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

