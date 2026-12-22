extends "res://tests/unit/gut_case.gd"

## 通用栏位框的方向键：列底回同列顶部、行末回同行另一端。

const GridScene = preload("res://engine/ui/slot_grid/slot_grid.tscn")
const CellScene = preload("res://game/menu/item/item_cell/item_cell.tscn")


func _grid(count: int, capacity: int) -> Control:
	var grid: Control = GridScene.instantiate()
	grid.cell_scene = CellScene
	add_child_autofree(grid)
	var entries: Array = []
	for index in count:
		entries.append(index)
	grid.bind(entries, capacity, func(_entry: Variant, _index: int) -> Dictionary:
		return {})
	return grid


func test_resize_keeps_existing_cells_and_releases_surplus_at_frame_end() -> void:
	var grid := _grid(18, 18)
	var first: Button = grid.cell(0)
	grid.set_rows(3)
	assert_same(grid.cell(0), first)
	var surplus: Button = grid.cell(12)
	grid.set_rows(1)
	assert_null(grid.cell(12))
	assert_false(surplus.is_visible_in_tree())
	grid.set_rows(3)
	assert_no_new_orphans()
	await get_tree().process_frame
	assert_false(is_instance_valid(surplus))
	assert_true(is_instance_valid(grid.cell(12)))


func test_vertical_wrap_keeps_the_column_and_horizontal_keeps_the_row() -> void:
	var grid := _grid(16, 18)
	grid.set_cursor(15)          # 第 3 行第 4 列
	grid.move_step(6)            # 下：同列回到第 1 行
	assert_eq(grid.cursor, 3)
	grid.move_step(-6)           # 上：同列回到第 3 行
	assert_eq(grid.cursor, 15)
	grid.set_cursor(5)           # 第 1 行最后一列
	grid.move_step(1)            # 右：同行回到第 1 列
	assert_eq(grid.cursor, 0)
	grid.move_step(-1)           # 左：同行回到最后一列
	assert_eq(grid.cursor, 5)


func test_wheel_steps_are_vertical_moves() -> void:
	var grid := _grid(16, 18)
	grid.set_cursor(0)
	grid._on_scroll(1)
	assert_eq(grid.cursor, 6, "滚轮一格 = 下一行同列")
	grid._on_scroll(-1)
	assert_eq(grid.cursor, 0, "滚轮反向回上一行同列")


func test_scrollbar_arrows_click_like_up_down_keys() -> void:
	var grid := _grid(16, 18)
	grid.set_cursor(0)
	var bar: Control = grid.get_node("_Scrollbar")
	bar._gui_input(_click(Vector2(5, bar.size.y - 2)))
	assert_eq(grid.cursor, 6, "点击下箭头 = 下一行同列")
	bar._gui_input(_click(Vector2(5, 2)))
	assert_eq(grid.cursor, 0, "点击上箭头 = 上一行同列")
	bar._gui_input(_click(Vector2(5, 2)))
	assert_eq(grid.cursor, 12, "首行再点上箭头 = 同列底部")


## `focus_enabled` 是渲染状态：关掉后选中格立刻失去选中框/呼吸，打开后恢复。
func test_focus_enabled_repaints_the_selected_cell() -> void:
	var grid := _grid(6, 18)
	grid.set_cursor(2)
	assert_true(_cell_breathing(grid.cell(2)), "选中格默认在呼吸")
	grid.focus_enabled = false
	assert_false(_cell_breathing(grid.cell(2)), "关掉焦点后选中格停止呼吸")
	grid.focus_enabled = true
	assert_true(_cell_breathing(grid.cell(2)), "打开焦点后恢复呼吸")


func test_item_cell_visuals_cover_the_slot() -> void:
	var grid := _grid(1, 18)
	var cell: ItemCell = grid.cell(0)
	assert_eq(cell.frame_view.get_global_rect(), cell.get_global_rect(), "边框覆盖物品格")
	assert_eq(cell.icon_view.get_global_rect(), cell.get_global_rect(), "图标在物品格中居中")


## 物品格的呼吸就是格底材质的 `focused` 开关。
func _cell_breathing(cell: Control) -> bool:
	return bool((cell.frame_view.material as ShaderMaterial).get_shader_parameter("focused"))


func _click(position: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = position
	return event


func test_first_click_focuses_and_second_click_activates() -> void:
	var grid := _grid(3, 18)
	var activated: Array = []
	grid.activated.connect(func(index: int): activated.append(index))
	grid._on_cell_pressed(3)
	assert_eq(grid.cursor, 3, "第一次点击只移光标")
	assert_true(activated.is_empty(), "第一次点击不发 activated")
	grid._on_cell_pressed(3)
	assert_eq(activated, [3], "再次点击当前格才发 activated")


func test_empty_slots_are_selectable_and_scrollbar_is_visible() -> void:
	var grid := _grid(3, 18)
	grid.set_cursor(2)
	grid.move_step(1)
	assert_eq(grid.cursor, 3, "可以移动到空栏位")
	assert_false((grid.cell(3) as Button).disabled, "空栏位不置灰")
	grid._on_cell_pressed(4)
	assert_eq(grid.cursor, 4, "空栏位可以被点击选中")
	assert_true(grid.is_scrollbar_visible(), "一页时滚动条也显示")
	var bar: Control = grid.get_node("_Scrollbar")
	assert_eq([bar.position.y, bar.size.y], [1.0, 28.0],
		"一行格子的滚动条与物品栏一致：上内缩 1px、高 28px")
	assert_eq(bar.position.x, 192.0, "最后一格右沿到滚动条固定 2px 间距")
	assert_eq(grid.size.x, 205.0, "组件宽度 = 格子区 192 + 滚动条 13")


func test_slots_past_capacity_are_disabled() -> void:
	var grid := _grid(3, 12)
	grid.set_rows(3)
	grid.bind([0, 1, 2], 12, func(_entry: Variant, _index: int) -> Dictionary:
		return {})
	assert_false((grid.cell(11) as Button).disabled, "上限内的空位可选")
	# 越界格画 X（框面表达），但按钮本身不能 disabled：否则连点击和光标都收不到。
	assert_false((grid.cell(12) as Button).disabled, "越界格仍可点（只是不能确认）")
	grid.set_cursor(11)
	grid._on_cell_pressed(12)
	assert_eq(grid.cursor, 12, "点击越界格只移光标")


func test_occupied_slots_have_a_border_and_empty_slots_do_not() -> void:
	var grid := _grid(3, 18)
	for slot in [0, 2]:
		var material := grid.cell(slot).frame_view.material as ShaderMaterial
		assert_true(bool(material.get_shader_parameter("grade_enabled")),
			"有内容的栏位 %d 有边框" % slot)
		assert_eq(material.get_shader_parameter("grade_color"), Color.WHITE,
			"无稀有度的栏位 %d 用白框" % slot)
	for slot in [3, 5]:
		var material := grid.cell(slot).frame_view.material as ShaderMaterial
		assert_false(bool(material.get_shader_parameter("grade_enabled")),
			"空栏位 %d 没有品级边框" % slot)

func test_visible_indices_follow_scrolling_and_clicks() -> void:
	var grid := _grid(22, 22)
	grid.set_rows(2)
	var windows := []
	for index in [6, 12, 18, 12, 6, 0]:
		grid.set_cursor(index)
		windows.append([grid.visible_index(0), grid.visible_index(11)])
	assert_eq(windows, [[0, 11], [6, 17], [12, 23], [12, 23], [6, 17], [0, 11]],
		"上下滚动共用真实窗口，末行包含两个越界格")
	grid.set_cursor(12)
	grid._on_cell_pressed(0)
	assert_eq(grid.cursor, grid.visible_index(0), "首格的绘制索引与点击索引一致")


func test_empty_bag_scrolls_one_row_at_a_time() -> void:
	var grid := _grid(0, 24)
	grid.set_rows(2)
	var first_rows := []
	for index in [0, 6, 12, 18]:
		grid.set_cursor(index)
		first_rows.append(grid.get("_first_row"))
	assert_eq(first_rows, [0, 0, 1, 2],
		"空袋（有容量、无物品）也跟随光标；窗口一次只滑一行，不整页跳")


## 12 个可见格（4 列 3 行）、24 个上限：下移一行只是窗口向下滑一行，不是翻页。
func test_vertical_move_scrolls_one_row_not_a_page() -> void:
	var grid: Control = GridScene.instantiate()
	grid.cell_scene = CellScene
	grid.columns = 4
	grid.rows = 3
	add_child_autofree(grid)
	grid.bind([], 24, func(_entry: Variant, _index: int) -> Dictionary: return {})
	grid.set_cursor(8)           # 第 3 行（窗口顶行 0）
	grid.move_step(4)            # 下移一行：光标到第 4 行，窗口才滑一行
	assert_eq([grid.cursor, grid.get("_first_row")], [12, 1], "下移一行只滚一行，不翻页")
	grid._on_cell_pressed(0)     # 窗口顶格现在是第 5 号格（第 2 行第 1 列）
	assert_eq(grid.cursor, 4, "窗口滑了一行后，第一格对应第 2 行的首格")
## 越界格（超过 capacity）画 X，但仍然可以被光标选中；确认动作才算「不可用」。
func test_disabled_cells_take_the_cursor_but_do_not_activate() -> void:
	var grid := _grid(34, 34)
	grid.set_rows(3)
	var activated: Array = []
	grid.activated.connect(func(index: int) -> void: activated.append(index))
	grid.set_cursor(34)
	assert_eq(grid.cursor, 34, "越过上限的禁用格也能落光标")
	grid._on_cell_pressed(16)
	assert_eq([grid.cursor, activated], [34, []], "点禁用格只移光标，不触发确认")