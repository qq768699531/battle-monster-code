extends "res://tests/unit/gut_case.gd"

## 列表型窗口的通用行按钮：宽高参数、选中态边框/字色、空文字只画边框。

const ListRowScene = preload("res://engine/ui/list_row/list_row.tscn")
const ListRow = preload("res://engine/ui/list_row/list_row.gd")
const PixelBorder = preload("res://engine/ui/pixel_border/pixel_border.gd")
const PixelBorderScene = preload("res://engine/ui/pixel_border/pixel_border.tscn")
const MailScene = preload("res://game/prime/pages/mail_view/mail_view.tscn")


class MailCatalog extends RefCounted:
	var requested: Array[int] = []

	func text_message(_source: String, id: int) -> String:
		requested.append(id)
		return str(id)


func test_mail_home_renders_all_four_options() -> void:
	var page = MailScene.instantiate()
	add_child_autofree(page)
	var catalog := MailCatalog.new()
	page._catalog = catalog
	page.present({"scene": 15, "network_mail_open": true, "window_state": 4})
	for id in [329, 325, 326, 327, 328]:
		assert_true(id in catalog.requested)


func test_mail_details_keep_scene_parent_and_align_with_fields() -> void:
	var page: Node = MailScene.instantiate()
	add_child_autofree(page)
	var body: Control = page.get_node("FormBounds/BodyClip/Body")
	var details: Control = body.get_node("BallDetails")
	var field: Control = body.get_node("BallBox")
	assert_eq(details.get_parent(), body, "附件内容保持场景声明的父节点")
	assert_eq(details.global_position, field.get_node("Content").global_position)


func test_present_switches_border_and_caption() -> void:
	var row: Button = ListRowScene.instantiate()
	add_child_autofree(row)
	row.call("present", "选项", true)
	assert_eq(row.caption, "选项", "文字进 caption")
	assert_eq(row.get_node("Label").text, "选项")
	assert_eq(row.get_node("Label").color, Color.WHITE, "选中时字是白")
	assert_eq(row.get_node("Panel").border_color, ListRow.SELECTED_BORDER, "选中边框 #7AD0FA")
	row.call("present", "选项", false)
	assert_eq(row.get_node("Panel").border_color, ListRow.BORDER, "常态边框 #195573")
	assert_eq(row.get_node("Label").color, ListRow.BORDER, "常态字色跟边框一致")


func test_pixel_border_insets_each_corner_by_one_pixel() -> void:
	var segments: Array[Rect2i] = PixelBorder.outline_segments(Rect2i(0, 0, 6, 6), 1)
	var expected: Array[Rect2i] = [
		Rect2i(1, 0, 4, 1),
		Rect2i(1, 5, 4, 1),
		Rect2i(0, 1, 1, 4),
		Rect2i(5, 1, 1, 4),
	]
	assert_eq(segments, expected, "四角各缺 1 px，直边从内缩 1 px 处开始")
	assert_eq(PixelBorder.background_rect(Rect2(Vector2.ZERO, Vector2(6, 6)), 1), Rect2(1, 1, 4, 4))
	var border := PixelBorderScene.instantiate() as PixelBorder
	border.bg_color = Color("#123456")
	add_child_autofree(border)
	assert_eq(border.bg_color, Color("#123456"))


## 设置页单行把内容放在行外，只借用这一件的边框：文字为空时标签隐藏。
func test_empty_caption_draws_the_frame_only() -> void:
	var row: Button = ListRowScene.instantiate()
	add_child_autofree(row)
	row.call("present", "", true)
	assert_false(row.get_node("Label").visible, "没有文字就不画标签")
	assert_eq(row.get_node("Panel").border_color, ListRow.SELECTED_BORDER, "边框仍然是选中色")


func test_row_size_follows_parameters() -> void:
	var row: Button = ListRowScene.instantiate()
	add_child_autofree(row)
	row.row_width = 208
	row.row_height = 23
	assert_eq(row.custom_minimum_size, Vector2(208, 23), "custom_minimum_size 跟着参数")
	assert_eq(row.size, Vector2(208, 23), "挂在 Node2D 下时按参数撑开尺寸")


func test_custom_colors_and_outer_border_follow_selection() -> void:
	var row: Button = ListRowScene.instantiate()
	add_child_autofree(row)
	row.idle_border_color = Color("#196485")
	row.selected_border_color = Color("#06cae9")
	row.idle_border_width = 1
	row.selected_border_width = 1
	row.selected_outer_border = true
	row.present("列表", false)
	assert_eq(row.get_node("Panel").border_color, Color("#196485"))
	assert_eq(row.get_node("Label").color, Color("#196485"))
	assert_false(row.get_node("OuterBorder").visible)
	row.present("列表", true)
	assert_eq(row.get_node("Panel").border_color, Color("#06cae9"))
	assert_eq(row.get_node("Panel").border_width, 1)
	assert_eq(row.get_node("OuterBorder").border_color, Color("#06cae9"))
	assert_true(row.get_node("OuterBorder").visible)
	row.selected_outer_border = false
	assert_false(row.get_node("OuterBorder").visible)


func test_network_menu_rows_keep_their_sizes_and_input_routing() -> void:
	var cases := [
		["res://game/prime/network/network_view/network_view.tscn", "Buttons/Battle", 118],
		["res://game/prime/title/battle_zone/battle_zone.tscn", "Bounds/Buttons/Quick", 80],
		["res://game/prime/pages/island_view/island_view.tscn", "Bounds/BodyClip/Body/Buttons/MyIsland", 80],
		["res://game/prime/pages/market_view/market_view.tscn", "Bounds/BodyClip/Body/Buttons/Sell", 118],
		["res://game/prime/pages/mail_view/mail_view.tscn", "Bounds/BodyClip/Body/Buttons/SendBall", 118],
	]
	for test_case: Array in cases:
		var page: Node = load(test_case[0]).instantiate()
		var row: Button = page.get_node(test_case[1])
		assert_eq(row.custom_minimum_size, Vector2(test_case[2], 20))
		assert_eq(row.mouse_filter, Control.MOUSE_FILTER_IGNORE)
		assert_true(row.idle_border_color.is_equal_approx(Color("#196485")))
		page.free()


func test_network_record_rows_keep_frame_and_outer_border_styles() -> void:
	var cases := [
		["res://game/prime/pages/island_favorite_view/island_favorite_row.tscn", 26, false],
		["res://game/prime/pages/island_log_view/island_log_row.tscn", 26, true],
		["res://game/prime/pages/market_buy_kind/market_kind_row.tscn", 29, true],
		["res://game/prime/pages/market_buy_list/market_buy_row.tscn", 23, true],
		["res://game/menu/party/party_sale_row/party_sale_row.tscn", 23, true],
	]
	for test_case: Array in cases:
		var page: Node = load(test_case[0]).instantiate()
		add_child(page)
		var nested: bool = test_case[0].contains("/island_") or test_case[0].contains("/market_buy_list/")
		var frame_path := "Frame"
		if nested:
			frame_path = "Row/Frame"
		var frame: Button = page.get_node(frame_path)
		assert_eq(frame.custom_minimum_size, Vector2(189, test_case[1]))
		assert_eq(frame.idle_border_width, 1)
		assert_eq(frame.selected_border_width, 1)
		assert_true(frame.selected_border_color.is_equal_approx(Color("#06cae9")))
		frame.present("", true)
		assert_eq(frame.get_node("OuterBorder").visible, test_case[2])
		page.free()
