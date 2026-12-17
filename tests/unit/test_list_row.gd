extends "res://tests/unit/gut_case.gd"

## 列表型窗口的通用行按钮：宽高参数、选中态边框/字色、空文字只画边框。

const ListRowScene = preload("res://engine/ui/list_row/list_row.tscn")
const ListRow = preload("res://engine/ui/list_row/list_row.gd")
const PixelBorder = preload("res://engine/ui/pixel_border/pixel_border.gd")
const PixelBorderScene = preload("res://engine/ui/pixel_border/pixel_border.tscn")
const NativePanelScene = preload("res://engine/ui/native_panel/native_panel.tscn")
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
	var details: Control = page._ball_details
	var field: Control = page._mail_form_ball_box
	assert_eq(details.get_parent(), field.get_parent(), "附件内容保持场景声明的父节点")
	assert_eq(details.global_position - field.global_position, Vector2(51, 0), "附件内容对齐字段内容区域")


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


func test_pixel_border_matches_original_row_corners() -> void:
	var segments: Array[Rect2i] = PixelBorder.outline_segments(Rect2i(0, 0, 6, 6), 1)
	var expected: Array[Rect2i] = [
		Rect2i(1, 0, 4, 1),
		Rect2i(1, 5, 4, 1),
		Rect2i(0, 1, 1, 4),
		Rect2i(5, 1, 1, 4),
		Rect2i(1, 1, 1, 1),
		Rect2i(4, 1, 1, 1),
		Rect2i(1, 4, 1, 1),
		Rect2i(4, 4, 1, 1),
	]
	assert_eq(segments, expected, "原始行的外角缺点、内角补点")
	assert_eq(PixelBorder.background_rect(Rect2(Vector2.ZERO, Vector2(6, 6)), 1), Rect2(1, 1, 4, 4))
	assert_eq(PixelBorder.background_segments(Rect2i(1, 1, 4, 4)), [
		Rect2i(2, 1, 2, 1), Rect2i(2, 4, 2, 1), Rect2i(1, 2, 4, 2),
	], "填充切角，保留描边的四个内角像素")
	var border := PixelBorderScene.instantiate() as PixelBorder
	border.bg_color = Color("#123456")
	add_child_autofree(border)
	assert_eq(border.bg_color, Color("#123456"))


func test_pixel_border_components_clip_child_content_to_their_bounds() -> void:
	var pixel_border := PixelBorderScene.instantiate() as Control
	add_child_autofree(pixel_border)
	assert_true(pixel_border.clip_contents, PixelBorderScene.resource_path)

	var native_panel := NativePanelScene.instantiate() as Control
	add_child_autofree(native_panel)
	assert_true(native_panel.clip_contents, NativePanelScene.resource_path)
	var border: Control = native_panel.get_node("PixelBorder")
	assert_eq(border.get_script(), PixelBorder, "NativePanel 组合共享 PixelBorder 场景")
	assert_true(border.clip_contents, "共享组件本身也裁切在边框边界")
	native_panel.set("bg_color", Color("#123456"))
	assert_eq(border.get("bg_color"), Color("#123456"), "NativePanel 外观参数转发给共享组件")
	native_panel.set("inset_corners", false)
	assert_false(border.get("inset_corners"), "NativePanel 转发角点配置")


func _border_mask_row(segments: Array[Rect2i], y: int) -> String:
	var row := ""
	for x in range(3, 11):
		var pixel := "."
		for segment: Rect2i in segments:
			if segment.has_point(Vector2i(x, y)):
				pixel = "#"
		row += pixel
	return row


func test_pixel_border_two_rings_match_original_row_mask() -> void:
	var segments := PixelBorder.outline_segments(Rect2i(3, 5, 8, 8), 2)
	var rows: Array[String] = []
	for y in range(5, 13):
		rows.append(_border_mask_row(segments, y))
	assert_eq(rows, [
		".######.", "########", "###..###", "##....##",
		"##....##", "###..###", "########", ".######.",
	], "两层描边沿用原始行的逐层内角补点，支持非零原点")
	assert_eq(PixelBorder.background_segments(Rect2i(2, 2, 2, 2)), [Rect2i(2, 2, 2, 2)])
	assert_true(PixelBorder.background_segments(Rect2i(0, 0, 0, 2)).is_empty())
	assert_true(PixelBorder.outline_segments(Rect2i(0, 0, 8, 8), 0).is_empty())


func test_pixel_border_square_corners_keep_the_default_inset_mode_separate() -> void:
	assert_eq(PixelBorder.outline_segments(Rect2i(3, 5, 6, 6), 1, true), [
		Rect2i(4, 5, 4, 1), Rect2i(4, 10, 4, 1),
		Rect2i(3, 6, 1, 4), Rect2i(8, 6, 1, 4),
		Rect2i(4, 6, 1, 1), Rect2i(7, 6, 1, 1),
		Rect2i(4, 9, 1, 1), Rect2i(7, 9, 1, 1),
	], "默认内缩角仍保留原始逐像素形状")
	assert_eq(PixelBorder.outline_segments(Rect2i(3, 5, 6, 6), 1, false), [
		Rect2i(3, 5, 6, 1), Rect2i(3, 10, 6, 1),
		Rect2i(3, 6, 1, 4), Rect2i(8, 6, 1, 4),
	], "不内缩模式保留四个方角")
	assert_eq(PixelBorder.outline_segments(Rect2i(0, 0, 59, 7), 1, false), [
		Rect2i(0, 0, 59, 1), Rect2i(0, 6, 59, 1),
		Rect2i(0, 1, 1, 5), Rect2i(58, 1, 1, 5),
	], "长条形尺寸也保留四角")
	assert_eq(PixelBorder.background_segments(Rect2i(4, 6, 4, 4), false),
		[Rect2i(4, 6, 4, 4)], "不内缩模式填满内角")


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
