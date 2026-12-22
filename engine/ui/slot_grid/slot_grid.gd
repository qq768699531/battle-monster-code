extends Control

## 通用栏位选择框：物品、精灵或任意条目共用。
##
## 外部只给「条目数组 + 全局上限 + 一个绘制回调」；空栏位也始终实例化并显示，
## 选中/翻页/滚动条几何都在这里。条目可以是物品号、精灵记录或任何 Variant，
## 单元格场景由 `cell_scene` 决定（物品格／精灵球格等）。

signal focused(index: int)
signal activated(index: int)

@export var columns := 6
## 每个页面的行数；1 行 = 物品／精灵表，3 行 = 网络商店／商店货架。
@export var rows := 1
@export var cell_scene: PackedScene
@export var cell_size := Vector2(30, 30)
## 横向步距 = 格宽 + 该间隙（原生 30 + 2）。
@export var horizontal_gap := 2.0
const SCROLLBAR_WIDTH := 13.0
const SCROLLBAR_HEIGHT := 33.0
## 四帧格底：范围内常态／选中、超范围常态／选中（`SlotFrame.Frame` 的顺序）。
@export var cell_frames: Array[Texture2D] = []
## 没有稀有度的物品统一用白框；是否画边框不再交给页面决定。
const DEFAULT_BORDER := Color.WHITE

var entries: Array = []
## 全局上限（精灵上限、袋容量等），决定总页数与空栏位数量。
var capacity := 0
var cursor := 0
## 弹窗占用输入时，在格子改变光标之前拒绝点击和滚动。
var input_blocked: Callable
## 页面可以暂时关闭高亮（例如网络页还没进入货架导航时不画选中框）。
## 它是渲染状态的一部分：赋值即重画，页面先画后改也不会把选中框/呼吸停在上一帧。
var focus_enabled := true:
	set(value):
		if focus_enabled == value:
			return
		focus_enabled = value
		_render()

var _cells: Array[Button] = []
var _describe: Callable
## 可见窗口的顶行：光标走到窗口外时窗口按**行**滑一步，而不是整页跳。
var _first_row := 0


func _ready() -> void:
	_resize_cells()
	$_Scrollbar.scrolled.connect(_on_scroll)


func _resize_cells() -> void:
	var count := maxi(0, columns * rows)
	if cell_scene == null or _cells.size() == count:
		return
	# 只回收缩行时多出的格子，帧末删除前仍由父节点管理。
	while _cells.size() > count:
		var removed: Button = _cells.pop_back()
		removed.hide()
		removed.queue_free()
	for slot in range(_cells.size(), count):
		var cell := cell_scene.instantiate() as Button
		cell.focus_mode = Control.FOCUS_NONE
		cell.position = Vector2((slot % columns) * (cell_size.x + horizontal_gap),
			(slot / columns) * (cell_size.y + horizontal_gap))
		cell.size = cell_size
		cell.pressed.connect(_on_cell_pressed.bind(slot))
		$Cells.add_child(cell)
		_cells.append(cell)
	var cells_width := columns * (cell_size.x + horizontal_gap)
	var cells_height := rows * (cell_size.y + horizontal_gap) - horizontal_gap
	$Cells.size = Vector2(cells_width, cells_height)
	$_Scrollbar.position = Vector2(cells_width, 1.0)
	$_Scrollbar.size.y = maxf(cells_height - 2.0, 1.0)
	# 滚动条属于组件自身：宽度一起算进控件尺寸，页面只摆这一个节点。
	custom_minimum_size = Vector2(cells_width + SCROLLBAR_WIDTH,
		maxf(cells_height, SCROLLBAR_HEIGHT))
	size = custom_minimum_size


## `data` 是已占用的条目（长度可小于 `total_capacity`），`describe` 的签名是
## `(entry: Variant, index: int) -> Dictionary`，返回 `icon`／`grade`／`quantity`／
## `marked`／`equipped`／`marker_texture`；空栏位由组件自己清空。
func bind(data: Array, total_capacity: int, describe: Callable) -> void:
	set_capacity(total_capacity)
	present_entries(data, describe)


func begin_selection(total_capacity: int, index: int) -> void:
	entries = []
	capacity = maxi(0, total_capacity)
	cursor = clampi(index, 0, maxi(0, _navigable() - 1))
	_first_row = 0
	_reveal_cursor()


func set_capacity(total_capacity: int) -> void:
	capacity = maxi(0, total_capacity)
	cursor = clampi(cursor, 0, maxi(0, capacity - 1))
	_reveal_cursor()


func present_entries(data: Array, describe: Callable) -> void:
	_resize_cells()
	entries = data
	_describe = describe
	_render()


func set_cursor(index: int) -> void:
	cursor = clampi(index, 0, maxi(0, _navigable() - 1))
	_reveal_cursor()
	_render()


## 方向键的一步：±1 横向、±columns 纵向；列末/行末回到本行/本列的另一端。
func move_step(step: int) -> void:
	if step == 0 or capacity <= 0:
		return
	if absi(step) == 1:
		_move(step, 0)
	elif absi(step) == columns:
		_move(0, signi(step))
	else:
		_move(0, signi(step))


func _move(dx: int, dy: int) -> void:
	var count := _navigable()
	if count <= 0:
		return
	var total_rows := maxi(1, ceili(float(count) / float(columns)))
	var row := int(cursor / columns)
	var col := cursor % columns
	if dx != 0:
		for offset in range(1, columns + 1):
			var next_col := posmod(col + dx * offset, columns)
			var target := row * columns + next_col
			if target < count:
				_set_cursor_silent(target)
				return
	if dy != 0:
		for offset in range(1, total_rows + 1):
			var next_row := posmod(row + dy * offset, total_rows)
			var target := next_row * columns + col
			if target < count:
				_set_cursor_silent(target)
				return


## 光标可到的格数：按整行算（至少铺满一个窗口），包含超过上限的 X 格；X 格能落光标、不能确认。
func _navigable() -> int:
	if capacity <= 0:
		return 0
	var total_rows := maxi(rows, ceili(float(capacity) / float(columns)))
	return total_rows * columns


func _set_cursor_silent(index: int) -> void:
	set_cursor(index)
	focused.emit(cursor)


func _on_scroll(steps: int) -> void:
	if input_blocked.is_valid() and input_blocked.call():
		return
	move_step(columns * steps)


## 页面运行期改可见行数（商店技能书页 2 行、货架 3 行）。
func set_rows(value: int) -> void:
	var next_rows := maxi(1, value)
	if next_rows == rows:
		return
	rows = next_rows
	_resize_cells()
	set_cursor(cursor)


## 只读：滚动条永远随组件显示，外部没有 show/hide/set_page 入口。
func is_scrollbar_visible() -> bool:
	return $_Scrollbar.visible


func cell(slot: int) -> Button:
	if slot >= 0 and slot < _cells.size():
		return _cells[slot]
	return null


## 页面补画格内内容时，与格框、点击命中共用同一份可见窗口映射。
func visible_index(slot: int) -> int:
	return _first_row * columns + slot


func _occupied() -> int:
	return mini(capacity, entries.size())


func _reveal_cursor() -> void:
	var count_rows := int(ceili(float(_navigable()) / float(columns)))
	# 窗口只跟光标走，而且一次滑一行：光标在窗口内时窗口不动；走出去了才滚到刚好含住它。
	if count_rows <= rows:
		_first_row = 0
	else:
		var cursor_row := int(cursor / columns)
		if cursor_row < _first_row:
			_first_row = cursor_row
		elif cursor_row >= _first_row + rows:
			_first_row = cursor_row - rows + 1
		_first_row = clampi(_first_row, 0, count_rows - rows)


func _render() -> void:
	if _cells.is_empty():
		return
	var count: int = _occupied()
	var count_rows: int = ceili(float(_navigable()) / float(columns))
	for slot in _cells.size():
		var index := visible_index(slot)
		var entry: Variant = null
		if index < count:
			entry = entries[index]
		var cell := _cells[slot]
		cell.visible = true
		# 三种栏位：有内容、上限内的空位、超过上限的禁用位（X 框）；禁用位也能被光标选中，
		# 是否禁用只靠 `_frame_for` 的框面表达，不能靠 `Button.disabled`（那会连点击和光标都收不到）。
		var in_range := index < capacity
		cell.disabled = false
		var info: Dictionary = {}
		if entry != null and _describe.is_valid():
			info = _describe.call(entry, index)
		# 有内容的栏位至少白框（稀有度只换颜色）；空位/禁用位没有品级，不画边框但空位可选中。
		var grade: Variant = null
		if entry != null:
			grade = info.get("grade")
			if not grade is Color or (grade as Color).a <= 0.0:
				grade = DEFAULT_BORDER
		var frame := _frame_for(in_range, focus_enabled and index == cursor)
		if cell.has_method("present_cell"):
			cell.call("present_cell", info.get("icon"), frame, focus_enabled and index == cursor,
				grade, info.get("quantity", 0), info.get("marked", false),
				info.get("equipped", false), info.get("marker_texture"))
	var scroll_steps := maxi(1, count_rows - rows + 1)
	present_scrollbar(_first_row, scroll_steps)


func present_scrollbar(row: int, pages: int) -> void:
	$_Scrollbar.show()
	$_Scrollbar.set_page(row, pages)


func _frame_for(in_range: bool, focused: bool) -> Texture2D:
	var index := 2
	if in_range:
		index = 0
	if focused:
		index += 1
	if index < cell_frames.size():
		return cell_frames[index]
	return null


func _on_cell_pressed(slot: int) -> void:
	if input_blocked.is_valid() and input_blocked.call():
		return
	var index := visible_index(slot)
	if index >= _navigable():
		return
	var already := index == cursor
	set_cursor(index)
	focused.emit(index)
	# 鼠标第一次点新格只切光标；再点当前格才交给页面处理“确认”。禁用格只能停光标，不能确认。
	if already and index < capacity:
		activated.emit(index)
