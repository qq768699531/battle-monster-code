extends GutTest

## 通用「带类型的栏位选择」：控件全在场景里（自带的 `SlotGrid`），
## 方向键只在格子里移动，页签只由 `select_category` 切换，页签行 ↓ 进格子、↑ 退出聚焦。

const TypedScene = preload("res://engine/ui/typed_item_grid/typed_item_grid.tscn")
const CellScene = preload("res://game/menu/item/item_cell/item_cell.tscn")


func _make(columns: int = 3) -> Control:
	var typed: Control = TypedScene.instantiate()
	typed.columns = columns
	typed.cell_scene = CellScene
	add_child_autofree(typed)
	typed.set_categories(2)
	typed.bind([1, 2, 3, 4, 5, 6, 7], 9,
		func(_entry: Variant, _index: int) -> Dictionary: return {})
	return typed


func test_arrows_move_inside_the_grid_and_keep_the_category() -> void:
	var typed: Control = _make()
	assert_eq(int(typed.handle_key("ArrowRight")), 1, "右归格子管（MOVED）")
	assert_eq(int(typed.cursor()), 1, "光标右移一格")
	assert_eq(int(typed.category), 0, "页签没被方向键改掉")
	assert_eq(int(typed.handle_key("ArrowDown")), 1, "下归格子管（MOVED）")
	assert_eq(int(typed.cursor()), 4, "下移一行（3 列）")
	assert_eq(int(typed.handle_key("Enter")), 3, "Enter 是 ACTIVATE（页面开动作/数量选择）")


func test_select_category_switches_and_reports_once() -> void:
	var typed: Control = _make()
	var seen: Array = []
	typed.category_changed.connect(func(index: int) -> void: seen.append(index))
	typed.select_category(1)
	assert_eq(int(typed.category), 1, "换到第二档")
	assert_eq(seen, [1], "换档只报一次")
	typed.select_category(1)
	assert_eq(seen, [1], "重复点同一档不再报")
	typed.select_category(5)
	assert_eq(int(typed.category), 1, "越界的档号被忽略")


## 页签行 ↓ 进格子、↑ 退出聚焦（发 `exit_requested`），收回后方向键不归它管。
func test_integrated_grid_enters_and_leaves_focus() -> void:
	var typed: Control = _make()
	# 默认就在格子里（只有格阵的页面）：先退到页签行。
	assert_eq(int(typed.handle_key("Escape")), 1, "Esc 退回页签行")
	var exits: Array = []
	typed.exit_requested.connect(func() -> void: exits.append(true))
	assert_eq(int(typed.handle_key("ArrowDown")), 1, "↓ 进格子")
	assert_eq(int(typed.zone), 1, "焦点在格子上")
	assert_eq(int(typed.handle_key("Escape")), 1, "Esc 回页签行")
	assert_eq(int(typed.handle_key("ArrowUp")), 4, "↑ 离开（LEAVE）")
	assert_eq(exits.size(), 1, "离开时通知页面收回焦点")
	assert_false(bool(typed.navigation), "组件不再持焦点")
	assert_eq(int(typed.handle_key("ArrowRight")), 0, "没焦点时方向键不归它管")
