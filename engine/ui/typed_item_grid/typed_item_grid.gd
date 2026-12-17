extends Control

## 带类型的栏位选择：页签行 + 自带的 `SlotGrid` + 分级按键。
##
## 分级：本组件处理页签/格子/焦点这一层的键（←→↑↓、Enter、Esc），
## 处理不了的交给页面注册的 `fallback`（页面层），所以页面只需要一行
## `return _typed_grid.handle_key(key)`，不用自己再写一遍按键分支。
##
## 焦点语义（与菜单物品栏一致）：
## - 页签行（`zone = 0`）：←/→ 换页签（`category_changed`），↓／Enter 进格阵，↑ 退出聚焦（`exit_requested`）；
## - 格阵（`zone = 1`）：方向键走 `SlotGrid.move_step`，Enter 发 `submitted`，Esc 退回页签行。
##
## 页签（类型行）的选中态、呼吸开关与点击换档也归这一层：页面只在 `.tscn` 里摆页签控件
## （数量与坐标随页面），`_ready()` 里 `bind_tabs()` 登记，重画时 `present_tabs()` 交 `[选中帧, 未选中帧]`。
## 组件保证只有「选中且焦点在页签行」才呼吸；换档把格阵光标清回 0（原生 `Menu_Item_SetMenus`）。
##
## 控件全部在 `.tscn` 里：本场景自带 `SlotGrid`，格子参数是本层的导出属性。

signal focused(index: int)
signal activated(index: int)
## 键盘在格阵上按了确认（指针点击走 `activated`，两者语义不同，页面分别接）。
signal submitted()
signal category_changed(index: int)
## 光标/焦点/页签变了：页面重画即可（`SlotGrid` 的移动本身不发信号）。
signal changed()
## 页签行上按 ↑（或 Esc 退出导航）：页面把焦点收回自己手里。
signal exit_requested()

## 页面层：本组件不吃的键交给它，返回 true 表示页面已处理。
var fallback: Callable = Callable()

## 格子参数：转发到内部 `SlotGrid`（这一层的导出属性就是页面的配置入口）。
@export var columns := 6:
	set(value):
		columns = value
		_apply_grid()
@export var rows := 1:
	set(value):
		rows = maxi(1, value)
		_apply_grid()
@export var cell_scene: PackedScene:
	set(value):
		cell_scene = value
		_apply_grid()
@export var cell_size := Vector2(30, 30):
	set(value):
		cell_size = value
		_apply_grid()
@export var cell_frames: Array[Texture2D] = []:
	set(value):
		cell_frames = value
		_apply_grid()

## 是否已经进入导航（原生 `item_navigation_open`）。
var navigation := true
## 0 = 页签行、1 = 格子（原生 `item_focus`；只有格阵的页面恒为 1）。
var zone := 1

## 当前页签；页数由 `set_categories()` 决定。
var category := 0
var categories := 1

## 页签控件（由页面摆放并 `bind_tabs()` 登记）；点击由页面接到 `press_tab()`。
var tabs: Array[Button] = []
## 每个页签的 `[选中帧, 未选中帧]`，由 `present_tabs()` 每轮重画时给。
var tab_frames: Array = []
## 页面可整体禁用页签（动作表／丢弃窗打开时）。
var tabs_enabled := true

@onready var slot_grid: Control = $SlotGrid


func _ready() -> void:
	_apply_grid()
	slot_grid.focused.connect(_on_slot_grid_focused)
	slot_grid.activated.connect(_on_slot_grid_activated)


var focus_enabled: bool:
	get:
		if slot_grid != null:
			return bool(slot_grid.focus_enabled)
		return false
	set(value):
		if slot_grid != null:
			slot_grid.focus_enabled = value


func bind(entries: Array, capacity: int, describe: Callable = Callable()) -> void:
	if slot_grid != null:
		slot_grid.bind(entries, capacity, describe)


func set_rows(value: int) -> void:
	rows = value


func set_capacity(value: int) -> void:
	slot_grid.set_capacity(value)


func present_entries(entries: Array, describe: Callable) -> void:
	slot_grid.present_entries(entries, describe)


func first_index() -> int:
	return slot_grid.visible_index(0)


func set_cursor(index: int) -> void:
	if slot_grid != null:
		slot_grid.set_cursor(index)


func move_step(step: int) -> void:
	if slot_grid != null:
		slot_grid.move_step(step)


func cursor() -> int:
	if slot_grid != null:
		return int(slot_grid.cursor)
	return -1


func focus_grid() -> void:
	if navigation and zone == 1:
		return
	navigation = true
	zone = 1
	_notify()


func cell(slot: int) -> Button:
	if slot_grid != null:
		return slot_grid.cell(slot)
	return null


func set_categories(count: int) -> void:
	categories = maxi(1, count)
	category = mod_helper(category, categories)
	_refresh_tabs()


## 构造期登记页面摆好的页签控件；之后选中态与呼吸全按组件状态重画。
func bind_tabs(nodes: Array) -> void:
	tabs.clear()
	for node: Button in nodes:
		tabs.append(node)
	_refresh_tabs()


## 页面重画时调用：交每个页签的 `[选中帧, 未选中帧]` 与可用状态。
func present_tabs(frames: Array, enabled: bool = true) -> void:
	tab_frames = frames
	tabs_enabled = enabled
	_refresh_tabs()


## 点页签：与菜单物品栏一致——换到该档、把焦点放回页签行，并把格阵光标清回 0。
func press_tab(index: int) -> void:
	if not tabs_enabled:
		return
	zone = 0
	navigation = true
	if slot_grid != null:
		slot_grid.set_cursor(0)
	select_category(index)


## 点页签，或页签行上按左右键（连加时就是循环到相邻档）。
func select_category(index: int) -> void:
	var target := mod_helper(index, categories)
	if target == category:
		_notify()
		return
	category = target
	# 原生换档会清光标与滚动（`Menu_Item_SetMenus`）；格阵归零后页面读回的也是 0。
	if slot_grid != null:
		slot_grid.set_cursor(0)
	_notify()
	category_changed.emit(category)


## 分级按键：本层处理的返回 true；否则问页面层（`fallback`）。
func handle_key(key: String) -> bool:
	if _take(key):
		return true
	if fallback.is_valid():
		return bool(fallback.call(key))
	return false


## 组件这一层吃的键。改变状态的都会发 `changed`，页面据此重画。
func _take(key: String) -> bool:
	if slot_grid == null:
		return false
	if not navigation:
		if key in ["ArrowDown", "Enter", "Space"]:
			navigation = true
			zone = 0
			_notify()
			return true
		return false
	if key in ["Escape", "Backspace"]:
		if zone == 1:
			zone = 0
		else:
			_leave()
		_notify()
		return true
	if key == "ArrowUp" and zone == 0:
		_leave()
		return true
	if key == "ArrowDown" and zone == 0:
		zone = 1
		_notify()
		return true
	if key in ["Enter", "Space"]:
		if zone == 0:
			zone = 1
			_notify()
		else:
			submitted.emit()
		return true
	if key in ["ArrowLeft", "ArrowRight"]:
		var step := 1
		if key == "ArrowLeft":
			step = -1
		if zone == 0:
			select_category(category + step)
			return true
		slot_grid.move_step(step)
		_notify()
		return true
	if key in ["ArrowUp", "ArrowDown"] and zone == 1:
		var step := 1
		if key == "ArrowUp":
			step = -1
		slot_grid.move_step(columns * step)
		_notify()
		return true
	return false


## 焦点收回：组件不再吃方向键，页面自己接（菜单里就是退回标签页那一层）。
func _leave() -> void:
	navigation = false
	_notify()
	exit_requested.emit()


## 状态变化只有一个出口：先刷新页签的选中/呼吸，再通知页面重画。
func _notify() -> void:
	_refresh_tabs()
	changed.emit()


## 按当前状态重画页签：可见数 = 档数，选中帧 + 呼吸只在焦点位于页签行时出现。
func _refresh_tabs() -> void:
	for index in range(tabs.size()):
		var tab: Button = tabs[index]
		if not is_instance_valid(tab):
			continue
		var shown := index < categories
		tab.visible = shown
		tab.disabled = not tabs_enabled
		if not shown or index >= tab_frames.size() or not tab.has_method("present"):
			continue
		var selected := navigation and index == category
		tab.call("present", tab_frames[index], selected, selected and zone == 0)


## 把这一层导出的格子参数落到内部 `SlotGrid`（场景里摆好的值，不做运行期搭建）。
func _apply_grid() -> void:
	var target: Control
	if is_node_ready():
		target = slot_grid
	else:
		target = get_node_or_null("SlotGrid")
	if target == null:
		return
	target.columns = columns
	target.cell_size = cell_size
	if cell_scene != null:
		target.cell_scene = cell_scene
	if not cell_frames.is_empty():
		target.cell_frames = cell_frames
	if target.is_node_ready():
		target.set_rows(rows)
	else:
		target.rows = rows


func _on_slot_grid_focused(index: int) -> void:
	focused.emit(index)


func _on_slot_grid_activated(index: int) -> void:
	activated.emit(index)


static func mod_helper(value: int, size: int) -> int:
	if size <= 0:
		return 0
	return posmod(value, size)
