extends Control
## 装备和战斗道具窗口共用的布局；页面负责数据和选择逻辑。

@onready var _category: TextureRect = $Category
@onready var _notice = $Notice
@onready var _grid: GridContainer = $Grid
@onready var _count = $Count
@onready var _money: CurrencyAmount = $Money
@onready var _detail = $DetailFrame
@onready var _scrollbar = $Scrollbar


func connect_cells(selection: Callable) -> void:
	for slot in _grid.get_child_count():
		_grid.get_child(slot).pressed.connect(selection.bind(slot))


func cell(slot: int) -> ItemCell:
	return _grid.get_child(slot) as ItemCell


func set_category(texture: Texture2D) -> void:
	_category.texture = texture


func set_notice(text: String) -> void:
	_notice.text = text


func present_totals(count: String, balance: Variant) -> void:
	_count.present(count)
	_money.present_balance(balance)


func present_detail(item_id: int, quantity: int, category: int) -> void:
	_detail.present_id(item_id, quantity, category)


func set_page(row: int, pages: int) -> void:
	_scrollbar.set_page(row, pages)
