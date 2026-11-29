extends "res://tests/unit/gut_case.gd"

## 列表型窗口的通用行按钮：宽高参数、选中态边框/字色、空文字只画边框。

const ListRowScene = preload("res://engine/ui/list_row/list_row.tscn")
const ListRow = preload("res://engine/ui/list_row/list_row.gd")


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
