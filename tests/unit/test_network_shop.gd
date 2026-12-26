extends "res://tests/unit/gut_case.gd"

const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const NetworkScene = preload("res://game/menu/network/network.tscn")
const Box = preload("res://engine/ui/confirm_box/confirm_box.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const InventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")


class FakeStack extends Control:
	var messages: Array[String] = []

	func push(_icon: int, text: String) -> void:
		messages.append(text)


class FixtureField extends "res://game/field/runtime/field_runtime/field_runtime.gd":
	var drained := false

	func _drain_effects() -> bool:
		drained = true
		return true


class FixtureMenu extends "res://game/menu/screen/menu_view/menu_view.gd":
	func _render_content() -> void:
		pass


class FixtureWorld extends RefCounted:
	func load_gameplay() -> GameplayData:
		return AssetCatalog.load_gameplay_catalog()

	func load_event(id: int) -> Dictionary:
		if has_event(id):
			return {"trigger": {"kind": "ALWAYS", "arguments": [0, 0, 0, 0, 0]},
				"actions": [], "preserved_data": ""}
		return {}

	func has_event(id: int) -> bool:
		return id == 0


class MissingWorld extends FixtureWorld:
	func load_gameplay() -> GameplayData:
		return null


class ItemQuestWorld extends FixtureWorld:
	func load_event(_id: int) -> Dictionary:
		return {"trigger": {"kind": "ITEM_COUNT", "arguments": [7000, 2, 0, 0, 0]},
			"actions": [], "preserved_data": ""}


## NET 页的宿主（`menu_view`）在测试里只留确认时真正用到的接口。
class FakeProgress extends RefCounted:
	var cheats_enabled := true
	var progress: Dictionary = {"inventory": {}, "itemCapacity": [72, 72, 72, 72, 72, 72], "parameter": {"moneyBalance": 0}}


class FakeHost extends Control:
	const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")

	var network_navigation_open := true
	var selected_network_index := 0
	var network_scroll_start := 0
	var notice := ""
	var story_runtime := FakeProgress.new()
	var bought: Array = []
	var renders := 0

	func _render_content() -> void:
		renders += 1

	func _menu_text(id: int) -> String:
		return "文本%d" % id

	func _item_icon_id(_item_id: int) -> int:
		return -1

	func buy_network_offer(offer: Dictionary) -> Error:
		bought.append(offer)
		return OK


## 购买预览：整包数量一次入包，金币不动。
func test_model_adds_the_whole_package_without_payment() -> void:
	var progress := {"inventory": {}, "itemCapacity": [72, 72, 72, 72, 72, 72], "parameter": {"moneyBalance": 0}}
	var result := Menu.buy_network_offer(progress, {"id": 7000, "quantity": 6})
	assert_true(bool(result.get("ok", false)), "没接通付款也照常入包")
	assert_eq(int(progress["inventory"]["7000"]), 6, "整包数量一次写入背包")
	assert_eq(int(progress["parameter"]["moneyBalance"]), 0, "跳过付款：不扣金币")


func test_green_purchase_activates_and_survives_reload() -> void:
	var before: Dictionary = Story.initial_progress(0, 2)
	var directory := "user://green-purchase-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := SaveStore.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.save(0, before), OK)
	var after: Dictionary = store.load_slot(0).progress
	var offer := {"id": 7017, "quantity": 1}
	var result := Menu.buy_network_offer(after, offer)
	assert_true(result.ok and after.parameter[Story.AUTO_EXPERIENCE_BONUS_KEY])
	assert_false(after.inventory.has("7017"), "绿色补充剂入手直接生效，不占背包")
	assert_false(Menu.buy_network_offer(after.duplicate(true), offer).ok, "生效后不能重复购买")
	assert_eq(store.save(0, after), OK)
	var story := Story.new(FixtureWorld.new(), store.load_slot(0).progress, StoryBattle)
	assert_true(story.progress.parameter[Story.AUTO_EXPERIENCE_BONUS_KEY], "权益读档后仍有效")
	story.dispose()
	var legacy: Dictionary = before.duplicate(true)
	legacy.inventory["7017"] = 1
	assert_eq(store.save(0, legacy), OK)
	story = Story.new(FixtureWorld.new(), store.load_slot(0).progress, StoryBattle)
	assert_true(story.progress.parameter[Story.AUTO_EXPERIENCE_BONUS_KEY])
	assert_false(story.progress.inventory.has("7017"), "旧版已购未使用道具迁移为权益")
	assert_eq(store.save(0, story.progress), OK)
	assert_true(store.load_slot(0).progress.parameter[Story.AUTO_EXPERIENCE_BONUS_KEY])
	story.dispose()
	store.delete_slot(0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))


## 背包放不下就整单拒绝，不留半包道具。
func test_model_rejects_a_full_bag() -> void:
	var progress := {"inventory": {}, "itemCapacity": [0, 0, 0, 0, 0, 0]}
	var result := Menu.buy_network_offer(progress, {"id": 7000, "quantity": 1})
	assert_true(not bool(result.get("ok", true)), "背包满了拒绝购买")
	assert_true(not progress["inventory"].has("7000"), "拒绝时不入包")


func test_purchase_preserves_padded_keys_and_stack_capacity() -> void:
	var progress := {"inventory": {"0007000": 19}, "itemCapacity": [1, 0, 0, 0, 0, 0]}
	assert_true(Menu.buy_network_offer(progress, {"id": 7000, "quantity": 1}).ok)
	assert_eq(progress.inventory, {"0007000": 20}, "已有前导零键应继续使用")
	assert_false(Menu.buy_network_offer(progress, {"id": 7000, "quantity": 1}).ok,
		"超出一格堆叠容量时拒绝")
	assert_eq(progress.inventory, {"0007000": 20})
	progress.inventory["7000"] = 1
	var invalid: Dictionary = Menu.buy_network_offer(progress, {"id": 7000, "quantity": 1})
	assert_push_error("原物品背包存在重复数值键")
	assert_true(invalid.is_empty(), "重复数值键是技术错误")


func test_disabled_shop_rejects_selection_and_grant() -> void:
	var host := FakeHost.new()
	host.story_runtime.cheats_enabled = false
	add_child_autofree(host)
	var screen: Control = NetworkScene.instantiate()
	host.add_child(screen)
	screen._confirm()
	assert_eq(host.notice, host._menu_text(Msg.Id.NET_CANNOT_BUY))
	var menu := FixtureMenu.new()
	var story := Story.new(FixtureWorld.new(), Story.initial_progress(0, 2), StoryBattle)
	menu.story_runtime = story
	var before: Dictionary = story.progress.duplicate(true)
	assert_eq(menu.buy_network_offer({"id": 7000, "quantity": 1}), ERR_UNAVAILABLE)
	assert_eq(story.progress, before, "禁用时无法通过发货入口直接入包")
	story.dispose()
	menu.free()


func test_purchase_data_error_does_not_show_full_bag_notice() -> void:
	var host: FakeHost = FakeHost.new()
	add_child_autofree(host)
	host.story_runtime.progress.inventory = {"0007000": 1, "7000": 1}
	var screen: Control = NetworkScene.instantiate()
	host.add_child(screen)
	screen._confirm()
	assert_push_error("原物品背包存在重复数值键")
	assert_eq(host.notice, "")
	assert_false(screen.get_node("Confirm").visible)
	assert_true(host.bought.is_empty())
	var menu: FixtureMenu = FixtureMenu.new()
	var story := Story.new(FixtureWorld.new(), Story.initial_progress(0, 2), StoryBattle)
	story.progress.inventory = host.story_runtime.progress.inventory.duplicate(true)
	story.cheats_enabled = true
	menu.story_runtime = story
	assert_eq(menu.buy_network_offer({"id": 7000, "quantity": 1}), ERR_BUG)
	assert_push_error("原物品背包存在重复数值键")
	assert_eq(menu.notice, "")
	story.dispose()
	menu.free()


func test_invalid_offer_and_missing_item_report_technical_errors() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	assert_true(Menu.buy_network_offer(progress, {"id": 7000}).is_empty())
	assert_push_error("NET 商品数据无效")
	assert_true(Menu.buy_network_offer(progress, {"id": 7999, "quantity": 1}).is_empty())
	assert_push_error("原物品目录缺少")
	assert_true(progress.inventory.is_empty())


func test_story_reads_and_deletes_padded_inventory_keys() -> void:
	var progress: Dictionary = Story.initial_progress(0, 0)
	progress.inventory = {"0007000": 2}
	var story := Story.new(FixtureWorld.new(), progress, StoryBattle)
	assert_eq(Story.SaveData.item_count(story.progress, 7000), 2)
	assert_null(InventoryRules.inventory_key({"7000": 1, "0007000": 2}, 7000))
	assert_false(story.consume_item(7000, 3))
	assert_true(story._delete_inventory_item(7000, 1))
	assert_eq(story.progress.inventory, {"0007000": 1})
	assert_true(story._delete_inventory_item(7000, 2))
	assert_true(story.progress.inventory.is_empty(), "超量删除只清空现有数量")
	assert_true(story._delete_inventory_item(7000, 1), "未持有时删除仍成功")
	assert_eq(InventoryRules.canonical_numeric_key("000"), "0")
	assert_eq(InventoryRules.canonical_numeric_key(""), "")
	assert_eq(InventoryRules.canonical_numeric_key("0009223372036854775808"),
		"9223372036854775808")
	assert_eq(InventoryRules.stack_slots(InventoryRules.ItemKind.Kind.CASH_ITEM, 0, 21), 2)
	story.dispose()


func test_red_supplement_countdown_uses_shared_progress() -> void:
	var field := FixtureField.new()
	var menu := FixtureMenu.new()
	var live: Dictionary = Story.initial_progress(0, 2)
	live.inventory = {"7018": 2, "7008": 1}
	field.story = Story.new(FixtureWorld.new(), live, StoryBattle)
	field.menu_view = menu
	field.menu_open = true
	menu.story_runtime = field.story
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var used := Menu.use_item(menu.story_runtime.progress, catalog, 7018, -1)
	assert_true(used.consumed)
	field._advance_exp_bonus(1.0)
	assert_eq(menu.story_runtime.progress.parameter[Story.EXP_BONUS_KEY],
		Story.EXP_BONUS_MILLISECONDS - 1000, "菜单与野外读取同一倒计时")
	var discard := Menu.discard_inventory_item(menu.story_runtime.progress, {"id": 7008}, 1)
	assert_true(discard.ok)
	assert_eq(field.story.progress.parameter[Story.EXP_BONUS_KEY],
		Story.EXP_BONUS_MILLISECONDS - 1000, "菜单操作不会重置加成")
	field._advance_exp_bonus(Story.EXP_BONUS_MILLISECONDS / 1000.0)
	assert_eq(menu.story_runtime.progress.parameter[Story.EXP_BONUS_KEY], 0, "过期同步到菜单")
	field.story.dispose()
	field.free()
	menu.free()


func test_red_supplement_hud_shows_remaining_minutes() -> void:
	var field: Node = load("res://game/field/runtime/field_runtime/field_runtime.tscn").instantiate()
	add_child_autofree(field)
	field._assets = AssetCatalog
	field._resources = FixtureWorld.new()
	field.story = Story.new(field._resources, Story.initial_progress(0, 2), StoryBattle)
	field._prepare_exp_bonus_hud()
	field.story.progress.parameter[Story.EXP_BONUS_KEY] = Story.EXP_BONUS_MILLISECONDS
	field._sync_exp_bonus_hud(1)
	assert_true(field._exp_bonus_hud.visible and field._exp_bonus_icon.texture != null,
		"加成生效时显示红色道具图标")
	assert_eq([field._exp_bonus_icon.position, field._exp_bonus_icon.size,
		field._exp_bonus_minutes.position, field._exp_bonus_minutes.size,
		field._exp_bonus_minutes.alignment],
		[Vector2(60, 9), Vector2(30, 30), Vector2(65, 33), Vector2(21, 7),
			BoxContainer.ALIGNMENT_CENTER],
		"图标以原版 (75,24) 为中心，分钟数字在 (75,33) 居中")
	assert_eq(field._exp_bonus_shown_minutes, 60, "一小时显示 60 分钟")
	field._advance_exp_bonus(60.001)
	field._sync_exp_bonus_hud(1)
	assert_eq(field._exp_bonus_shown_minutes, 59, "剩余时间按分钟向上取整")
	field._advance_exp_bonus(Story.EXP_BONUS_MILLISECONDS / 1000.0)
	field._sync_exp_bonus_hud(1)
	assert_false(field._exp_bonus_hud.visible, "加成到期后隐藏图标")
	field.story.dispose()


func test_screen_reports_full_bag_purchase() -> void:
	var menu := FixtureMenu.new()
	var story := Story.new(FixtureWorld.new(), Story.initial_progress(0, 2), StoryBattle)
	story.progress.itemCapacity = [0, 0, 0, 0, 0, 0]
	story.cheats_enabled = true
	menu.story_runtime = story
	assert_eq(menu.buy_network_offer({"id": 7000, "quantity": 1}), ERR_UNAVAILABLE)
	assert_false(story.progress.inventory.has("7000"))
	story.dispose()
	menu.free()


func test_network_purchase_technical_error_does_not_show_rejection() -> void:
	var story := Story.new(FixtureWorld.new(), Story.initial_progress(0, 2), StoryBattle)
	story.cheats_enabled = true
	var menu := FixtureMenu.new()
	menu.story_runtime = story
	var before: Dictionary = story.progress.duplicate(true)
	assert_eq(menu.buy_network_offer({"id": 7999, "quantity": 1}), ERR_BUG)
	assert_push_error("原物品目录缺少")
	assert_eq(menu.notice, "")
	assert_eq(story.progress, before)
	story.dispose()
	menu.free()


func test_random_item_stops_on_technical_error() -> void:
	var live: Dictionary = Story.initial_progress(0, 2)
	live.inventory = {"7013": 1, "4155": 1, "04155": 1}
	var before: Dictionary = live.duplicate(true)
	var result: Dictionary = Menu.use_item(live, AssetCatalog.load_gameplay_catalog(), 7013, -1, 0)
	assert_eq(result.status, RewardGrant.ItemStatus.ERROR)
	assert_push_error("原物品背包存在重复数值键")
	assert_eq(live, before)


func test_story_purchase_technical_error_does_not_show_rejection() -> void:
	var field: FixtureField = FixtureField.new()
	var menu := FixtureMenu.new()
	field.story = Story.new(MissingWorld.new(), Story.initial_progress(0, 2), StoryBattle)
	field.story.cheats_enabled = true
	menu.story_runtime = field.story
	var before: Dictionary = field.story.progress.duplicate(true)
	assert_eq(menu.buy_network_offer({"id": 7000, "quantity": 1}), ERR_BUG)
	assert_push_error("原资源缺失: load_gameplay")
	assert_eq(menu.notice, "")
	assert_eq(field.story.progress, before)
	field.story.dispose()
	field.free()
	menu.free()


func test_valid_network_purchase_runs_story_item_effect() -> void:
	var previous: Node = MessageStack.active
	var stack := FakeStack.new()
	MessageStack.active = stack
	var field := FixtureField.new()
	var menu := FixtureMenu.new()
	field.menu_view = menu
	field.menu_open = true
	field.story = Story.new(FixtureWorld.new(), Story.initial_progress(0, 2), StoryBattle)
	menu.story_runtime = field.story
	menu.network_purchase_completed.connect(field._menu_network_purchase_completed)
	field.story.cheats_enabled = true
	assert_eq(menu.buy_network_offer({"id": 7000, "quantity": 1}), OK)
	assert_true(field.drained, "入手效果交给野外层")
	assert_eq(int(field.story.progress.inventory.get("7000", 0)), 1, "道具由 Story 入包")
	assert_eq(stack.messages.size(), 1, "道具入包时直接推送获得提示")
	assert_true(field.story.take_effects().is_empty(), "获得提示不再排入野外效果队列")
	assert_eq(menu.buy_network_offer({"id": 7017, "quantity": 1}), OK)
	assert_true(field.story.progress.parameter[Story.AUTO_EXPERIENCE_BONUS_KEY],
		"野外活存档接受绿色商品并立即激活")
	assert_false(field.story.progress.inventory.has("7017"))
	assert_eq(stack.messages.back(), "#C5" + AssetCatalog.text_message(Msg.SOURCE, 452).replace("%%", "%"),
		"入手提示为原版商品说明")
	field.story.dispose()
	field.free()
	menu.free()
	MessageStack.active = previous
	stack.free()


func test_network_purchase_checks_event_item_goal() -> void:
	var story := Story.new(ItemQuestWorld.new(), Story.initial_progress(0, 2), StoryBattle)
	story.cheats_enabled = true
	story.progress.eventId = 0
	story.progress.cursor = 0
	story.progress.quest = 7
	var effects: Array[Dictionary] = []
	story.notice_sink = func(kind: String, effect: Dictionary) -> void:
		effects.append({"kind": kind, "effect": effect})
	var menu := FixtureMenu.new()
	menu.story_runtime = story
	assert_eq(menu.buy_network_offer({"id": 7000, "quantity": 1}), OK)
	assert_eq(effects.map(func(entry: Dictionary) -> String: return entry.kind),
		["item-obtained", "quest-progress"])
	assert_eq(int(effects[1].effect.count), 1)
	story.dispose()
	menu.free()


## 原生 `Menu_Network_mKeyPressed` 组 1 的 −5：先开付款确认窗（光标停在「否」），
## 选「是」才交给宿主入包，随后换「购买完毕」的确定页。
func test_cash_interrupt_invalidates_pending_grant_and_allows_retry() -> void:
	for interrupt in ["pause", "hide"]:
		var host := FakeHost.new()
		add_child_autofree(host)
		var screen: Control = NetworkScene.instantiate()
		host.add_child(screen)
		screen.show()
		host.selected_network_index = 2
		var confirm: Box = screen.get_node("Confirm")
		screen._confirm()
		confirm.window.advance_transition(1.0)
		confirm.set_selection(0)
		confirm.accept()
		assert_false(screen._pending_grant.is_empty(), interrupt)
		host.notice = "上一笔购买失败"
		if interrupt == "pause":
			screen.notification(NOTIFICATION_APPLICATION_PAUSED)
		else:
			screen.hide()
			screen.show()
		confirm.window.advance_transition(1.0)
		await get_tree().process_frame
		assert_true(host.bought.is_empty(), interrupt)
		assert_false(confirm.visible, interrupt)
		assert_eq(host.notice, "", interrupt)
		assert_true(screen._pending_grant.is_empty(), interrupt)
		assert_eq(host.selected_network_index, 2)
		screen._confirm()
		confirm.window.advance_transition(1.0)
		confirm.set_selection(0)
		confirm.accept()
		confirm.window.advance_transition(1.0)
		await get_tree().process_frame
		assert_eq(host.bought.size(), 1, interrupt)
		host.hide()
		remove_child(host)


func test_native_cash_cancel_keeps_selection_without_granting_items() -> void:
	var host := FakeHost.new()
	add_child_autofree(host)
	var screen: Control = NetworkScene.instantiate()
	host.add_child(screen)
	host.selected_network_index = 1
	screen._confirm()
	var confirm: Box = screen.get_node("Confirm")
	assert_true(confirm.visible)
	assert_eq(confirm.selection(), 1)
	confirm.window.advance_transition(1.0)
	confirm.accept()
	confirm.window.advance_transition(1.0)
	await get_tree().process_frame
	assert_true(host.bought.is_empty())
	assert_eq(host.selected_network_index, 1)
	assert_true(host.network_navigation_open)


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
	assert_eq(confirm.form(), Box.Footer.OK, "付款后换「购买完毕」的确定页")


func test_owned_green_offer_shows_native_warning() -> void:
	var host := FakeHost.new()
	add_child_autofree(host)
	var screen: Control = NetworkScene.instantiate()
	host.add_child(screen)
	host.story_runtime.progress.parameter[Story.AUTO_EXPERIENCE_BONUS_KEY] = true
	for index in screen._offers.size():
		if screen._offers[index].id == 7017:
			host.selected_network_index = index
			break
	screen._confirm()
	var confirm: Box = screen.get_node("Confirm")
	assert_true(confirm.visible and confirm.form() == Box.Footer.OK, "已拥有时开原版警告框而非付款框")
	assert_true(host.bought.is_empty())


## 货架上限等于商品数，整页最后一格仍可选。
func test_offer_grid_capacity_is_the_offer_count() -> void:
	var host := FakeHost.new()
	add_child_autofree(host)
	var screen: Control = NetworkScene.instantiate()
	host.add_child(screen)
	var grid: Control = screen.get_node("OfferGrid")
	grid.set_rows(3)
	grid.bind(screen._offers, screen._capacity(), func(_entry: Variant, _index: int) -> Dictionary:
		return {})
	assert_eq([grid.capacity, grid._navigable(), screen._offers.size()], [40, 42, 40],
		"货架有 40 件商品，最后一行保留空格")
	grid.set_cursor(39)
	assert_eq(grid.cursor, 39, "光标能停在最后一件商品")
