extends "res://tests/unit/gut_case.gd"

## 标题页「TOUCH THE SCREEN」的命中区：整屏任意点都能开菜单；开／关菜单来回切也要对。

const MainScene = preload("res://main.tscn")
const TouchCode = preload("res://engine/ui/touch_code/touch_code.gd")


func _click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		get_viewport().push_input(event)


func _full_screen_ready(main: Node2D) -> bool:
	var pool: Control = main.get_node("PrimeView/RegionButtons")
	var visible: Array = []
	for button: Button in pool.get_children():
		if button.visible:
			visible.append(button.get_global_rect())
	return visible.size() == 1 and visible[0] == Rect2(0, 0, 400, 240)


func test_any_point_at_title_opens_the_menu() -> void:
	var main: Node2D = MainScene.instantiate()
	add_child_autofree(main)
	await get_tree().process_frame
	var runtime = main.get("_runtime")
	runtime.scene = 10
	runtime.menu_open = false
	for _frame in range(40):
		await get_tree().process_frame
		if _full_screen_ready(main):
			break
	assert_true(_full_screen_ready(main), "标题页命中区是整屏一块")
	for point: Vector2 in [Vector2(2, 2), Vector2(398, 238), Vector2(200, 215), Vector2(120, 60), Vector2(200, 120)]:
		_click(point)
		for _frame in range(20):
			await get_tree().process_frame
			if bool(runtime.menu_open):
				break
		assert_true(bool(runtime.menu_open), "点 %s 也要能开菜单" % point)
		# 用运行时的 BACK 关菜单（和真机一样走状态机），等命中区恢复整屏。
		runtime.key_down(TouchCode.Key.BACK)
		for _frame in range(40):
			await get_tree().process_frame
			if not bool(runtime.menu_open) and _full_screen_ready(main):
				break
		assert_true(_full_screen_ready(main), "菜单关掉后命中区恢复整屏")
