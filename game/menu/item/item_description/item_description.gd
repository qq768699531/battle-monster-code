extends Control
## 物品说明框：名称、正文、图标与箭头。

const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")

@export var content_height := 59.0:
	set(value):
		content_height = value
		if is_node_ready():
			_apply_height()
@export var line_top := 20.0:
	set(value):
		line_top = value
		if is_node_ready():
			_apply_height()
@export_range(0, 20) var line_spacing := 4:
	set(value):
		line_spacing = value
		if is_node_ready():
			_apply_height()

@onready var _title_color: Color = $HeaderClip/SelectedItem.color
@onready var lines: VBoxContainer = $Lines


func _ready() -> void:
	_apply_height()


func _apply_height() -> void:
	size.y = content_height
	lines.offset_top = line_top
	lines.offset_bottom = content_height - 1.0
	lines.add_theme_constant_override("separation", line_spacing)
	$ExplanationArrow.position.y = line_top + 2.0


## 页面只传物品 id／数量／类别；名称、说明、品级色都在组件内部解析。
func clear() -> void:
	_present({}, 0, "", "", null, Callable())


func present_id(item_id: int, quantity: int = 1, category: int = 0, height: float = 0.0) -> void:
	if height > 0.0:
		content_height = height
	var assets := get_node_or_null("/root/AssetCatalog")
	var catalog: GameplayData = null
	if assets != null:
		catalog = assets.load_gameplay_catalog()
	var record: ItemDefinition = null
	if catalog != null:
		record = catalog.item(item_id)
	if record == null:
		_present({}, category, "", "", null, Callable())
		return
	var row := ItemInventoryRules.item_row(record)
	row["quantity"] = maxi(1, quantity)
	var explanation := MenuModel.native_item_explanation(row,
		func(message_id: int) -> String: return assets.text_message(Msg.SOURCE, message_id))
	if not record.result_description_record.is_empty():
		var source := "common/item_basic.dat"
		if record.result_description_record.begins_with("item_skill."):
			source = "common/item_skill.dat"
		explanation = str(assets.text_message(source, record.result_description_record))
	var item_name := ""
	if not record.name_record.is_empty():
		var source := "common/item_basic.dat"
		if record.name_record.begins_with("item_skill."):
			source = "common/item_skill.dat"
		item_name = str(assets.text_message(source, record.name_record))
	_present(row, category, item_name, explanation,
		SlotGrade.of(int(record.grade_index), false),
		func(message_id: int) -> String: return assets.text_message(Msg.SOURCE, message_id))


func _present(selected: Dictionary, category: int, item_name: String, explanation: String,
		grade_color: Variant, message: Callable) -> void:
	$HeaderClip.visible = not selected.is_empty()
	$ExplanationArrow.visible = not selected.is_empty() and category != 1
	$Lines.hide()
	$EquipmentStats.hide()
	for line: Control in $Lines.get_children():
		line.text = ""
	if selected.is_empty():
		return
	var title: Control = $HeaderClip/SelectedItem
	var is_book := ItemKind.kind_of(int(selected.get("id", -1))) == ItemKind.Kind.SKILL_BOOK
	if (category == 1 or is_book) and grade_color is Color:
		title.color = grade_color
	else:
		title.color = _title_color
	if category == 1:
		title.text = "[ %s ]" % item_name
	else:
		title.text = "[ %s X %d ]" % [item_name, selected.quantity]
	if category == 1:
		$EquipmentStats.show()
		var slots: Array = selected.get("detail_slots", [])
		if slots.is_empty():
			_present_lines("--")
		for index in range(14):
			var metric: Control = $EquipmentStats.get_child(index)
			metric.visible = index < slots.size() and slots[index] != 0
			if metric.visible:
				metric.set_value("%d%%" % slots[index])
	else:
		var descriptions := _detail_descriptions(selected, message)
		if not explanation.is_empty():
			descriptions.append(explanation)
		_present_lines("\n".join(descriptions))


func _detail_descriptions(selected: Dictionary, message: Callable) -> PackedStringArray:
	var descriptions := PackedStringArray()
	if not message.is_valid():
		return descriptions
	var slots: Array = selected.get("detail_slots", [])
	for index in [6, 8, 7, 9]:
		if index < slots.size() and slots[index] != 0:
			var message_id: int = {6: 179, 8: 180, 7: 181, 9: 182}[index]
			descriptions.append(str(message.call(message_id)).replace("%d",
				str(slots[index])).replace("%%", "%"))
	return descriptions


func _present_lines(text: String) -> void:
	$Lines.show()
	var label: Control = $Lines/Line0
	var layout := TextLayout.layout(text, label.theme.default_font, label.theme.default_font_size,
		$Lines.size.x)
	if not layout.error.is_empty():
		push_error(layout.error)
		return
	for index in range(3):
		var line: Control = $Lines.get_child(index)
		line.visible = index < layout.lines.size()
		if line.visible:
			line.text = layout.lines[index].text
			line.set_line(layout.lines[index])
