extends Control

const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")

## 宿主页要开合这个框时，走这个成员（页面根不代为转发窗口信号）。
@onready var window: Control = $Window

var host: Control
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
	for slot in range(18):
		var button: Button = $Window/Bounds/Content/Layout/Body/Grid.get_child(slot)
		button.pressed.connect(func():
			host._select_party_equipment(_first_index + slot))


func slot_count() -> int:
	var rows: Array = ItemInventoryRules.rows_for_bag(host._presentation_progress(),
		host.gameplay_catalog, ItemInventoryRules.Bag.EQUIPMENT)
	return maxi(18, ceili(float(rows.size()) / 6.0) * 6)


func _move_selection(direction: int) -> void:
	host._select_party_equipment(posmod(host.selected_equipment_index + direction,
		slot_count()))


func handle_key(key: String) -> bool:
	if $Window.is_transitioning():
		return true
	if key in ["Escape", "Backspace"]:
		host.notice = ""
		$Window.close_window()
	elif key in ["Enter", "Space"]:
		host.equip_selected_party_member()
	elif key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"]:
		var direction: int = {"ArrowLeft": -1, "ArrowRight": 1,
			"ArrowUp": -6, "ArrowDown": 6}[key]
		_move_selection(direction)
	return true


func _render_party_equipment() -> void:
	var rows: Array = ItemInventoryRules.rows_for_bag(host._presentation_progress(),
		host.gameplay_catalog, ItemInventoryRules.Bag.EQUIPMENT)
	var capacity := slot_count()
	host.selected_equipment_index = clampi(host.selected_equipment_index, 0, capacity - 1)
	var selected_row: int = host.selected_equipment_index / 6
	var first_row := clampi(int(host.equipment_scroll_start / 6), 0, capacity / 6 - 3)
	if selected_row < first_row:
		first_row = selected_row
	elif selected_row >= first_row + 3:
		first_row = selected_row - 2
	_first_index = first_row * 6
	host.equipment_scroll_start = _first_index
	window.set_title(host._menu_text(76))
	$Window/Bounds/Content/Layout/Body/Count.present("%d/%d" % [rows.size(), capacity])
	var balance: Variant = host._presentation_progress().get("parameter", {}).get("moneyBalance")
	($Window/Bounds/Content/Layout/Body/Money as CurrencyAmount).present_balance(balance)
	for slot in range(18):
		var index := _first_index + slot
		var cell := $Window/Bounds/Content/Layout/Body/Grid.get_child(slot) as ItemCell
		var is_selected: bool = index == host.selected_equipment_index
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
	if host.selected_equipment_index < rows.size():
		selected = rows[host.selected_equipment_index]
	$Window/Bounds/Content/Layout/Body/DetailFrame.present_id(int(selected.get("id", -1)),
		maxi(1, int(selected.get("quantity", 1))), 1)
	host._pages.items._update_scrollbar($Window/Bounds/Content/Layout/Body/Scrollbar, selected_row, capacity / 6)
