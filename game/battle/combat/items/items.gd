extends Control
## 战斗道具窗口。

signal chosen(item: Dictionary)
signal cancelled

const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const TypedGrid = preload("res://engine/ui/typed_item_grid/typed_item_grid.gd")

@export var categories: Array[Texture2D] = []
@export var frames: Array[Texture2D] = []

var rows: Array[Dictionary] = []
var selected := 0
var scroll_start := 0
var mode := "item"
var _accepted := false
var _presentation: RefCounted
var _progress: Dictionary

@onready var _body = $Body
@onready var _grid: TypedGrid = _body.grid


func _ready() -> void:
	$Window.set_content(_body)
	$Window.set_body_content(_body)
	$Window.transition_finished.connect(_transition_finished)
	for slot in range(_grid.rows * _grid.columns):
		_body.cell(slot).pressed.connect(_select_cell.bind(slot))


func _select_cell(slot: int) -> void:
	select(scroll_start + slot, true)


## `previous` 只在从目标选择退回道具窗口时传入（原生保留光标位置），其余情况从第一格开始。
func open_items(kind: String, progress: Dictionary, presentation: RefCounted,
		previous: Dictionary = {}) -> bool:
	mode = kind
	_progress = progress
	_presentation = presentation
	var bag := ItemInventoryRules.Bag.ITEMS
	if mode == "capture":
		bag = ItemInventoryRules.Bag.CAPTURE_BALLS
	rows = ItemInventoryRules.rows_for_bag(progress, presentation.catalog, bag)
	if mode == "item":
		# 普通道具页只列消耗品（19–30 号是属性提升类，归战斗外使用）加上 7020 这件战斗道具。
		rows = rows.filter(func(item: Dictionary) -> bool:
			var consumable := int(item.type) == ItemKind.Kind.CONSUMABLE and \
				not int(item.index) in range(19, 31)
			return consumable or int(item.id) == ItemKind.id_of(ItemKind.Kind.CASH_ITEM, 20))
	selected = clampi(int(previous.get("selected", 0)), 0, maxi(0, slot_count() - 1))
	scroll_start = 0
	_accepted = false
	show()
	_render()
	$Window.open_window()
	return true


func slot_count() -> int:
	return maxi(_grid.rows, ceili(float(rows.size()) / _grid.columns)) * _grid.columns


func handle_key(key: String) -> void:
	if $Window.is_transitioning():
		return
	if key in ["Escape", "Backspace"]:
		_accepted = false
		$Window.close_window()
	elif key in ["Enter", "Space"]:
		_confirm()
	elif key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"]:
		var step: int = {"ArrowLeft": -1, "ArrowRight": 1,
			"ArrowUp": -_grid.columns, "ArrowDown": _grid.columns}[key]
		select(posmod(selected + step, slot_count()))


func select(index: int, activate: bool = false) -> void:
	if $Window.is_transitioning():
		return
	if activate and index == selected:
		_confirm()
	else:
		selected = index
		_render()


func _confirm() -> void:
	if selected >= rows.size():
		return
	_accepted = true
	$Window.close_window()


func _transition_finished(opened: bool) -> void:
	if opened or not visible:
		return
	hide()
	if _accepted:
		_accepted = false
		chosen.emit(rows[selected].duplicate(true))
	else:
		cancelled.emit()


func _render() -> void:
	var capacity := slot_count()
	var row := selected / _grid.columns
	var visible_slots := _grid.rows * _grid.columns
	if selected < scroll_start:
		scroll_start = row * _grid.columns
	elif selected >= scroll_start + visible_slots:
		scroll_start = (row - _grid.rows + 1) * _grid.columns
	var title := Msg.Id.ITEM_WINDOW_TITLE
	if mode == "capture":
		title = Msg.Id.CAPTURE_WINDOW_TITLE
	$Window.set_title(_presentation.message(title))
	_body.show_category(categories[int(mode == "capture")])
	var notice := ""
	if not _progress.has("inventory"):
		notice = "当前进度未记录背包"
	elif rows.is_empty():
		notice = "没有可用道具"
	_body.notice.text = notice
	_body.notice.visible = not notice.is_empty()
	var balance: Variant = _progress.get("parameter", {}).get("moneyBalance")
	_body.present_count(rows.size(), capacity)
	_body.present_balance(balance)
	for slot in visible_slots:
		var index := scroll_start + slot
		var cell: ItemCell = _body.cell(slot)
		var focused := index == selected
		var cell_item: Dictionary = {}
		if index < rows.size():
			cell_item = rows[index]
		cell.present_cell(_presentation.item_texture(cell_item), frames[int(focused)], focused,
			_presentation.item_color(cell_item), int(cell_item.get("quantity", 0)))
	var item: Dictionary = {}
	if selected < rows.size():
		item = rows[selected]
	var detail_mode := 0
	if mode == "capture":
		detail_mode = 4
	_body.detail.present_id(int(item.get("id", -1)), maxi(1, int(item.get("quantity", 1))),
		detail_mode)
	_body.set_page(row, capacity / _grid.columns)


func playback_state() -> Dictionary:
	return {"selected": selected, "scroll_start": scroll_start}
