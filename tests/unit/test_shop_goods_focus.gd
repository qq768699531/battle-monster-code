extends "res://tests/unit/gut_case.gd"

## 商店买/卖页的进入焦点：与菜单物品栏一致，先落在类型选择（页签行），
## 按 ↓ 才进具体栏位；←/→ 在页签行换货架组。

const ShopScene = preload("res://game/field/shops/shop_goods/shop_goods.tscn")
const TypedItemGrid = preload("res://engine/ui/typed_item_grid/typed_item_grid.gd")


class FakeStory extends RefCounted:
	var progress: Dictionary

	func _init() -> void:
		# 97 号地图的装备店有两档（装备组 1、技能书组 3），货架来自当日库存。
		progress = {"mapId": 97, "inventory": {}, "parameter": {"moneyBalance": 500},
			"islandStock": {"equipment": [2000, 2002], "books": [4000, 4001]}}


func _opened() -> Control:
	var page: Control = ShopScene.instantiate()
	get_tree().root.add_child(page)
	page.call("present", FakeStory.new(), get_node("/root/AssetCatalog"), 0, 1)
	# 开窗动画期间页面会先吃掉按键（原生同理），等它放完再测焦点。
	for _index in range(60):
		if not page.window.is_transitioning():
			break
		await get_tree().process_frame
	return page


func test_shop_page_opens_on_the_type_tabs() -> void:
	var page: Control = await _opened()
	var grid: Control = page.get_node("Window/Content/Body/Grid")
	assert_eq(int(grid.zone), 0, "进页焦点在类型选择上")
	assert_eq(int(grid.category), 0, "默认第一档（装备）")
	assert_false(bool(grid.slot_grid.focus_enabled), "还没进栏位，格子不画选中框")
	page.free()


func test_down_enters_the_shelf_and_left_right_reach_the_other_type() -> void:
	var page: Control = await _opened()
	var grid: Control = page.get_node("Window/Content/Body/Grid")
	assert_true(page.call("handle_key", "ArrowDown"), "↓ 归页面处理")
	assert_eq(int(grid.zone), 1, "↓ 进入具体栏位")
	assert_true(bool(grid.slot_grid.focus_enabled), "进栏位后格子才画选中框")
	# 回到页签行再换档（原生里页签行才是换档的地方）。
	page.call("handle_key", "Escape")
	assert_eq(int(grid.zone), 0, "Esc 回到页签行")
	assert_true(page.call("handle_key", "ArrowRight"), "→ 归页面处理")
	assert_eq(int(grid.category), 1, "→ 换到第二档（技能书）")
	page.free()
