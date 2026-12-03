extends GutTest

## 通用「带类型的栏位选择」：控件全在场景里（自带的 `SlotGrid`）；
## 按键是分级的——组件吃页签/格子/焦点这一层，吃不掉的问页面注册的 `fallback`。

const TypedScene = preload("res://engine/ui/typed_item_grid/typed_item_grid.tscn")
const CellScene = preload("res://game/menu/item/item_cell/item_cell.tscn")
const CategoryScene = preload("res://game/menu/item/item_category/item_category.tscn")
const SlotFilled = preload("res://engine/ui/window_frame/slot_filled.tres")
const SlotEmpty = preload("res://engine/ui/window_frame/slot_empty.tres")


## 页签控件：记录组件每次交给它的「帧 / 选中 / 呼吸」。
class StubTab extends Button:
	var calls: Array = []

	func present(frames: Array, selected: bool, focused: bool) -> void:
		calls.append([frames, selected, focused])


func _make(columns: int = 3) -> Control:
	var typed: Control = TypedScene.instantiate()
	typed.columns = columns
	typed.cell_scene = CellScene
	add_child_autofree(typed)
	typed.set_categories(2)
	typed.bind([1, 2, 3, 4, 5, 6, 7], 9,
		func(_entry: Variant, _index: int) -> Dictionary: return {})
	return typed


func test_runtime_rows_survive_redraw_and_category_switches() -> void:
	var typed: Control = _make(6)
	var frames: Array[Texture2D] = [SlotFilled, SlotEmpty, SlotFilled, SlotEmpty]
	typed.set_rows(2)
	typed.cell_frames = frames
	typed.set_rows(1)
	assert_not_null(typed.slot_grid.cell(5), "技能书页保留第六格")
	assert_null(typed.slot_grid.cell(6), "技能书页只显示一行")
	typed.cell_frames = frames
	typed.set_rows(1)
	assert_null(typed.slot_grid.cell(6), "重复重绘不恢复第二行")
	typed.set_rows(2)
	assert_not_null(typed.slot_grid.cell(11), "切回其他分类恢复两行")
	typed.rows = 1
	assert_null(typed.slot_grid.cell(6), "运行期设置导出行数也会重建格子")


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


## 页签的选中帧与呼吸由组件状态决定：只有「选中且焦点在页签行」才呼吸。
func test_tabs_present_selected_frame_and_breath_only_on_the_type_row() -> void:
	var typed: Control = _make()
	var tab := StubTab.new()
	add_child_autofree(tab)
	typed.bind_tabs([tab])
	typed.zone = 0
	typed.present_tabs([["selected", "unselected"]])
	assert_eq(tab.calls.back(), [["selected", "unselected"], true, true],
		"焦点在页签行：选中帧 + 呼吸")
	typed.handle_key("ArrowDown")
	assert_eq(tab.calls.back(), [["selected", "unselected"], true, false],
		"进格阵后仍选中，但停止呼吸")
	typed.handle_key("Escape")
	assert_eq(tab.calls.back(), [["selected", "unselected"], true, true],
		"回到页签行重新呼吸")


## 点页签与菜单物品栏一致：换档并把焦点放回页签行，格阵光标清回 0。
func test_tab_press_selects_the_category_and_returns_to_the_type_row() -> void:
	var typed: Control = _make()
	var changed_categories: Array = []
	typed.category_changed.connect(func(index: int) -> void: changed_categories.append(index))
	typed.zone = 1
	typed.set_cursor(4)
	typed.press_tab(1)
	assert_eq(int(typed.category), 1, "点页签换到该档")
	assert_eq(int(typed.zone), 0, "焦点回到页签行")
	assert_eq(int(typed.cursor()), 0, "换档把格阵光标清回 0")
	assert_eq(changed_categories, [1], "换档只报一次")


## 页签控件本身：帧跟选中态走，呼吸只由 `focused` 开关；节奏在场景的 Breath 里。
func test_category_tab_swaps_frames_and_breathes_only_when_selected_and_focused() -> void:
	var tab: Control = CategoryScene.instantiate()
	add_child_autofree(tab)
	tab.call("present", [SlotFilled, SlotEmpty], true, true)
	assert_eq(tab.get_node("Icon").texture, SlotFilled, "选中用第 0 行")
	assert_true(bool(tab.call("is_breathing")), "选中且焦点在页签行才呼吸")
	tab.call("present", [SlotFilled, SlotEmpty], true, false)
	assert_false(bool(tab.call("is_breathing")), "进入格阵后停止呼吸")
	tab.call("present", [SlotFilled, SlotEmpty], false, true)
	assert_eq(tab.get_node("Icon").texture, SlotEmpty, "未选中用第 1 行")
	assert_false(bool(tab.call("is_breathing")), "未选中的页签不呼吸")
	assert_true(tab.get_node("Icon/Breath").is_playing(), "呼吸动画常驻，只靠 focused 开关提亮")
