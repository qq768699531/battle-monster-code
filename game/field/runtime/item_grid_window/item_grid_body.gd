extends Control

## 六列物品窗共用正文。可切换的页签使用格阵导航，单一分类由业务页面处理选择。
## item_grid_page 的 Box4 标题高从原生 16 调为 14，上下内框在 y=17、224。
## 分类图标始于 y=20，详情最后一行在 y=221，正文上下各留 2 像素。
@export_range(2, 3) var rows := 3:
	set(value):
		rows = clampi(value, 2, 3)
		if is_node_ready():
			_apply_rows()
@export var show_balance := true:
	set(value):
		show_balance = value
		if is_node_ready():
			$ListFrame.show_right_content = value

var visible_slots: int:
	get:
		return grid.rows * grid.columns

@onready var grid: Control = $Grid
@onready var detail: Control = $Detail
@onready var notice: Control = $Notice
@onready var _tabs: Array[Button] = [$Tab0, $Tab1, $Tab2]


func _ready() -> void:
	$ListFrame.show_right_content = show_balance
	_apply_rows()


## Field_Item_DrawList:274–335。缩减行数时将释放的高度分给详情，保持底边不变。
func _apply_rows() -> void:
	if grid.rows == rows:
		return
	grid.set_rows(rows)
	var delta_y: float = grid.slot_grid.size.y - grid.size.y
	grid.size.y += delta_y
	$ListFrame.size.y += delta_y
	detail.position.y += delta_y
	detail.content_height -= delta_y


func show_category(texture: Texture2D) -> void:
	$Category.texture = texture
	$Category.show()


func bind_categories(blocked := Callable()) -> void:
	grid.slot_grid.input_blocked = blocked
	grid.bind_tabs(_tabs)
	for index in _tabs.size():
		_tabs[index].pressed.connect(_press_tab.bind(index))


func _press_tab(index: int) -> void:
	var blocked: Callable = grid.slot_grid.input_blocked
	if not blocked.is_valid() or not blocked.call():
		grid.press_tab(index)


func present_categories(sheet: AtlasTexture, groups: Array) -> void:
	if sheet == null:
		push_error("物品列表缺少分类页签")
		return
	var frames := []
	for group in groups:
		var pair := []
		for row in 2:
			var frame := AtlasTexture.new()
			frame.atlas = sheet.atlas
			frame.region = Rect2(33 * group, 30 * row, 33, 30)
			pair.append(frame)
		frames.append(pair)
	grid.present_tabs(frames)


func cell(slot: int) -> ItemCell:
	return grid.cell(slot) as ItemCell


func set_page(row: int, pages: int) -> void:
	grid.slot_grid.present_scrollbar(row, pages)


func present_count(current: int, maximum: int) -> void:
	$ListFrame.present_count(current, maximum)


func present_balance(value: Variant) -> void:
	$ListFrame.present_balance(value)


func show_price(value: int, wide := false) -> void:
	var price: CurrencyAmount = $Price
	price.length = 60.0 if wide else 48.0
	price.offset_left = price.offset_right - price.length
	price.present(value)
	price.show()


func set_custom_detail(panel: Control) -> void:
	panel.reparent(self, false)
	panel.position = detail.position
	panel.size = detail.size
	move_child(panel, detail.get_index())
	detail.hide()
