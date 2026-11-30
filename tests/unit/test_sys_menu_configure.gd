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
