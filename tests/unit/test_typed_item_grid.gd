extends GutTest

## 通用「带类型的栏位选择」：控件全在场景里（自带的 `SlotGrid`）；
## 按键是分级的——组件吃页签/格子/焦点这一层，吃不掉的问页面注册的 `fallback`。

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
	var submissions: Array = []
	typed.submitted.connect(func() -> void: submissions.append(true))
	assert_true(typed.handle_key("ArrowRight"), "右归组件管")
	assert_eq(int(typed.cursor()), 1, "光标右移一格")
	assert_eq(int(typed.category), 0, "页签没被方向键改掉")
	assert_true(typed.handle_key("ArrowDown"), "下归组件管")
	assert_eq(int(typed.cursor()), 4, "下移一行（3 列）")
	assert_true(typed.handle_key("Enter"), "Enter 归组件管")
	assert_eq(submissions.size(), 1, "格子上 Enter 发 submitted（页面开动作/数量选择）")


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


## 分级：组件不吃的键交给页面 `fallback`，页面的返回值就是 `handle_key` 的返回值。
func test_unhandled_keys_fall_through_to_the_page() -> void:
	var typed: Control = _make()
	var asked: Array = []
	typed.fallback = func(key: String) -> bool:
		asked.append(key)
		return key == "KeyX"
	assert_true(typed.handle_key("KeyX"), "页面接住的键算处理")
	assert_false(typed.handle_key("KeyY"), "页面也没接住就是不处理")
	assert_eq(asked, ["KeyX", "KeyY"], "两次都问过页面层")


## 页签行 ↓ 进格子、↑ 退出聚焦（发 `exit_requested`），收回后方向键不归它管。
func test_tabs_enter_and_leave_focus() -> void:
	var typed: Control = _make()
	assert_true(typed.handle_key("Escape"), "Esc 退回页签行")
	var exits: Array = []
	typed.exit_requested.connect(func() -> void: exits.append(true))
	assert_true(typed.handle_key("ArrowDown"), "↓ 进格子")
	assert_eq(int(typed.zone), 1, "焦点在格子上")
	assert_true(typed.handle_key("Escape"), "Esc 回页签行")
	assert_true(typed.handle_key("ArrowUp"), "↑ 离开")
	assert_eq(exits.size(), 1, "离开时通知页面收回焦点")
	assert_false(bool(typed.navigation), "组件不再持焦点")
	assert_false(typed.handle_key("ArrowRight"), "没焦点时方向键不归它管")
