extends Control
## 物品说明框：只传物品 id，内部解析名称、说明、数量、稀有度、图标与颜色。

const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const PALE := Color("#FFFFAA")

@onready var _icon: TextureRect = $Icon
@onready var _frame: Panel = $IconFrame
@onready var _name: Control = $Name
@onready var _description: Control = $Description
@onready var _arrow: TextureRect = $Arrow


func present(item_id: int, quantity: int = 1) -> void:
	var assets := get_node_or_null("/root/AssetCatalog")
	var catalog: GameplayData = assets.load_gameplay_catalog() if assets != null else null
	var record: ItemDefinition = catalog.item(item_id) if catalog != null else null
	if record == null:
		clear()
		return
	var grade: Variant = SlotGrade.of(int(record.grade_index), false)
	var color: Color = grade if grade is Color else PALE
	_name.text = "[ %s X %d ]" % [_item_name(assets, record), quantity] if quantity > 1 else \
		"[ %s ]" % _item_name(assets, record)
	_name.color = color
	_icon.texture = assets.item_icon(record.icon) if record != null and record.icon >= 0 else null
	_icon.modulate = Color.WHITE
	var style := _frame.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	style.border_color = color
	_frame.add_theme_stylebox_override("panel", style)
	var row := MenuModel.item_row(record)
	var explanation := MenuModel.native_item_explanation(row,
		func(message_id: int) -> String: return assets.text_message(Msg.SOURCE, message_id))
	_description.text = explanation
	_description.visible = not explanation.is_empty()
	_arrow.visible = not explanation.is_empty()


func clear() -> void:
	_name.text = ""
	_description.text = ""
	_description.visible = false
	_arrow.visible = false
	_icon.texture = null


func _item_name(assets: Node, record: ItemDefinition) -> String:
	return assets.text_message("common/item_basic.dat", record.name_record) \
		if not record.name_record.is_empty() else ""
