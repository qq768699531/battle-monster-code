extends Control
## 邮件附件的数据绑定；通用行、物品格与数字图标由引擎组件绘制。

const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const PartyPresentation = preload("res://game/menu/party/party_presentation.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const FRAME = preload("res://engine/ui/window_frame/slot_filled.tres")
const MONEY_ICON := 164

var _assets: Object
var _catalog: GameplayData
var _item_names: Dictionary
var _missing_item := -1

@onready var _row: Control = $Row
@onready var _body: Control = $Body
@onready var _cell: Control = $Body/Cell
@onready var _item_background: Control = $Body/ItemBackground
@onready var _item_text: Control = $Body/ItemText
@onready var _monster: Control = $MonsterMount/Monster


func _ready() -> void:
	_row.set_content(_body)


func configure(assets: Object, catalog: GameplayData, item_names: Dictionary,
		monster_names: Dictionary) -> void:
	_assets = assets
	_catalog = catalog
	_item_names = item_names
	_monster.configure(assets, monster_names)


## 原版 Online_phnCONVERT2：三位前缀、遮掩中段、四位尾号。
static func display_sender(sender: String) -> String:
	return "%s-XXXX-%s" % [sender.left(3), sender.right(4)]


func present_message(message: Dictionary, selected: bool) -> void:
	_row.present(display_sender(str(message.from)), selected)
	var gift: Dictionary = message.gift
	var monster_gift: bool = gift.kind == "monster"
	_item_background.visible = not monster_gift
	_item_text.visible = not monster_gift
	_cell.visible = not monster_gift
	_monster.visible = monster_gift
	if monster_gift:
		_present_monster(gift.monster)
	elif gift.kind == "money":
		_cell.present_cell(_assets.item_icon(MONEY_ICON), FRAME, false)
		_item_text.text = "%d [color=#fff6a0]G[/color]" % int(gift.amount)
	else:
		_present_item(gift)


func _present_item(gift: Dictionary) -> void:
	var item_id := int(gift.id)
	var item: ItemDefinition = _catalog.item(item_id)
	if item == null:
		if _missing_item != item_id:
			_missing_item = item_id
			push_error("Mail item %d is unavailable." % item_id)
		_cell.present_cell(null, FRAME, false)
		_item_text.text = "道具 %d（资料不可用）" % item_id
		return
	_cell.present_cell(_assets.item_icon(item.icon), FRAME, false,
		SlotGrade.of(item.grade_index, false), int(gift.quantity))
	_item_text.text = PartyPresentation.item_name(ItemInventoryRules.item_row(item), _item_names)


func _present_monster(source: Dictionary) -> void:
	var monster := source.duplicate(true)
	Story.migrate_legacy_monster(monster)
	_monster.present(monster, PartyPresentation.icon(_catalog, _assets, monster),
		PartyPresentation.grade(_catalog, monster))
