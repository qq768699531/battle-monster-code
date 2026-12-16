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


func test_body_is_mounted_once() -> void:
	var results: Array = []
	for path: String in PAGES:
		var page: Control = load(path).instantiate()
		add_child(page)
		await get_tree().process_frame
		var expected_path := "Content"
		if path in PAGES.slice(3):
			expected_path = "Content/BodyClip"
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
		var clip: Control = window.get_node("Content/BodyClip")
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
		var clip: Control = window.get_node("Content/BodyClip")
		var panel: Control = clip.get_node("Panel")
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
	add_child_autofree(page)
	page.show()
	await get_tree().process_frame
	var window: Control = page.window
	var clip: Control = window.get_node("Content/BodyClip")
	var footer: Control = window.get_node("Bounds/FooterLeft")
	var player: AnimationPlayer = window.get_node("AnimationPlayer")
	assert_not_null(clip.get_node_or_null("MapButton"))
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
		var clip: Control = window.get_node("Content/BodyClip")
		assert_not_null(clip.get_node_or_null("MonsterGrid"))
		assert_false(clip.is_ancestor_of(page.result_footer))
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
