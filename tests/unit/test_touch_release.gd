extends "res://tests/unit/gut_case.gd"

## 面板按钮是点按：按下只画按下态，**正确的抬起**（同一次按下、还在同一颗控件里）才报键；
## 没有 checked／保持状态，抬起后一律回 idle。MENU 与 CLR 同键码，只点亮手指下那颗。

const TouchScene = preload("res://game/field/runtime/touch_controls/touch_controls.tscn")


func _panel() -> Node2D:
	var controls: Node2D = TouchScene.instantiate()
	add_child_autofree(controls)
	controls.present(39, 0)  # PAD|BACK|OK|MENU 的位：让两种面板键都可见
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


func test_press_paints_and_correct_release_reports_the_key() -> void:
	var controls := _panel()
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
	var controls := _panel()
	var menu: Control = controls.get_node("Menu")
	var pressed: Array = []
	controls.key_pressed.connect(func(key: int) -> void: pressed.append(key))
	_press(controls, menu)
	_release(controls, Vector2(5, 5))
	await get_tree().process_frame
	assert_eq(pressed, [], "抬手点已经不在按钮里：不触发")
	assert_false(bool(menu.get("_pressed")), "按下态照样清掉")


func test_lost_release_does_not_wedge_the_panel() -> void:
	var controls := _panel()
	var menu: Control = controls.get_node("Menu")
	var pressed: Array = []
	controls.key_pressed.connect(func(key: int) -> void: pressed.append(key))
	_press(controls, menu)
	_press(controls, menu)
	_release(controls, menu.get_global_rect().get_center())
	await get_tree().process_frame
	assert_eq(pressed, [int(menu.get("key"))], "上一次的抬起丢了也不影响下一次点按")
