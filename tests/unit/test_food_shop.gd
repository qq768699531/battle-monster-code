extends "res://tests/unit/gut_case.gd"

## 原生 `Field_Item_Food_*`：选食谱 → 扣三种材料 + 100 钱 → 产品 +1。
## 合成食谱覆盖制作、余额、材料、空格和两行网格的输入。

const FoodShopScene = preload("res://game/field/shops/food_shop/food_shop.tscn")
const Msg = preload("res://engine/ui/msg/msg.gd")


class FakeStory extends RefCounted:
	var progress: Dictionary

	func _init(money: int, inventory: Dictionary) -> void:
		progress = {"parameter": {"moneyBalance": money}, "inventory": inventory.duplicate()}

	func _add_inventory_item(item_id: int, quantity: int) -> bool:
		var key := str(item_id)
		progress.inventory[key] = int(progress.inventory.get(key, 0)) + quantity
		return true

	func consume_item(item_id: int, quantity: int) -> bool:
		var key := str(item_id)
		progress.inventory[key] = int(progress.inventory.get(key, 0)) - quantity
		return true


class FoodAssets extends Node:
	const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
	var food_recipes := FoodRecipes.new()

	func _init() -> void:
		food_recipes.entries.append({"product_id": 1025, "product_count": 1, "materials": [
			{"id": 3024, "count": 3}, {"id": 3012, "count": 4}, {"id": 3018, "count": 2}]})
		food_recipes.entries.append({"product_id": 1026, "product_count": 1,
			"materials": [{"id": 3024, "count": 2}, {"id": 3025, "count": 3}]})

	func load_gameplay_catalog() -> GameplayData:
		return Fixtures.data({"items": [{"id": 1025, "type": 1, "index": 25},
			{"id": 1026, "type": 1, "index": 26}]})

	func text_message(_source: String, _id: int) -> String:
		return "A"

	func text_messages(_source: String) -> Dictionary:
		return {}


func _page(money: int, inventory: Dictionary, assets := FoodAssets.new()) -> Control:
	var page: Control = FoodShopScene.instantiate()
	page.add_child(assets)
	add_child_autofree(page)
	page.present(FakeStory.new(money, inventory), assets)
	return page


## 单窗口由宿主收起商店列表「整页」完成（`field_runtime._open_food_shop`）；食物页自己
## 不再声明 `keep_previous`——那套只看同宿主的栈规则管不到跨页面的窗口。
func test_food_page_does_not_rely_on_the_window_stack() -> void:
	var page: Control = FoodShopScene.instantiate()
	assert_false(page.window.keep_previous, "食物制作页不靠 keep_previous 收起商店窗")
	page.free()


func test_recipes_and_craft() -> void:
	var page := _page(1000, {"3024": 10, "3012": 10, "3018": 10})
	assert_eq(page.call("entry_count"), 2)
	assert_eq(page.call("selected_id"), 1025, "列表首项是产品 1025")
	assert_eq(page.call("craft"), -1, "材料/金钱足够时制作成功")
	assert_eq(page.notice_id, -1, "成功不弹失败提示")
	var story: FakeStory = page._story
	assert_eq(story.progress.inventory.get("1025", 0), 1, "产品 +1 入包")
	assert_eq(story.progress.parameter.moneyBalance, 900, "扣除固定 100 钱")
	assert_eq(story.progress.inventory.get("3024", 0), 7, "材料 3024 −3")
	assert_eq(story.progress.inventory.get("3012", 0), 6, "材料 3012 −4")
	assert_eq(story.progress.inventory.get("3018", 0), 8, "材料 3018 −2")


func test_food_page_uses_catalog_recipe_configuration() -> void:
	var assets := FoodAssets.new()
	assets.food_recipes.entries.pop_front()
	var page := _page(1000, {}, assets)
	assert_eq(page.entry_count(), 1)
	assert_eq(page.selected_id(), 1026)


func test_missing_catalog_recipe_is_reported() -> void:
	var assets := FoodAssets.new()
	assets.food_recipes = null
	var page := _page(1000, {}, assets)
	assert_push_error("食物制作：资源目录未提供有效食谱。")
	assert_eq(page.entry_count(), 0)
	assert_ne(page.load_error, "")


func test_missing_money() -> void:
	var page := _page(50, {"3024": 10, "3012": 10, "3018": 10})
	assert_eq(page.call("craft"), Msg.Id.SHOP_NOT_ENOUGH_MONEY, "金钱 ≤ 99 时拒绝")
	var story: FakeStory = page._story
	assert_eq(story.progress.parameter.moneyBalance, 50)
	assert_false(story.progress.inventory.has("1025"), "失败不产出产品")


func test_missing_materials() -> void:
	var page := _page(1000, {"3024": 10})
	assert_eq(page.call("craft"), Msg.Id.FOOD_CRAFT_NO_MATERIAL, "材料不足时拒绝")
	var story: FakeStory = page._story
	assert_eq(story.progress.parameter.moneyBalance, 1000, "失败不扣钱")
	assert_false(story.progress.inventory.has("1025"), "失败不产出产品")


## W112–114，Field_Item_Food_Proc。
func test_world_food_money_and_material_checks() -> void:
	for money in [99, 100]:
		var page := _page(money, {})
		assert_eq(page.call("craft"), 79 if money == 99 else 88)
		assert_eq(page._story.progress.parameter.moneyBalance, money)
		page.free()
	for key in ["3024", "3012", "3018"]:
		var inventory := {"3024": 3, "3012": 4, "3018": 2}
		inventory[key] -= 1
		var page := _page(100, inventory)
		assert_eq(page.call("craft"), 88)
		assert_eq(page._story.progress.inventory, inventory)
		assert_eq(page._story.progress.parameter.moneyBalance, 100)
		page.free()
	var assets := FoodAssets.new()
	assets.food_recipes.entries.pop_front()
	var ready_page := _page(100, {"3024": 2, "3025": 3}, assets)
	assert_eq(ready_page.call("craft"), -1)
	assert_eq(ready_page._story.progress.parameter.moneyBalance, 0)
	assert_eq(ready_page._story.progress.inventory, {"3024": 0, "3025": 0, "1026": 1})


func test_food_grid_selection_and_crafting() -> void:
	var page := _page(100, {"3024": 2, "3025": 3})
	page.body.cell(1).pressed.emit()
	assert_eq(page.cursor, 0, "开窗期间不接受选格")
	page.window.advance_transition(1.0)
	var panel: Control = page.get_node("%Panel")
	assert_eq(panel.get_parent(), page.body)
	assert_eq(panel.get_rect(), page.body.detail.get_rect())
	assert_false(page.body.detail.visible)
	assert_eq(page.body.grid.rows, 2)
	assert_eq(page.body.grid.columns, 6)
	page.handle_key("ArrowUp")
	assert_eq(page.cursor, 6)
	assert_eq(page.selected_id(), -1)
	page.body.cell(11).pressed.emit()
	assert_eq(page.cursor, 11)
	page.handle_key("Enter")
	assert_eq(page.money(), 100)
	page.handle_key("ArrowRight")
	assert_eq(page.cursor, 0)
	page.body.cell(1).pressed.emit()
	assert_eq(page.selected_id(), 1026)
	assert_eq(page.money(), 100)
	page.body.cell(1).pressed.emit()
	assert_eq(page.money(), 0)
	assert_eq(page._story.progress.inventory["1026"], 1)
	page.handle_key("Escape")
	page.body.cell(0).pressed.emit()
	assert_eq(page.cursor, 1, "关窗期间不接受选格")
