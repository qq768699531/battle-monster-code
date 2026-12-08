extends Control
## 调试物品目录：复用商店的类型页签、格子和详情控件，只发出选择。

signal selected(item_id: int)
signal back_requested

const InventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const BAGS := [0, 1, 2]
const TAB_SHEET := "common/ui_window/frame-014"

@onready var window: Control = $Window
@onready var _body: Control = $Body
@onready var _list_frame: Control = $Body/ListFrame
@onready var _grid: Control = $Body/Grid
@onready var _detail: Control = $Body/Detail
@onready var _tabs: Array[Button] = [$Body/Tab0, $Body/Tab1, $Body/Tab2]

var _assets: Node
var _catalog: GameplayData
var _records: Array[ItemDefinition] = []
var _cursor := 0


func _ready() -> void:
	window.set_content(_body)
	window.set_body_content(_body)
	_grid.bind_tabs(_tabs)
	_grid.focused.connect(_focused)
	_grid.activated.connect(_activated)
	_grid.submitted.connect(_select)
	_grid.changed.connect(_changed)
	_grid.category_changed.connect(_category_changed)
	_grid.exit_requested.connect(back_requested.emit)
	_grid.fallback = _fallback
	for index in _tabs.size():
		_tabs[index].pressed.connect(_grid.press_tab.bind(index))


func present(assets: Node, catalog: GameplayData) -> void:
	_assets = assets
	_catalog = catalog
	_grid.set_categories(BAGS.size())
	_grid.category = 0
	_grid.zone = 0
	_grid.navigation = true
	_cursor = 0
	window.set_title("获得物品")
	var sheet: AtlasTexture = _assets.load_sprite(TAB_SHEET)
	if sheet == null:
		push_error("物品目录缺少页签贴图")
		return
	var frames: Array = []
	for bag in BAGS:
		var pair: Array = []
		for row in 2:
			var frame := AtlasTexture.new()
			frame.atlas = sheet.atlas
			frame.region = Rect2(33 * bag, 30 * row, 33, 30)
			pair.append(frame)
		frames.append(pair)
	_grid.present_tabs(frames)
	_rebuild()
	show()
	window.open_window()


func handle_key(key: String) -> bool:
	if window.is_transitioning():
		return true
	return _grid.handle_key(key)


func _fallback(key: String) -> bool:
	if key in ["Escape", "Backspace"]:
		back_requested.emit()
		return true
	return false


func _category_changed(_index: int) -> void:
	_cursor = 0
	_rebuild()


func _rebuild() -> void:
	_records.clear()
	for item: ItemDefinition in _catalog.items:
		var bag := InventoryRules.bag_of(item.type, item.index)
		if bag == BAGS[_grid.category] or \
				(_grid.category == 0 and bag == InventoryRules.Bag.CAPTURE_BALLS):
			_records.append(item)
	_records.sort_custom(func(a: ItemDefinition, b: ItemDefinition) -> bool: return a.id < b.id)
	_render()


func _render() -> void:
	_grid.focus_enabled = _grid.navigation and _grid.zone == 1
	var capacity := maxi(18, _records.size())
	_grid.bind(_records, capacity, _describe)
	_grid.set_cursor(_cursor)
	_list_frame.present_count(_records.size(), capacity)
	var item: ItemDefinition = null
	if _cursor >= 0 and _cursor < _records.size():
		item = _records[_cursor]
	if item == null:
		_detail.present_id(-1)
	else:
		var equipment := 0
		if item.type == ItemKind.Kind.EQUIPMENT:
			equipment = 1
		_detail.present_id(item.id, 1, equipment)


func _describe(item: ItemDefinition, _index: int) -> Dictionary:
	var icon: Variant = null
	if item.icon >= 0:
		icon = _assets.item_icon(item.icon)
	return {"icon": icon, "grade": SlotGrade.of(item.grade_index, false)}


func _focused(index: int) -> void:
	_cursor = index
	if not _grid.navigation or _grid.zone != 1:
		_grid.focus_grid()
	else:
		_render()


func _activated(index: int) -> void:
	_cursor = index
	_select()


func _changed() -> void:
	_cursor = _grid.cursor()
	_render()


func _select() -> void:
	if _cursor >= 0 and _cursor < _records.size():
		selected.emit(_records[_cursor].id)
