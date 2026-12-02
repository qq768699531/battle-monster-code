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


var focus_enabled: bool:
	get:
		return bool(slot_grid.focus_enabled) if slot_grid != null else false
	set(value):
		if slot_grid != null:
			slot_grid.focus_enabled = value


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


## 点页签，或页签行上按左右键（连加时就是循环到相邻档）。
func select_category(index: int) -> void:
	var target := mod_helper(index, categories)
	if target == category:
		return
	category = target
	changed.emit()
	category_changed.emit(category)


## 分级按键：本层处理的返回 true；否则问页面层（`fallback`）。
func handle_key(key: String) -> bool:
	if _take(key):
		return true
	return bool(fallback.call(key)) if fallback.is_valid() else false


## 组件这一层吃的键。改变状态的都会发 `changed`，页面据此重画。
func _take(key: String) -> bool:
	if slot_grid == null:
		return false
	if not navigation:
		if key in ["ArrowDown", "Enter", "Space"]:
			navigation = true
			zone = 0
			changed.emit()
			return true
		return false
	if key in ["Escape", "Backspace"]:
		if zone == 1:
			zone = 0
		else:
			_leave()
		changed.emit()
		return true
	if key == "ArrowUp" and zone == 0:
		_leave()
		return true
	if key == "ArrowDown" and zone == 0:
		zone = 1
		changed.emit()
		return true
	if key in ["Enter", "Space"]:
		if zone == 0:
			zone = 1
			changed.emit()
		else:
			submitted.emit()
		return true
	if key in ["ArrowLeft", "ArrowRight"]:
		var step := -1 if key == "ArrowLeft" else 1
		if zone == 0:
			select_category(category + step)
			return true
		slot_grid.move_step(step)
		changed.emit()
		return true
	if key in ["ArrowUp", "ArrowDown"] and zone == 1:
		slot_grid.move_step(columns * (-1 if key == "ArrowUp" else 1))
		changed.emit()
		return true
	return false


## 焦点收回：组件不再吃方向键，页面自己接（菜单里就是退回标签页那一层）。
func _leave() -> void:
	navigation = false
	changed.emit()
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
