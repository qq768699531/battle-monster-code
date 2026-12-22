extends "res://game/field/runtime/field_window/field_window.gd"

## `Field_Item_DrawList` 那一族道具格的共用部分：食物制作（`Field_Item_Food`，状态 15）、
## 购买／出售（`Field_Item_Buy`／`Field_Item_Sell`，状态 13／14）。
##
## item_grid_page.tscn 统一提供格阵与底栏。这里仅处理商店库存、余额和失败提示。

const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")

## 原生 `Game_infoInit(fxt …)` 的记录号；−1 表示当前没有提示。
var notice_id := -1

var _assets: Node
var _story: Object
var _catalog: GameplayData
## 背包持有数（道具号 → 件数），页打开与每次成交后重算。
var _owned: Dictionary = {}
## `common/item_basic.dat`／`common/item_skill.dat` 的名字表（记录号 → 文本）。
var _names: Dictionary = {}


func _ready() -> void:
	super()
	window.set_body_content(body)


func money() -> int:
	var parameter: Variant = _story.progress.get("parameter", {})
	if parameter is Dictionary:
		return int(parameter.get("moneyBalance", 0))
	return 0


func _text(message_id: int) -> String:
	return _assets.text_message(Msg.SOURCE, message_id)


## 成交失败：原生在这一步用 `Game_infoInit` 弹一行，所以记录号直接进提示栈；
## `notice_id` 仍然保留（宿主/测试读它），但页面不再把它画成静态文本。
func _note(message_id: int) -> int:
	notice_id = message_id
	MessageStack.say_record(message_id)
	_refresh()
	return notice_id


func _inventory_counts() -> Dictionary:
	var counts := {}
	var inventory: Variant = _story.progress.get("inventory", {})
	if not inventory is Dictionary:
		return counts
	for key: Variant in inventory:
		var text := str(key)
		if text.is_valid_int():
			counts[int(text)] = int(inventory[key])
	return counts


func _owned_count(item_id: int) -> int:
	return int(_owned.get(item_id, 0))


func _item_name(record: ItemDefinition) -> String:
	if record == null:
		return ""
	if _names.has(record.name_record):
		return str(_names[record.name_record])
	return "原道具 %d:%d" % [record.type, record.index]


## 子页实现：重画格子、条与详情面板（成交／换档／换游标后都会调）。
func _refresh() -> void:
	pass


## 原生关页到相位 −4 时清掉 `Game_infoInit` 的记录号，下次开页不带旧提示。
func _on_window_finished(opened: bool) -> void:
	if not opened:
		notice_id = -1
	super(opened)
