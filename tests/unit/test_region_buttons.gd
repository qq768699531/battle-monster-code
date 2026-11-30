extends "res://tests/unit/gut_case.gd"

## Prime 命中区按钮池：矩形与键码来自页面布局，点击由 Button 报出（不再有坐标判点）。

const POOL = preload("res://engine/ui/region_buttons/region_buttons.tscn")


func test_bind_places_buttons_and_reports_keys() -> void:
	var pool: Control = POOL.instantiate()
	add_child_autofree(pool)
	var received: Array = []
	var releases: Array = []
	pool.activated.connect(func(key: int, repeats: int) -> void: received.append([key, repeats]))
	pool.released.connect(func() -> void: releases.append(true))
	var regions: Array[Dictionary] = [
		{"x": 10, "y": 20, "width": 30, "height": 40, "key": -5, "repeats": 1},
		{"x": 100, "y": 20, "width": 20, "height": 10, "key": -16, "repeats": 2}]
	pool.bind(regions)
	var buttons: Array = pool.get_children()
	buttons[0].button_down.emit()
	buttons[1].button_down.emit()
	buttons[0].button_up.emit()
	assert_eq([buttons[0].position, buttons[0].size],
		[Vector2(10, 20), Vector2(30, 40)], "命中区矩形照搬成按钮的位置与尺寸")
	assert_eq(received, [[-5, 1], [-16, 2]], "按下报出键码与连按次数")
	assert_eq(releases.size(), 1, "松开报一次释放（运行时据此清掉按住的键）")
	var empty: Array[Dictionary] = []
	pool.bind(empty)
	assert_false(buttons[0].visible, "本帧没有的命中区隐藏起来")
