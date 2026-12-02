extends Control

## 带类型的栏位选择：页签行 + 自带的 `SlotGrid` + 焦点路由。
##
## 交互口径与菜单道具页一致：
## - 页签行（`zone = 0`）：←/→ 换页签（`category_changed`），↓／Enter 进格阵，↑ 退出聚焦（`exit_requested`）；
## - 格阵（`zone = 1`）：方向键交给内部 `SlotGrid.move_step`（左右一格、上下按 `columns`），
##   Enter 发 `activated`，Esc 退回页签行。
##
## 控件全部在 `.tscn` 里：本场景自带 `SlotGrid` 子节点，页签外观、详情面板与数量选择留在页面。
## 格子参数（列数/行数/格子场景/格子底图）是这一层导出的属性，落到内部 `SlotGrid` 上，
## 页面只需在 `.tscn` 里摆好本节点并填这些值——不要用脚本动态搭 UI。

signal focused(index: int)
signal activated(index: int)
signal category_changed(index: int)
## 页签行上按 ↑（或 Esc 退出导航）：页面把焦点收回自己手里（原生 `item_navigation_open = false`）。
signal exit_requested()

## `handle_key` 的结果：页面据此决定要不要重画、要不要开子页。
enum Handled {
	NONE,      ## 不归它管
	MOVED,     ## 光标/页签或进入状态变了，页面重画即可
	CATEGORY,  ## 换了页签，页面要重取条目
	ACTIVATE,  ## 格子上按了确认，页面开动作菜单
	LEAVE,     ## 从页签行往上走，页面退出导航
}

## 格子参数：转发到内部 `SlotGrid`（这一层的导出属性就是页面的配置入口）。
@export var columns := 6:
	set(value):
		columns = value
		_apply_grid()
@export var rows := 1:
	set(value):
		rows = value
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

@onready var slot_grid: Control = $SlotGrid


func _ready() -> void:
	_apply_grid()
	slot_grid.focused.connect(_on_slot_grid_focused)
	slot_grid.activated.connect(_on_slot_grid_activated)


## 页面把焦点交给它时用的入口（菜单页退到外层要关掉格子的高亮）。
var focus_enabled: bool:
	get:
		return bool(slot_grid.focus_enabled) if slot_grid != null else false
	set(value):
		if slot_grid != null:
			slot_grid.focus_enabled = value


## 交条目给格子：空栏位、翻页与滚动条都由 `SlotGrid` 画。
func bind(entries: Array, capacity: int, describe: Callable = Callable()) -> void:
	if slot_grid != null:
		slot_grid.bind(entries, capacity, describe)


func set_rows(value: int) -> void:
	if slot_grid != null:
		slot_grid.set_rows(value)


func set_cursor(index: int) -> void:
	if slot_grid != null:
		slot_grid.set_cursor(index)


func move_step(step: int) -> void:
	if slot_grid != null:
		slot_grid.move_step(step)


func cursor() -> int:
	return int(slot_grid.cursor) if slot_grid != null else -1


func set_categories(count: int) -> void:
	categories = maxi(1, count)
	category = mod_helper(category, categories)


## 点页签，或页签行上按左右键（`step` 连加时就是循环到相邻档）。
func select_category(index: int) -> void:
	var target := mod_helper(index, categories)
	if target == category:
		return
	category = target
	category_changed.emit(category)


## 键路由。规则逐条对齐菜单道具页；只有格阵的页面把 `zone` 固定为 1。
func handle_key(key: String) -> Handled:
	if slot_grid == null:
		return Handled.NONE
	if not navigation:
		if key in ["ArrowDown", "Enter", "Space"]:
			navigation = true
			zone = 0
			return Handled.MOVED
		return Handled.NONE
	if key in ["Escape", "Backspace"]:
		if zone == 1:
			zone = 0
		else:
			_leave()
		return Handled.MOVED
	if key == "ArrowUp" and zone == 0:
		_leave()
		return Handled.LEAVE
	if key == "ArrowDown" and zone == 0:
		zone = 1
		return Handled.MOVED
	if key in ["Enter", "Space"]:
		if zone == 0:
			zone = 1
			return Handled.MOVED
		activated.emit(cursor())
		return Handled.ACTIVATE
	if key in ["ArrowLeft", "ArrowRight"]:
		var step := -1 if key == "ArrowLeft" else 1
		if zone == 0:
			select_category(category + step)
			return Handled.CATEGORY if categories > 1 else Handled.MOVED
		slot_grid.move_step(step)
		return Handled.MOVED
	if key in ["ArrowUp", "ArrowDown"]:
		if zone == 1:
			slot_grid.move_step(columns * (-1 if key == "ArrowUp" else 1))
			return Handled.MOVED
		return Handled.NONE
	return Handled.NONE


## 焦点收回：组件不再吃方向键，页面自己接（菜单里就是退回标签页那一层）。
func _leave() -> void:
	navigation = false
	exit_requested.emit()


## 把这一层导出的格子参数落到内部 `SlotGrid`（场景里摆好的值，不做运行期搭建）。
func _apply_grid() -> void:
	var target: Control = slot_grid if is_node_ready() else get_node_or_null("SlotGrid")
	if target == null:
		return
	target.columns = columns
	target.rows = rows
	target.cell_size = cell_size
	if cell_scene != null:
		target.cell_scene = cell_scene
	if not cell_frames.is_empty():
		target.cell_frames = cell_frames


func _on_slot_grid_focused(index: int) -> void:
	focused.emit(index)


func _on_slot_grid_activated(index: int) -> void:
	activated.emit(index)


static func mod_helper(value: int, size: int) -> int:
	if size <= 0:
		return 0
	return posmod(value, size)
