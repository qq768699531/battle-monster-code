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
