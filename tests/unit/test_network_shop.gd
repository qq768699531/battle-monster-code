extends "res://tests/unit/gut_case.gd"

const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const NetworkScene = preload("res://game/menu/network/network.tscn")
const Box = preload("res://engine/ui/confirm_box/confirm_box.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const MenuProgressChange = preload("res://game/menu/screen/menu_progress_change/menu_progress_change.gd")


class FixtureField extends "res://game/field/runtime/field_runtime/field_runtime.gd":
	var rejected := false
	var drained := false

	func _reject_menu_progress() -> void:
		rejected = true

	func _drain_effects() -> void:
		drained = true


class FixtureOperationMenu extends Control:
	var gameplay_catalog: GameplayData
	var operation := {"kind": "network-buy", "item_id": 7000, "count": 1}

	func take_progress_operation() -> Dictionary:
		return operation


class FixtureMenu extends "res://game/menu/screen/menu_view/menu_view.gd":
	func _render_content() -> void:
		pass


class FixtureWorld extends RefCounted:
	func load_gameplay() -> GameplayData:
		return AssetCatalog.load_gameplay_catalog()

	func load_event(id: int) -> Dictionary:
		return {"records": [{"opcode": 0, "params": [0, 0, 0, 0, 0]}]} if has_event(id) else {}

	func has_event(id: int) -> bool:
		return id == 0


## NET 页的宿主（`menu_view`）在测试里只留确认时真正用到的接口。
class FakeHost extends Control:
	const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")

	var network_navigation_open := true
	var selected_network_index := 0
	var network_scroll_start := 0
	var notice := ""
	var story_progress: Dictionary = {"inventory": {}, "itemCapacity": [72, 72, 72, 72, 72, 72], "parameter": {"moneyBalance": 0}}
	var bought: Array = []
	var renders := 0

	func _render_content() -> void:
		renders += 1

	func _menu_text(id: int) -> String:
		return "文本%d" % id

	func _item_icon_id(_item_id: int) -> int:
		return -1

	func buy_network_offer(offer: Dictionary) -> bool:
		bought.append(offer)
		return true


## 付款阶段尚未接通：整包数量一次入包，金币不动。
func test_model_adds_the_whole_package_without_payment() -> void:
	var progress := {"inventory": {}, "itemCapacity": [72, 72, 72, 72, 72, 72], "parameter": {"moneyBalance": 0}}
	var result := Menu.buy_network_offer(progress, {"id": 7000, "quantity": 6})
	assert_true(bool(result.get("ok", false)), "没接通付款也照常入包")
	assert_eq(int(progress["inventory"]["7000"]), 6, "整包数量一次写入背包")
	assert_eq(int(progress["parameter"]["moneyBalance"]), 0, "跳过付款：不扣金币")


## 背包放不下就整单拒绝，不留半包道具。
func test_model_rejects_a_full_bag() -> void:
	var progress := {"inventory": {}, "itemCapacity": [0, 0, 0, 0, 0, 0]}
	var result := Menu.buy_network_offer(progress, {"id": 7000, "quantity": 1})
	assert_true(not bool(result.get("ok", true)), "背包满了拒绝购买")
	assert_true(not progress["inventory"].has("7000"), "拒绝时不入包")


## 野外会把菜单提交的快照按 `last_progress_operation` 重放一遍校核（`_menu_progress_changed`），
## NET 购买走 Story 的入手入口，快照级重放仍要能对得上。
func test_replay_reproduces_the_network_purchase() -> void:
	var live := {"inventory": {}, "itemCapacity": [72, 72, 72, 72, 72, 72], "parameter": {"moneyBalance": 0}}
	var snapshot: Dictionary = live.duplicate(true)
	var offer := {"id": 7000, "quantity": 6}
	assert_true(bool(Menu.buy_network_offer(snapshot, offer).get("ok", false)), "先按面板那样买一单")
	var replay := Menu.replay_operation(live, null, {"kind": "network-buy", "item_id": 7000,
		"count": 6})
	assert_true(bool(replay.get("ok", false)), "重放认得 network-buy")
	assert_eq(replay["progress"], snapshot, "重放结果与提交快照逐字段相等")


func test_menu_progress_change_accepts_equipment_and_rejects_unrelated_mutations() -> void:
	var live: Dictionary = Story.initial_progress(0, 2)
	live.monsters = [{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0]}]
	live.partyOrder = []
	live.inventory = {"2000": 1}
	var before: Dictionary = live.duplicate(true)
	var proposed: Dictionary = live.duplicate(true)
	proposed.monsters[0].nativeArguments[3] = 0
	proposed.inventory.erase("2000")
	var change := MenuProgressChange.new(live, AssetCatalog.load_gameplay_catalog())
	var candidate: Variant = change.evaluate(proposed, {})
	assert_eq(candidate, proposed, "装备与背包变更一起生效")
	assert_eq(live, before, "对账不直接修改活进度")
	proposed.monsters[0].level = 6
	assert_null(change.evaluate(proposed, {}), "装备操作不能夹带其他字段变更")
	assert_eq(live, before, "拒绝时活进度不变")


func test_menu_progress_change_rejects_mismatched_replay() -> void:
	var live: Dictionary = Story.initial_progress(0, 2)
	var operation := {"kind": "network-buy", "item_id": 7000, "count": 1}
	var proposed: Dictionary = Menu.replay_operation(live, null, operation).progress
	proposed.inventory["7000"] = 2
	var change := MenuProgressChange.new(live, null)
	assert_null(change.evaluate(proposed, operation), "提交快照必须与重放结果一致")
	assert_false(live.inventory.has("7000"))


func test_screen_reports_rejected_purchase() -> void:
	var menu := FixtureMenu.new()
	menu.story_progress = {"inventory": {}, "itemCapacity": [72, 72, 72, 72, 72, 72]}
	menu.progress_changed.connect(func(_progress: Dictionary) -> void: menu.reject_progress_change())
	assert_false(menu.buy_network_offer({"id": 7000, "quantity": 1}),
		"宿主拒绝时不显示购买成功")
	menu.free()


func test_rejected_network_purchase_does_not_change_live_progress() -> void:
	var field := FixtureField.new()
	var menu := FixtureOperationMenu.new()
	menu.gameplay_catalog = AssetCatalog.load_gameplay_catalog()
	field.menu_view = menu
	field.menu_open = true
	field.focused = false
	field.story = Story.new(FixtureWorld.new(), Story.initial_progress(0, 2), StoryBattle)
	var before: Dictionary = field.story.progress.duplicate(true)
	var replay := Menu.replay_operation(before, menu.gameplay_catalog, menu.operation)
	field._menu_progress_changed(replay.progress)
	assert_true(field.rejected, "不稳定状态拒绝购买")
	assert_eq(field.story.progress, before, "拒绝前不修改活存档")
	assert_true(field.story.take_effects().is_empty(), "拒绝前不产生入手效果")
	field.story.dispose()
	field.free()
	menu.free()


func test_valid_network_purchase_runs_story_item_effect() -> void:
	var field := FixtureField.new()
	var menu := FixtureOperationMenu.new()
	menu.gameplay_catalog = AssetCatalog.load_gameplay_catalog()
	field.menu_view = menu
	field.menu_open = true
	field.story = Story.new(FixtureWorld.new(), Story.initial_progress(0, 2), StoryBattle)
	var replay := Menu.replay_operation(field.story.progress, menu.gameplay_catalog, menu.operation)
	field._menu_progress_changed(replay.progress)
	assert_false(field.rejected, "合法购买被接受")
	assert_true(field.drained, "入手效果交给野外层")
	assert_eq(int(field.story.progress.inventory.get("7000", 0)), 1, "道具由 Story 入包")
	var effects := field.story.take_effects()
	assert_true(effects.any(func(effect: Dictionary) -> bool: return effect.kind == "item-obtained"))
	field.story.dispose()
	field.free()
	menu.free()


## 原生 `Menu_Network_mKeyPressed` 组 1 的 −5：先开付款确认窗（光标停在「否」），
## 选「是」才交给宿主入包，随后换「购买完毕」的确定页。
func test_screen_confirm_opens_payment_then_buys() -> void:
	var host := FakeHost.new()
	add_child_autofree(host)
	var screen: Control = NetworkScene.instantiate()
	host.add_child(screen)
	host.selected_network_index = 2
	screen._confirm()
	var confirm: Box = screen.get_node("Confirm")
	assert_true(confirm.visible and confirm.selection() == 1,
		"先开付款确认窗，光标默认落在「否」")
	confirm.set_selection(0)
	confirm.window.advance_transition(1.0)
	confirm.accept()
	assert_true(host.bought.is_empty(), "选「是」只收框，收完才下单")
	screen._confirm()
	screen.handle_key("Enter")
	confirm.window.advance_transition(0.02)
	assert_true(host.bought.is_empty(), "关闭期间不能重开确认或提前下单")
	# 付款窗先播完收窗动画，再开「购买完毕」——手动步进这一段。
	confirm.window.advance_transition(1.0)
	await get_tree().process_frame
	assert_eq(host.bought.size(), 1)
	assert_eq(int(host.bought[0]["id"]), int(screen._offers[2]["id"]), "买的是光标那一格")
	assert_eq(confirm.form(), Box.Form.OK, "付款后换「购买完毕」的确定页")
## 货架上限 = 商品数（34 件时就到 34），35／36 格越界画 X；越界格仍然可以被光标停上去。
func test_offer_grid_capacity_is_the_offer_count() -> void:
	var host := FakeHost.new()
	add_child_autofree(host)
	var screen: Control = NetworkScene.instantiate()
	host.add_child(screen)
	var grid: Control = screen.get_node("OfferGrid")
	grid.set_rows(3)
	grid.bind(screen._offers, screen._capacity(), func(_entry: Variant, _index: int) -> Dictionary:
		return {})
	assert_eq([grid.capacity, grid._navigable(), screen._offers.size()], [34, 36, 34],
		"上限就是商品数 34；35／36 越界但仍计入光标范围")
	grid.set_cursor(35)
	assert_eq(grid.cursor, 35, "光标能停在被禁用的格子上")