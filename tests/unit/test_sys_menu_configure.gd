extends "res://tests/unit/gut_case.gd"

## 战斗系统菜单 (Battle_Clear)：战门一开就要把列表、环境设定与说明页的图元一次建好；
## 说明页是 `text_page_view`（`configure(catalog, texts: Dictionary)`），参数顺序错了会在开战瞬间抛错。

const SysMenuScene = preload("res://game/battle/presentation/sys_menu/sys_menu.tscn")


func test_configure_builds_the_help_page() -> void:
	var assets := get_node("/root/AssetCatalog")
	var menu: Control = SysMenuScene.instantiate()
	add_child_autofree(menu)
	assert_true(menu.configure(assets), "系统菜单建档失败：%s" % str(menu.get("last_error")))
	var method: Node2D = menu.get_node("Method")
	assert_true(method.messages.size() > 0, "说明页拿到的是文本表而不是 AssetCatalog 对象")
	assert_true(menu.get_node("Settings").visible == false, "建档不把子窗直接翻开")
