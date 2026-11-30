extends "res://tests/unit/gut_case.gd"

## 野外列表页（精灵管理所／公会／商店）都继承 `field_window`：`Body` 由基类 `_ready` 挂进窗口内容区一次。
## 子页若在 `super()` 前又 `set_content($Body)`，`$Body` 已被搬走，基类拿到 null 会崩在 `get_parent()`。

const PAGES := [
	"res://game/field/monsters/monster_menu/monster_menu.tscn",
	"res://game/field/guild/guild_menu/guild_menu.tscn",
	"res://game/field/shops/shop_list/shop_list.tscn",
	"res://game/field/shops/shop_goods/shop_goods.tscn",
	"res://game/field/shops/food_shop/food_shop.tscn",
]


func test_body_is_mounted_once() -> void:
	var results: Array = []
	for path: String in PAGES:
		var page: Control = load(path).instantiate()
		add_child(page)
		await get_tree().process_frame
		results.append([page.body != null, page.window.get_node_or_null("Content/Body") != null])
		page.queue_free()
		await get_tree().process_frame
	assert_eq(results, [[true, true], [true, true], [true, true], [true, true], [true, true]],
		"五个野外窗口页的 Body 只挂一次，且落在窗口内容区")
