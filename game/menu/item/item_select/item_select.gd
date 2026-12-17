extends "res://game/menu/item/item_select/quantity_dialog.gd"
## 道具和精灵共用数量框；按类型与 ID 解析图标、格底和对应稀有度。

const SlotFrames = preload("res://game/menu/party/slot_frames/slot_frames.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const PartyPresentation = preload("res://game/menu/party/party_presentation.gd")

enum Content { ITEM, MONSTER }

const MAX_ITEM_QUANTITY := 99


func present_entity(assets: Node, catalog: GameplayData, content: int, id: int,
		prompt: String, yes: String, no: String, limit: int, start_quantity := 1,
		start_step := 0, kind := ConfirmLayout.ItemSelect.DISCARD, unit_price := 0) -> void:
	var icon: Texture2D
	var grade: Variant
	match content:
		Content.ITEM:
			limit = mini(limit, MAX_ITEM_QUANTITY)
			var item: ItemDefinition = catalog.item(id)
			if item == null:
				push_error("数量框找不到道具 ID %d" % id)
				return
			if item.icon >= 0:
				icon = assets.item_icon(item.icon)
			else:
				icon = null
			grade = SlotGrade.of(item.grade_index, false)
		Content.MONSTER:
			var monster: MonsterDefinition = catalog.monster(id)
			if monster == null:
				push_error("数量框找不到精灵 ID %d" % id)
				return
			var member := {"nativeArguments": [id]}
			icon = PartyPresentation.icon(catalog, assets, member)
			grade = PartyPresentation.grade(catalog, member)
		_:
			push_error("数量框不支持内容类型 %d" % content)
			return
	present_item(prompt, yes, no, icon, limit, start_quantity, start_step,
		kind, unit_price, SlotFrames.FILLED, grade)
