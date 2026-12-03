extends "res://tests/unit/gut_case.gd"

## 战斗系统菜单 (Battle_Clear)：战门一开就要把列表、环境设定与说明页的图元一次建好；
## 环境设定页是组合页（根 Control + 内部 `window`），系统菜单要拿 `$Settings.window` 做窗口操作。

const SysMenuScene = preload("res://game/battle/presentation/sys_menu/sys_menu.tscn")


func test_configure_builds_the_help_page() -> void:
	var assets := get_node("/root/AssetCatalog")
	var menu: Control = SysMenuScene.instantiate()
	add_child_autofree(menu)
	assert_true(menu.configure(assets), "系统菜单建档失败：%s" % str(menu.get("last_error")))
	assert_true(menu.get_node("Settings").visible == false, "建档不把子窗直接翻开")


func test_help_navigation_buttons() -> void:
	var menu: Control = SysMenuScene.instantiate()
	add_child_autofree(menu)
	assert_true(menu.configure(AssetCatalog))
	menu.open(2)
	await get_tree().create_timer(0.25).timeout
	menu.handle_key("Enter")
	await get_tree().create_timer(0.5).timeout
	assert_eq(menu.page, menu.Page.METHOD)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = Vector2(305, 120)
		event.global_position = event.position
		get_tree().root.push_input(event, true)
	assert_eq(menu._help_index, 1, "点击战斗帮助页的角标只翻一页")
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = Vector2(289, 215)
		event.global_position = event.position
		get_tree().root.push_input(event, true)
	await get_tree().create_timer(0.5).timeout
	assert_eq(menu.page, menu.Page.CLEAR, "点击 BACK 返回战斗菜单")
