extends "res://tests/unit/gut_case.gd"

## 回归：完整启动流程（欢迎页确定 → LOGO → 标题）走到标题页后，
## **一次**鼠标点击就要打开主菜单。命中区由运行时产出（`paint.regions`），
## entry 绑定到按钮池，走的是和真机一样的 GUI 拣选路径。

const MainScene = preload("res://main.tscn")

func _click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		get_viewport().push_input(event)

func _visible_buttons(main: Node2D) -> Array:
	var pool: Control = main.get_node("PrimeView/RegionButtons")
	var result: Array = []
	for button: Button in pool.get_children():
		if button.visible:
			result.append(button)
	return result

func test_natural_boot_click_at_title() -> void:
	var main: Node2D = MainScene.instantiate()
	add_child_autofree(main)
	await get_tree().process_frame
	var runtime = main.get("_runtime")
	for _frame in range(1400):
		await get_tree().process_frame
		runtime = main.get("_runtime")
		if float(runtime.startup_elapsed_ms) > 3200.0:
			break
	var buttons := _visible_buttons(main)
	_click((buttons[0] as Button).get_global_rect().get_center() if not buttons.is_empty() else Vector2(200, 162))
	print("PROBE clicked welcome, scene=", int(runtime.scene))
	for _frame in range(1600):
		await get_tree().process_frame
		runtime = main.get("_runtime")
		if int(runtime.scene) == 10:
			break
	print("PROBE at_title scene=", int(runtime.scene))
	buttons = _visible_buttons(main)
	print("PROBE title_buttons=", buttons.size())
	_click(Vector2(200, 120))
	for _frame in range(60):
		await get_tree().process_frame
		runtime = main.get("_runtime")
		if bool(runtime.menu_open):
			break
	print("PROBE after_click menu_open=", bool(runtime.menu_open))
	assert_true(bool(runtime.menu_open), "自然启动后标题页一次点击应开菜单")
