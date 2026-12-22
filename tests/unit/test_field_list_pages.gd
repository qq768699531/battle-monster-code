extends "res://tests/unit/gut_case.gd"

## 野外列表与道具格页都继承 `field_window`，正文由各自的共用基类挂进内框裁剪区。
## 子页若在 `super()` 前又 `set_content($Body)`，`$Body` 已被搬走，基类拿到 null 会崩在 `get_parent()`。

const PAGES := [
	"res://game/field/monsters/monster_menu/monster_menu.tscn",
	"res://game/field/guild/guild_menu/guild_menu.tscn",
	"res://game/field/shops/shop_list/shop_list.tscn",
	"res://game/field/shops/shop_goods/shop_goods.tscn",
	"res://game/field/shops/food_shop/food_shop.tscn",
]


class ShopStory extends RefCounted:
	var map: Dictionary
	var progress: Dictionary

	func _init(map_id: int) -> void:
		map = {"id": map_id}
		progress = {"mapId": map_id, "inventory": {}, "parameter": {"moneyBalance": 500},
			"itemCapacity": [72, 72, 72, 72, 72, 72],
			"islandStock": {"equipment": [2000, 2002], "books": [4000, 4001]}}


## 只检查页面之间的对齐关系，不读取商品、文案或贴图。
func test_item_grid_windows_align_to_the_same_body() -> void:
	var host := Control.new()
	add_child_autofree(host)
	for layout in [
		["res://game/debug/debug_items/debug_items.tscn", "Tab0", "ListFrame", "Detail"],
		[PAGES[3], "Tab0", "ListFrame", "Detail"],
		[PAGES[4], "Category", "ListFrame", "Panel"],
		["res://game/menu/party/party_equipment/party_equipment.tscn", "Category", "ListFrame", "Detail"],
		["res://game/battle/combat/items/items.tscn", "Category", "ListFrame", "Detail"],
	]:
		var page: Control = load(layout[0]).instantiate()
		host.add_child(page)
		var window: Control = page.get_node("Window")
		window.open_window()
		window.advance_transition(1.0)
		var body := window.get_node("Bounds/Content/Layout/Body")
		assert_eq(body.scene_file_path, "res://game/field/runtime/item_grid_window/item_grid_body.tscn", layout[0])
		var tab: Rect2 = body.get_node(layout[1]).get_global_rect()
		var grid: Rect2 = body.get_node(layout[2]).get_global_rect()
		var detail: Rect2 = body.get_node(layout[3]).get_global_rect()
		var inner: Rect2 = window.get_node("Bounds/Body").get_global_rect()
		assert_eq(grid.get_center().x, inner.get_center().x, layout[0])
		assert_eq(detail.get_center().x, inner.get_center().x, layout[0])
		assert_eq(tab.position, Vector2(grid.position.x, inner.position.y + 1), layout[0])
		assert_eq(grid.position.y, tab.end.y + 1, layout[0])
		assert_eq(detail.position.y, grid.end.y + 1, layout[0])
		assert_eq(detail.end.y, inner.end.y - 3, layout[0])
		page.hide()


func test_shared_item_body_preserves_price_alignment_when_reused() -> void:
	var page: Control = load(PAGES[3]).instantiate()
	add_child_autofree(page)
	page.present(ShopStory.new(97), AssetCatalog, page.BUY, 1)
	page.window.advance_transition(1.0)
	var body: Control = page.body
	var price: Control = body.get_node("Price")
	var balance: Control = body.get_node("ListFrame/Money")
	var bottom: float = body.detail.get_global_rect().end.y
	for wide in [true, false, true]:
		for rows in [2, 3]:
			body.rows = rows
			body.show_price(100, wide)
			assert_eq(price.size.x, 60.0 if wide else 48.0)
			assert_eq(price.get_global_rect().end.x, balance.get_global_rect().end.x)
			assert_eq(body.detail.get_global_rect().end.y, bottom)
			assert_true(body.detail.get_global_rect().encloses(price.get_global_rect()))


func test_shop_switches_only_after_the_previous_window_closes() -> void:
	var page: Control = load(PAGES[2]).instantiate()
	add_child_autofree(page)
	page.present(ShopStory.new(97), AssetCatalog, 1)
	page.window.advance_transition(1.0)
	page.handle_key("Enter")
	var goods: Control = page.get_node("Goods")
	assert_false(goods.visible)
	page.window.advance_transition(0.075)
	assert_lt(page.window.phase, 0)
	assert_false(goods.visible, "列表收窗中途买卖窗口不可见")
	page.handle_key("Enter")
	page.window.advance_transition(1.0)
	await get_tree().process_frame
	assert_true(goods.visible)
	assert_true(goods.window.is_transitioning(), "旧窗关闭后买卖窗口才开始展开")
	goods.window.advance_transition(1.0)
	goods.close()
	goods.window.advance_transition(0.075)
	assert_eq(page.window.phase, page.window.BoxPhase.CLOSED, "买卖窗口收拢时列表仍然关闭")
	goods.window.advance_transition(1.0)
	assert_true(page.window.is_transitioning(), "买卖窗口关闭后列表重新展开")


func _mounted_list(scene: String) -> Control:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var page: Control = load(scene).instantiate()
	viewport.add_child(page)
	return page


func test_shop_list_footer_opens_selection_and_closes_after_return() -> void:
	for mode in [0, 1]:
		var page := _mounted_list(PAGES[2])
		var window: Control = page.window
		var goods: Control = page.get_node("Goods")
		watch_signals(page)
		page.present(ShopStory.new(148 if mode == 0 else 97), AssetCatalog, mode, mode)
		window.advance_transition(1.0)
		await get_tree().process_frame
		_tap_footer(window, window.FooterSlot.LEFT, mode == 1)
		assert_true(window.is_transitioning(), "OK 应触发列表收起")
		window.advance_transition(1.0)
		await get_tree().process_frame
		assert_true(goods.visible, "OK 应打开当前选中的买卖页")
		if not goods.visible:
			continue
		assert_eq(goods.mode, mode)
		goods.window.advance_transition(1.0)
		for slot in [window.FooterSlot.LEFT, window.FooterSlot.RIGHT]:
			assert_false(goods.window.footer_available(slot))
		goods.handle_key("Escape")
		goods.window.advance_transition(1.0)
		window.advance_transition(1.0)
		await get_tree().process_frame
		_tap_footer(window, window.FooterSlot.RIGHT, mode == 0)
		window.advance_transition(1.0)
		await get_tree().process_frame
		assert_signal_emit_count(page, "closed", 1)


func test_guild_list_footer_dispatches_once_after_reopening() -> void:
	var page := _mounted_list(PAGES[1])
	var window: Control = page.window
	watch_signals(page)
	page.present(AssetCatalog)
	window.advance_transition(1.0)
	await get_tree().process_frame
	_tap_footer(window, window.FooterSlot.RIGHT, false)
	window.advance_transition(1.0)
	await get_tree().process_frame
	assert_signal_emit_count(page, "closed", 1)
	page.present(AssetCatalog, 1)
	window.advance_transition(1.0)
	await get_tree().process_frame
	_tap_footer(window, window.FooterSlot.LEFT, true)
	assert_signal_emit_count(page, "selected", 1)
	assert_signal_emitted_with_parameters(page, "selected", [page.ACTIONS[1]])


func test_food_request_waits_for_shop_close() -> void:
	var page: Control = load(PAGES[2]).instantiate()
	add_child_autofree(page)
	page.present(ShopStory.new(148), AssetCatalog)
	page.window.advance_transition(1.0)
	page.cursor = 2
	var requests: Array[bool] = []
	page.food_requested.connect(func() -> void: requests.append(true))
	page.handle_key("Enter")
	page.window.advance_transition(0.075)
	assert_true(requests.is_empty())
	page.handle_key("Enter")
	page.window.advance_transition(1.0)
	await get_tree().process_frame
	assert_eq(requests, [true])


func test_body_is_mounted_once() -> void:
	var results: Array = []
	for path: String in PAGES:
		var page: Control = load(path).instantiate()
		add_child(page)
		await get_tree().process_frame
		var expected_path := "Bounds/Content/Layout"
		var expected_parent: Control = page.window.get_node(expected_path)
		results.append([page.body != null, page.body.get_parent() == expected_parent])
		page.queue_free()
		await get_tree().process_frame
	assert_eq(results, [[true, true], [true, true], [true, true], [true, true], [true, true]],
		"五个野外窗口页的 Body 只挂一次，且落在窗口内容区")


func test_field_page_body_clipping_and_footer_follow_window() -> void:
	for path: String in PAGES:
		var page: Control = load(path).instantiate()
		add_child(page)
		page.show()
		await get_tree().process_frame
		var window: Control = page.window
		var clip: Control = window.get_node("Bounds/Content")
		var player: AnimationPlayer = window.get_node("AnimationPlayer")
		var content: Control
		if path in PAGES.slice(3):
			content = page.body
		else:
			content = page._card(0)
		assert_true(clip.is_ancestor_of(content), path)
		window.open_window()
		for _sample in range(3):
			assert_almost_eq(clip.get_global_rect().end.y,
				window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
			if path == PAGES[2]:
				var footer: Control = window.get_node("Bounds/FooterLeft")
				assert_almost_eq(footer.global_position.y, window.window_rect().end.y - 15.0, 0.01,
					"商店页脚跟随窗框下沿")
			player.advance(0.05)
		window.close_window()
		for _sample in range(3):
			assert_almost_eq(clip.get_global_rect().end.y,
				window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
			player.advance(0.05)
		page.queue_free()


func test_guild_pages_clip_body_without_clipping_footer() -> void:
	for path: String in [
		"res://game/field/guild/guild_info/guild_info.tscn",
		"res://game/field/guild/guild_challenge/guild_challenge.tscn",
	]:
		var page: Control = load(path).instantiate()
		add_child(page)
		page.show()
		await get_tree().process_frame
		var window: Control = page.get_node("Window")
		var clip: Control = window.get_node("Bounds/Content")
		var panel: Control = clip.get_node("Layout/Panel")
		var footer: Control = window.get_node("Bounds/FooterRight")
		var player: AnimationPlayer = window.get_node("AnimationPlayer")
		assert_true(clip.is_ancestor_of(panel))
		assert_false(clip.is_ancestor_of(footer))
		window.open_window()
		for _sample in range(3):
			assert_almost_eq(clip.get_global_rect().end.y,
				window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
			player.advance(0.05)
		window.close_window()
		for _sample in range(3):
			assert_almost_eq(clip.get_global_rect().end.y,
				window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
			player.advance(0.05)
		page.queue_free()


func test_quest_detail_clips_body_and_keeps_footer_attached() -> void:
	var page: Control = load("res://game/field/quests/quest_detail/quest_detail.tscn").instantiate()
	var host := Control.new()
	add_child_autofree(host)
	host.add_child(page)
	page.show()
	await get_tree().process_frame
	var window: Control = page.window
	var clip: Control = window.get_node("Bounds/Content")
	var footer: Control = window.get_node("Bounds/FooterLeft")
	var player: AnimationPlayer = window.get_node("AnimationPlayer")
	assert_not_null(clip.get_node_or_null("Layout/MapButton"))
	assert_false(clip.is_ancestor_of(footer))
	window.open_window()
	for _sample in range(3):
		assert_almost_eq(clip.get_global_rect().end.y,
			window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
		assert_almost_eq(footer.global_position.y, window.window_rect().end.y - 15.0, 0.01)
		player.advance(0.05)
	window.close_window()
	player.advance(0.025)
	assert_almost_eq(clip.get_global_rect().end.y,
		window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)


func test_monster_work_pages_clip_body_without_clipping_footer() -> void:
	for name: String in ["monster_mix", "monster_enchant"]:
		var path := "res://game/field/monsters/%s/%s.tscn" % [name, name]
		var page: Control = load(path).instantiate()
		add_child(page)
		page.show()
		await get_tree().process_frame
		var window: Control = page.window
		var clip: Control = window.get_node("Bounds/Content")
		assert_not_null(clip.get_node_or_null("Layout/MonsterGrid"))
		for slot in [window.FooterSlot.LEFT, window.FooterSlot.MIDDLE, window.FooterSlot.RIGHT]:
			assert_false(clip.get_global_rect().has_point(Vector2(window.footer_rect(slot).get_center())))
		window.open_window()
		var player: AnimationPlayer = window.get_node("AnimationPlayer")
		player.advance(0.075)
		assert_almost_eq(clip.get_global_rect().end.y,
			window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
		window.close_window()
		player.advance(0.025)
		assert_almost_eq(clip.get_global_rect().end.y,
			window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
		page.queue_free()
		await get_tree().process_frame
