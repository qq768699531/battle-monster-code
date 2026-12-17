extends Control

const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")

const TypedItemGrid = preload("res://engine/ui/typed_item_grid/typed_item_grid.gd")

var host: Control
@onready var actions: Control = $ActionAnchor/Actions
## 页签与格子导航（进入/离页、两档焦点、格子四向移动）由通用组件统一实现。
@onready var grid: TypedItemGrid = $Grid


func _ready() -> void:
	host = get_parent()
	grid.navigation = false
	grid.zone = 0
	grid.set_categories(ItemInventoryRules.BAG_COUNT)
	grid.bind_tabs($Categories.get_children())
	for category in range(ItemInventoryRules.BAG_COUNT):
		var button: Button = $Categories.get_child(category)
		button.pressed.connect(_select_category.bind(category))
	grid.focused.connect(_on_item_focused)
	grid.activated.connect(_on_item_activated)
	grid.changed.connect(_on_navigation_changed)
	grid.submitted.connect(func() -> void: host.open_selected_item_actions())
	grid.fallback = _on_navigation_fallback


## 点页签：与格阵同一套状态（换档 + 焦点回到类型行），页面只负责重画。
func _select_category(index: int) -> void:
	grid.press_tab(index)


func _on_item_focused(_index: int) -> void:
	if host.item_discard_open or host.item_target_open:
		return
	host.item_actions_open = false
	grid.zone = 1
	grid.navigation = true
	host.notice = ""
	host._render_content()


func _on_item_activated(_index: int) -> void:
	if host.item_discard_open or host.item_target_open:
		return
	host.open_selected_item_actions()


func _describe_item(entry: Variant, index: int) -> Dictionary:
	var row: Dictionary = entry
	var grade: Variant = host._native_grade_color(int(row.get("grade_index", -1)), false)
	var icon_id: int = host._item_icon_id(int(row.get("id", -1)))
	var icon: Variant = null
	if icon_id >= 0:
		icon = host._assets.item_icon(icon_id)
	if not grade is Color:
		grade = null
	return {
		"icon": icon,
		"grade": grade,
		"quantity": int(row.get("quantity", 0)),
		"marked": index == grid.cursor() and grid.navigation,
	}


func configure_bag() -> void:
	grid.set_rows(host._item_visible_rows())
	grid.set_capacity(host.item_capacity())


## 分级按键：子页（丢弃/动作/转移目标）先吃掉，剩下全部交给通用栏位组件。
## 页签、焦点归 TypedItemGrid，光标与可见起点归 SlotGrid。
func handle_key(key: String) -> bool:
	if host.item_discard_open:
		return host._pages.item_discard.handle_key(key)
	if host.item_actions_open:
		return actions.handle_key(key)
	if host.item_target_open:
		return host._pages.item_target.handle_key(key)
	return grid.handle_key(key)


func _on_navigation_changed() -> void:
	configure_bag()
	host.notice = ""
	host._render_content()


## 页面层：还没进导航时按 ↑ 由页面吃掉（原生在这里返回 true 但不做事）。
func _on_navigation_fallback(key: String) -> bool:
	return key == "ArrowUp" and not grid.navigation


func _render_items() -> void:
	var rows: Array = ItemInventoryRules.rows_for_bag(host.story_runtime.progress,
		host.gameplay_catalog, host.selected_bag_category)
	var capacity: int = host.item_capacity()
	var visible_rows: int = grid.rows
	$GridFrameOne.visible = visible_rows == 1
	$GridMaskOne.visible = visible_rows == 1
	$GridFrameTwo.visible = visible_rows == 2
	$GridMaskTwo.visible = visible_rows == 2
	$CountOne.visible = visible_rows == 1
	$CountTwo.visible = visible_rows == 2
	$MoneyOne.visible = visible_rows == 1
	$MoneyTwo.visible = visible_rows == 2
	var money: CurrencyAmount
	if visible_rows == 1:
		money = $MoneyOne as CurrencyAmount
	else:
		money = $MoneyTwo as CurrencyAmount
	var balance: Variant = host.story_runtime.progress.get("parameter", {}).get("moneyBalance")
	money.present_balance(balance)

	var count: Control
	if visible_rows == 1:
		count = $CountOne
	else:
		count = $CountTwo
	if count.configure(host._assets):
		count.present("%d/%d" % [rows.size(), capacity])
	else:
		push_error("Native item count texture is unavailable.")
		count.hide()
	$Grid.present_tabs(host._item_frames,
		not (host.item_actions_open or host.item_discard_open))
	$Grid.cell_frames = host._party_frames
	grid.focus_enabled = grid.navigation and grid.zone == 1
	grid.present_entries(rows, _describe_item)
	_present_details(rows, visible_rows == 1)
	actions.present()
	if host.item_actions_open:
		var cell: Control = grid.cell(grid.cursor() - grid.first_index())
		$ActionAnchor.global_position = Vector2(
			minf(cell.get_global_rect().end.x,
				get_viewport_rect().end.x - actions.position.x - actions.size.x),
			cell.global_position.y)


func _present_details(rows: Array, book: bool) -> void:
	$DetailFrame.visible = not book
	$BookDetailFrame.visible = book
	$DetailFrame.present_id(-1, 1, host.selected_bag_category)
	$BookDetailFrame/HeaderClip.hide()
	$BookDetailFrame/Recipe0.hide()
	$BookDetailFrame/Recipe1.hide()
	$BookDetailFrame/Cost.visible = book
	$BookDetailFrame/Cost.present(0)
	$BookDetailFrame/Unknown.hide()
	if not grid.navigation or grid.zone == 0 or \
			host.selected_item_index >= rows.size() or host.item_target_open:
		return
	var selected: Dictionary = rows[host.selected_item_index]
	if book:
		$BookDetailFrame/HeaderClip.show()
		_present_book(selected)
	else:
		$DetailFrame.present_id(int(selected.get("id", -1)),
		maxi(1, int(selected.get("quantity", 1))), host.selected_bag_category)


func _present_book(selected: Dictionary) -> void:
	var title: Control = $BookDetailFrame/HeaderClip/Content/SelectedItem
	var grade: Variant = host._native_grade_color(int(selected.get("grade_index", -1)), false)
	var color := Color.WHITE
	if grade is Color:
		color = grade
	title.color = color
	title.text = "[ %s ]" % host._item_names.get(selected.get("result_name_record"), "--")
	var layout := TextLayout.layout(title.text, title.theme.default_font, title.theme.default_font_size)
	if not layout.error.is_empty():
		push_error(layout.error)
		return
	var content: HBoxContainer = $BookDetailFrame/HeaderClip/Content
	title.custom_minimum_size.x = minf(layout.lines[0].width, content.size.x - 20)
	content.queue_sort()
	_present_book_result.call_deferred(host._item_names.get(
		selected.get("result_description_record"), "--"))
	var slots: Array = selected.get("detail_slots", [])
	$BookDetailFrame/Unknown.visible = slots.is_empty()
	for index in range(2):
		var row: Control = $BookDetailFrame.get_node("Recipe%d" % index)
		row.visible = index + 1 < slots.size() and slots[index + 1] != 0
		if not row.visible:
			continue
		var encoded: int = slots[index + 1]
		var material_index := encoded & 0xff
		var required := (encoded >> 8) & 0xff
		var owned: int = host.story_runtime.progress.get("inventory", {}).get(str(ItemKind.id_of(ItemKind.Kind.MATERIAL, material_index)), 0)
		row.get_node("Name").text = host._native_catalog_item_name(3, material_index)
		var icon_id: int = host._item_icon_id(ItemKind.id_of(ItemKind.Kind.MATERIAL, material_index))
		row.get_node("Icon").visible = icon_id >= 0
		if icon_id >= 0:
			row.get_node("Icon").texture = host._assets.item_icon(icon_id)
		var source_y := 21
		if owned >= required:
			source_y = 0
		row.get_node("Count").source_y = source_y
		row.get_node("Count").present("%d/%d" % [owned, required])
	$BookDetailFrame/Cost.present(host.Menu.MIX_FEE)


func _present_book_result(text: String) -> void:
	var lines: VBoxContainer = $BookDetailFrame/HeaderClip/Content/Result/Lines
	var label: Control = lines.get_child(0)
	var layout := TextLayout.layout(text, label.theme.default_font, label.theme.default_font_size,
		lines.size.x)
	if not layout.error.is_empty():
		push_error(layout.error)
		return
	for index in range(lines.get_child_count()):
		var line: Control = lines.get_child(index)
		line.visible = index < layout.lines.size()
		if line.visible:
			line.text = layout.lines[index].text
			line.set_line(layout.lines[index])
