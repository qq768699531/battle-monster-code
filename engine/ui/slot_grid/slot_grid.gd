extends Control

## 通用栏位选择框：物品、精灵或任意条目共用。
##
## 外部只给「条目数组 + 全局上限 + 一个绘制回调」；空栏位也始终实例化并显示，
## 选中/翻页/滚动条几何都在这里。条目可以是物品号、精灵记录或任何 Variant，
## 单元格场景由 `cell_scene` 决定（物品格／精灵球格等）。

signal focused(index: int)
signal activated(index: int)

@export var columns := 6
@export var cell_scene: PackedScene
@export var cell_size := Vector2(30, 30)
## 横向步距 = 格宽 + 该间隙（原生 30 + 2）。
@export var horizontal_gap := 2.0
## 四帧格底：范围内常态／选中、超范围常态／选中（`SlotFrame.Frame` 的顺序）。
@export var cell_frames: Array[Texture2D] = []

var entries: Array = []
## 全局上限（精灵上限、袋容量等），决定总页数与空栏位数量。
var capacity := 0
var cursor := 0

var _cells: Array[Button] = []
var _describe: Callable
var _page := 0


func _ready() -> void:
	_build_cells()


func _build_cells() -> void:
	if not _cells.is_empty() or cell_scene == null:
		return
	for slot in columns:
		var cell := cell_scene.instantiate() as Button
		cell.focus_mode = Control.FOCUS_NONE
		cell.position = Vector2(slot * (cell_size.x + horizontal_gap), 0.0)
		cell.size = cell_size
		cell.pressed.connect(_on_cell_pressed.bind(slot))
		$Cells.add_child(cell)
		_cells.append(cell)
	$Scrollbar.position = Vector2(columns * (cell_size.x + horizontal_gap) - 1.0, 0.0)


## `data` 是已占用的条目（长度可小于 `total_capacity`），`describe` 的签名是
## `(entry: Variant, index: int) -> Dictionary`，返回 `icon`／`grade`／`quantity`／
## `marked`／`equipped`／`marker_texture`；空栏位由组件自己清空。
func bind(data: Array, total_capacity: int, describe: Callable) -> void:
	_build_cells()
	entries = data
	capacity = maxi(0, total_capacity)
	_describe = describe
	cursor = clampi(cursor, 0, maxi(0, _occupied() - 1))
	_render()


func set_cursor(index: int) -> void:
	cursor = clampi(index, 0, maxi(0, _occupied() - 1))
	_render()


func move(step: int) -> void:
	var count := _occupied()
	if count <= 0:
		return
	cursor = posmod(cursor + step, count)
	_render()
	focused.emit(cursor)


func activate() -> void:
	if cursor >= 0 and cursor < _occupied():
		activated.emit(cursor)


func cell(slot: int) -> Button:
	return _cells[slot] if slot >= 0 and slot < _cells.size() else null


func _occupied() -> int:
	return mini(capacity, entries.size())


func _render() -> void:
	if _cells.is_empty():
		return
	var count := _occupied()
	_page = int(cursor / columns) if count > 0 else 0
	for slot in _cells.size():
		var index := _page * columns + slot
		var entry: Variant = entries[index] if index < count else null
		var cell := _cells[slot]
		cell.visible = true
		cell.disabled = entry == null
		var info: Dictionary = _describe.call(entry, index) \
			if entry != null and _describe.is_valid() else {}
		var frame := _frame_for(entry != null, index == cursor)
		if cell.has_method("present_cell"):
			cell.call("present_cell", info.get("icon"), frame, index == cursor,
				info.get("grade"), info.get("quantity", 0), info.get("marked", false),
				info.get("equipped", false), info.get("marker_texture"))
	var pages := maxi(1, ceili(float(capacity) / float(columns)))
	$Scrollbar.call("set_page", _page, pages)


func _frame_for(in_range: bool, focused: bool) -> Texture2D:
	var index := (0 if in_range else 2) + (1 if focused else 0)
	return cell_frames[index] if index < cell_frames.size() else null


func _on_cell_pressed(slot: int) -> void:
	var index := _page * columns + slot
	if index >= _occupied():
		return
	cursor = index
	_render()
	focused.emit(index)
	activated.emit(index)
