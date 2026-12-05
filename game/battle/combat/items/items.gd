extends Control
## 战斗道具窗口。

signal chosen(item: Dictionary)
signal cancelled

const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")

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


func _ready() -> void:
	$Window.set_content(_body)
	$Window.set_body_content(_body)
	$Window.transition_finished.connect(_transition_finished)
	_body.connect_cells(_select_cell)


func _select_cell(slot: int) -> void:
	select(scroll_start + slot, true)


## `previous` 只在从目标选择退回道具窗口时传入（原生保留光标位置），其余情况从第一格开始。
func open_items(kind: String, progress: Dictionary, presentation: RefCounted,
		previous: Dictionary = {}) -> bool:
	mode = kind
	_progress = progress
	_presentation = presentation
	rows = Menu.native_inventory_rows(progress, presentation.catalog,
		ItemInventoryRules.Bag.CAPTURE_BALLS if mode == "capture" else ItemInventoryRules.Bag.ITEMS)
	if mode == "item":
		# 普通道具页只列消耗品（19–30 号是属性提升类，归战斗外使用）加上 7020 这件战斗道具。
		rows = rows.filter(func(item: Dictionary) -> bool:
			var consumable := int(item.type) == ItemKind.Kind.CONSUMABLE and \
				not int(item.index) in range(19, 31)
			return consumable or int(item.id) == ItemKind.id_of(ItemKind.Kind.GROUP_7, 20))
	selected = clampi(int(previous.get("selected", 0)), 0, maxi(0, slot_count() - 1))
	scroll_start = 0
	_accepted = false
	show()
	_render()
	$Window.open_window()
	return true


func slot_count() -> int:
	return maxi(18, ceili(float(rows.size()) / 6.0) * 6)


func handle_key(key: String) -> void:
	if $Window.is_transitioning():
		return
	if key in ["Escape", "Backspace"]:
		_accepted = false
		$Window.close_window()
	elif key in ["Enter", "Space"]:
		_confirm()
	elif key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"]:
		select(posmod(selected + {"ArrowLeft": -1, "ArrowRight": 1, "ArrowUp": -6, "ArrowDown": 6}[key], slot_count()))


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
	var row := selected / 6
	if selected < scroll_start:
		scroll_start = row * 6
	elif selected >= scroll_start + 18:
		scroll_start = (row - 2) * 6
	$Window.set_title(_presentation.message(
		Msg.Id.CAPTURE_WINDOW_TITLE if mode == "capture" else Msg.Id.ITEM_WINDOW_TITLE))
	_body.set_category(categories[int(mode == "capture")])
	_body.set_notice("当前进度未记录背包" if not _progress.has("inventory") else \
		"没有可用道具" if rows.is_empty() else "")
	var balance: Variant = _progress.get("parameter", {}).get("moneyBalance")
	_body.present_totals("%d/%d" % [rows.size(), capacity], balance)
	for slot in 18:
		var index := scroll_start + slot
		var cell: ItemCell = _body.cell(slot)
		var focused := index == selected
		var cell_item: Dictionary = rows[index] if index < rows.size() else {}
		cell.present_cell(_presentation.item_texture(cell_item), frames[int(focused)], focused,
			_presentation.item_color(cell_item), int(cell_item.get("quantity", 0)))
	var item: Dictionary = rows[selected] if selected < rows.size() else {}
	_body.present_detail(int(item.get("id", -1)), maxi(1, int(item.get("quantity", 1))),
		4 if mode == "capture" else 0)
	_body.set_page(row, capacity / 6)


func playback_state() -> Dictionary:
	return {"selected": selected, "scroll_start": scroll_start}
