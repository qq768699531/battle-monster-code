extends RefCounted

## 技能书合成的材料、金币与被动槽事务，菜单宿主用同一入口重放。
const Battle = preload("res://game/battle/combat/battle.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")

## 技能书「合成」的固定费用（`Menu_Item_mKeyPressed` 的 `Param_moneySET(-200)`；
## 书本详情页的费用行 `Menu_Item_DrawInfoBook` 画的也是这个数）。
const MIX_FEE := 200
## 配方槽的编码（`Menu_Item_Mix_IsPossible` 的 `LOBYTE`／`BYTE1`）：低字节是材料索引、
## 高字节是需要的数量；整槽为 0 表示这一味不需要。
const MIX_RECIPE_INDEX_MASK := 0xff
const MIX_RECIPE_COUNT_SHIFT := 8
const MIX_RECIPE_COUNT_MASK := 0xff
## 配方读 `detail_values[1]`／`[2]` 两槽（`Menu_Item_DrawInfoBook` 画的是同两槽）。
const MIX_RECIPE_SLOTS := [1, 2]
## 技能书合成走 `ItemEffect`（返回码 31–34 → `msg 504`–`507`）；这里只留兜底提示。
## 原生顺序（先扣 200 再结算）见 `mix_item`。
const MIX_UNSUPPORTED := "该道具的合成效果尚未接通；未扣除金币。"


## `Menu_Item_Mix_IsPossible`：`Item_datBasic` 解得记录后按 `detail_values[1]`／`[2]`
## 核材料——每槽用 `Item_fndCount(IK_METERIAL = 3, 低字节索引)` 比高字节数量，整槽为 0（或数量为 0）
## 就算这一味不需要。原生日志解析不出来时返回 0，这里按「配方不可用」处理。
static func material_recipe_possible(progress: Dictionary, item: Dictionary) -> bool:
	var slots: Variant = item.get("detail_slots")
	if not slots is Array or slots.size() <= MIX_RECIPE_SLOTS.back():
		return false
	var inventory: Variant = progress.get("inventory", {})
	if not inventory is Dictionary:
		return false
	for slot: int in MIX_RECIPE_SLOTS:
		var encoded: Variant = slots[slot]
		if not encoded is int or encoded < 0:
			return false
		var recipe: int = encoded
		if recipe == 0:
			continue
		var required := (recipe >> MIX_RECIPE_COUNT_SHIFT) & MIX_RECIPE_COUNT_MASK
		var material_id := ItemKind.id_of(ItemKind.Kind.MATERIAL,
			recipe & MIX_RECIPE_INDEX_MASK)
		var owned: Variant = inventory.get(str(material_id), 0)
		if not owned is int or owned < required:
			return false
	return true


## 技能书「合成」的成员确认（`Menu_Item_mKeyPressed` 的 `quest_layer == 10` 分支）：
## 原生先查余额并扣费，再调用 `Ball_stdUseEx`；即使技能书已用完也会扣费并提示无法使用。
## 材料够不够在选动作那一步已查过，确认时原生仍会再次核对。
static func mix_item(progress: Dictionary, item: Dictionary, member_index: int,
		catalog: GameplayData) -> Dictionary:
	var monsters: Variant = SaveData.monsters(progress)
	if not monsters is Array or member_index < 0 or member_index >= monsters.size() or \
			not monsters[member_index] is Dictionary:
		return {"ok": false, "error": "此精灵不在当前队伍中"}
	if not ItemEffect.supports(item):
		return {"ok": false, "error": MIX_UNSUPPORTED}
	var inventory: Variant = progress.get("inventory")
	if not inventory is Dictionary:
		return {"ok": false, "error": "背包数据不可用"}
	var inventory_key := ""
	for key: Variant in inventory:
		if not key is String or not key.is_valid_int() or int(key) != int(item["id"]):
			continue
		if not inventory[key] is int or inventory[key] <= 0 or not inventory_key.is_empty():
			return {"ok": false, "error": "道具数量不可用"}
		inventory_key = key
	var parameter: Variant = progress.get("parameter")
	var balance: Variant = null
	if parameter is Dictionary:
		balance = parameter.get("moneyBalance")
	if not balance is int:
		return {"ok": false, "error": "当前进度未记录金币余额"}
	if balance < MIX_FEE:
		return {"ok": false, "error": "金币不足", "message_id": Msg.Id.SHOP_NOT_ENOUGH_MONEY}
	if inventory_key.is_empty():
		parameter["moneyBalance"] = balance - MIX_FEE
		return {"ok": true, "code": ItemEffect.Code.FAILED, "message_id": Msg.Id.ITEM_UNUSABLE}
	# 原生 `Menu_Item_mKeyPressed:0xA`：`Param_moneySET(-200)` 紧在 `Ball_stdUseEx` 之前，
	# 所以「重复被动(32)／空槽不足(34)」是先付钱再报；材料在 `Ball_stdUse:140-166` 里再核一次（33）。
	var member: Dictionary = monsters[member_index]
	var passive_slots := Battle.member_passive_slots(member)
	# 与 native_member_details 一致：记录未保存 HP 时，精灵的 HP 为满值。
	var hp := int(member.get("hp", 1))
	var feel_state: int = ItemEffect.FeelState.NORMAL
	if Battle.record_awakened(member):
		feel_state = ItemEffect.FeelState.AWAKENED
	var result := ItemEffect.apply({"passive_slots": passive_slots,
		"hp": hp, "feel_state": feel_state}, item, Callable(), {"catalog": catalog})
	if not result.get("ok", false):
		return result
	parameter["moneyBalance"] = balance - MIX_FEE
	if int(result["code"]) == ItemEffect.Code.MIX_DONE:
		if not material_recipe_possible(progress, item):
			return {"ok": true, "code": ItemEffect.Code.MIX_NO_MATERIAL,
				"message_id": ItemEffect.message_id(ItemEffect.Code.MIX_NO_MATERIAL)}
		member["passiveSlots"] = passive_slots
		_deduct_mix_materials(progress, item)
		inventory[inventory_key] -= 1
		if inventory[inventory_key] == 0:
			inventory.erase(inventory_key)
	return {"ok": true, "code": int(result["code"]), "slot": int(result.get("slot", -1)),
		"message_id": ItemEffect.message_id(int(result["code"]))}


## `Ball_stdUse:176-181`：合成成功时按 `detail_values[1]`／`[2]` 各扣一次材料。
static func _deduct_mix_materials(progress: Dictionary, item: Dictionary) -> void:
	var slots: Variant = item.get("detail_slots")
	var inventory: Variant = progress.get("inventory")
	if not slots is Array or not inventory is Dictionary:
		return
	for slot: int in MIX_RECIPE_SLOTS:
		var recipe: int = int(slots[slot])
		if recipe == 0:
			continue
		var required := (recipe >> MIX_RECIPE_COUNT_SHIFT) & MIX_RECIPE_COUNT_MASK
		var key := str(ItemKind.id_of(ItemKind.Kind.MATERIAL, recipe & MIX_RECIPE_INDEX_MASK))
		var left := int(inventory.get(key, 0)) - required
		if left > 0:
			inventory[key] = left
		else:
			inventory.erase(key)
