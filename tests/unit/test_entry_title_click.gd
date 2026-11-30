extends "res://tests/unit/gut_case.gd"

## 标题页第一次点击就开菜单：命中区由运行时产出、entry 绑到按钮池，一次真实点按下+抬起即可。

const MainScene = preload("res://main.tscn")


func test_first_title_click_opens_the_menu() -> void:
	var main: Node2D = MainScene.instantiate()
	add_child_autofree(main)
	await get_tree().process_frame
	var runtime = main.get("_runtime")
	runtime.scene = 10
	runtime.menu_open = false
	var pool: Control = main.get_node("PrimeView/RegionButtons")
	for _frame in range(40):
		await get_tree().process_frame
		var ready := false
		for button: Button in pool.get_children():
			if button.visible and button.get_global_rect() == Rect2(0, 0, 400, 240):
				ready = true
		if ready:
			break
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = Vector2(200, 120)
		event.global_position = Vector2(200, 120)
		get_viewport().push_input(event)
	for _frame in range(20):
		await get_tree().process_frame
		if bool(runtime.menu_open):
			break
	assert_true(bool(runtime.menu_open), "标题页第一次点击就应打开菜单")
