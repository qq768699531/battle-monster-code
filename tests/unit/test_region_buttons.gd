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
	assert_eq(pool.get_child_count(), 0, "本帧没有的命中区把按钮清掉（重建让 BaseButton 状态归零）")

## 按下后页面立刻切页：按钮被隐藏，`button_up` 不会再来。池子要补发 released，
## 否则运行时按住键不清、同一个键（同一个菜单项）之后再点会被忽略。
func test_hiding_the_pressed_button_releases_the_key() -> void:
	var pool: Control = POOL.instantiate()
	add_child_autofree(pool)
	var received: Array = []
	var releases: Array = []
	pool.activated.connect(func(key: int, _repeats: int) -> void: received.append(key))
	pool.released.connect(func() -> void: releases.append(true))
	var regions: Array[Dictionary] = [{"x": 0, "y": 0, "width": 40, "height": 20, "key": -5, "repeats": 1}]
	pool.bind(regions)
	var button: Button = pool.get_children()[0]
	button.button_down.emit()
	var empty: Array[Dictionary] = []
	pool.bind(empty)
	assert_eq(releases.size(), 1, "按钮被隐藏时补发一次 released")
	pool.bind(regions)
	button = pool.get_children()[0]
	button.button_down.emit()
	assert_eq(received, [-5, -5], "同一个键再按一次仍然派发")


func test_rebind_during_press_retires_button_until_frame_end() -> void:
	var pool: Control = POOL.instantiate()
	add_child_autofree(pool)
	var regions: Array[Dictionary] = [{"x": 0, "y": 0, "width": 40, "height": 20, "key": -5}]
	pool.bind(regions)
	var old: Button = pool.get_children()[0]
	pool.activated.connect(func(_key: int, _repeats: int) -> void:
		regions[0].key = -6
		pool.bind(regions))
	old.button_down.emit()
	assert_eq(pool.get_child_count(), 1)
	assert_false(old.is_visible_in_tree())
	assert_no_new_orphans()
	await get_tree().process_frame
	assert_false(is_instance_valid(old))
	assert_eq(pool.get_children()[0].get_meta("key"), -6)
