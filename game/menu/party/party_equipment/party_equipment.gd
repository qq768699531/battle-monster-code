extends Control
## 装备页持有光标和可见区；确认时按当前背包解析道具 ID，交给菜单提交。

const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")

## 宿主页要开合这个框时，走这个成员（页面根不代为转发窗口信号）。
@onready var window: Control = $Window

var host: Control
var _grid: GridContainer
var _selected := 0
var _first_index := 0


func _ready() -> void:
	var body: Control = $Body
	$Window.set_content(body)
	$Window.set_body_content(body)
	host = get_parent()
	$Window.transition_finished.connect(func(opened: bool):
		if not opened:
			host.party_equip_open = false
			host._render_content())
	_grid = $Window/Bounds/Content/Layout/Body/Grid
	for slot in range(_grid.get_child_count()):
		var button: Button = _grid.get_child(slot)
		button.pressed.connect(func():
			_select(_first_index + slot))


func reset_selection() -> void:
	_selected = 0
	_first_index = 0


func _equipment_rows() -> Array[Dictionary]:
	return ItemInventoryRules.rows_for_bag(host._presentation_progress(),
		host.gameplay_catalog, ItemInventoryRules.Bag.EQUIPMENT)


func _slot_count(count: int) -> int:
	return maxi(_grid.get_child_count(), ceili(float(count) / _grid.columns) * _grid.columns)


func _select(index: int, wrap := false) -> void:
	if not host.party_equip_open or window.is_transitioning():
		return
	var capacity := _slot_count(_equipment_rows().size())
	if wrap:
		index = posmod(index, capacity)
	elif index < 0 or index >= capacity:
		return
	_selected = index
	host.notice = ""
	host._render_content()


func handle_key(key: String) -> bool:
	if window.is_transitioning():
		return true
	if key in ["Escape", "Backspace"]:
		host.notice = ""
		window.close_window()
	elif key in ["Enter", "Space"]:
		var rows := _equipment_rows()
		if _selected < rows.size():
			host.equip_selected_party_member(int(rows[_selected].id))
	elif key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"]:
		var direction: int = {"ArrowLeft": -1, "ArrowRight": 1,
			"ArrowUp": -_grid.columns, "ArrowDown": _grid.columns}[key]
		_select(_selected + direction, true)
	return true


func _render_party_equipment() -> void:
	var rows := _equipment_rows()
	var capacity := _slot_count(rows.size())
	_selected = clampi(_selected, 0, capacity - 1)
	var selected_row := _selected / _grid.columns
	var visible_rows := _grid.get_child_count() / _grid.columns
	var total_rows := capacity / _grid.columns
	var first_row := clampi(_first_index / _grid.columns, 0, total_rows - visible_rows)
	if selected_row < first_row:
		first_row = selected_row
	elif selected_row >= first_row + visible_rows:
		first_row = selected_row - visible_rows + 1
	_first_index = first_row * _grid.columns
	window.set_title(host._menu_text(76))
	$Window/Bounds/Content/Layout/Body/Count.present("%d/%d" % [rows.size(), capacity])
	var balance: Variant = host._presentation_progress().get("parameter", {}).get("moneyBalance")
	($Window/Bounds/Content/Layout/Body/Money as CurrencyAmount).present_balance(balance)
	for slot in range(_grid.get_child_count()):
		var index := _first_index + slot
		var cell := _grid.get_child(slot) as ItemCell
		var is_selected := index == _selected
		var frame_index := 0
		if is_selected:
			frame_index = 1
		var frame: Texture2D = host._party_frames[frame_index]
		var icon: Texture2D = null
		var grade: Variant = null
		var quantity := 0
		if index < rows.size():
			var item: Dictionary = rows[index]
			var icon_id: int = host._item_icon_id(int(item["id"]))
			if icon_id >= 0:
				icon = host._assets.item_icon(icon_id)
			var grade_index: Variant = item.get("grade_index")
			if grade_index is int:
				grade = host._native_grade_color(grade_index, false)
			quantity = int(item.quantity)
		cell.present_cell(icon, frame, is_selected, grade, quantity)
	var selected: Dictionary = {}
	if _selected < rows.size():
		selected = rows[_selected]
	$Window/Bounds/Content/Layout/Body/DetailFrame.present_id(int(selected.get("id", -1)),
		maxi(1, int(selected.get("quantity", 1))), 1)
	$Window/Bounds/Content/Layout/Body/Scrollbar.set_page(selected_row, total_rows)
