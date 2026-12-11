extends RefCounted
## 比对菜单副本与野外活进度，重放操作并生成候选；不修改活进度或磁盘文件。
## 宿主负责稳定状态检查、提交候选和 NET 道具的入手效果。

const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")

var _live: Dictionary
var _catalog: GameplayData
var gain_effects: Array = []


func _init(live: Dictionary, catalog: GameplayData) -> void:
	_live = live
	_catalog = catalog


## 不匹配返回 ERR_INVALID_DATA；ERR_BUG 表示重放已报告技术错误。
func evaluate(proposed: Dictionary, operation: Dictionary, output: Dictionary) -> Error:
	if not operation.is_empty():
		var replay: Dictionary = MenuModel.replay_operation(_live, _catalog, operation)
		if replay.is_empty():
			return ERR_BUG
		var replayed: Variant = replay.get("progress")
		if not bool(replay.get("ok", false)) or not replayed is Dictionary or replayed != proposed:
			return ERR_INVALID_DATA
		gain_effects = replay.get("result", {}).get("gain_effects", [])
		output.assign(replayed)
		return OK
	if proposed.get("parameter") != _live.get("parameter"):
		var status_change := MenuModel.status_allocation_change(_live, proposed)
		if not status_change.get("ok", false) or not status_change.get("changed", false):
			return ERR_INVALID_DATA
		output.assign(proposed.duplicate(true))
		return OK
	var discarded := _menu_expected_discard_progress(proposed)
	if not discarded.is_empty():
		output.assign(discarded)
		return OK
	if not _menu_party_order_valid(proposed):
		return ERR_INVALID_DATA
	var candidate: Dictionary = _live.duplicate(true)
	var party_order: Variant = SaveData.party_order(proposed)
	if party_order is Array:
		candidate["partyOrder"] = party_order.duplicate()
	else:
		candidate.erase("partyOrder")
	var menu_inventory: Variant = proposed.get("inventory")
	var inventory_changes: Variant = _menu_inventory_changes(_live.get("inventory"), menu_inventory)
	if inventory_changes == null:
		return ERR_INVALID_DATA
	var has_inventory_change: bool = not inventory_changes.is_empty()
	if has_inventory_change and \
			inventory_changes.item_id >= ItemKind.id_of(ItemKind.Kind.CONSUMABLE, 0) and \
			inventory_changes.item_id < ItemKind.id_of(ItemKind.Kind.EQUIPMENT, 0):
		if inventory_changes.direction != 1:
			return ERR_INVALID_DATA
		candidate = _menu_expected_item_use(proposed, inventory_changes.item_id)
		if candidate.is_empty():
			return ERR_INVALID_DATA
	else:
		var gear_changes: Variant = _menu_equipment_changes(SaveData.monsters(_live),
			SaveData.monsters(proposed))
		if gear_changes == null or not _menu_snapshot_matches_except_mutations(_live, proposed):
			return ERR_INVALID_DATA
		var has_gear_change: bool = not gear_changes.member_indices.is_empty()
		if has_inventory_change != has_gear_change or \
				(has_inventory_change and
				(not gear_changes.has(inventory_changes.item_id) or
				gear_changes[inventory_changes.item_id] != inventory_changes.direction)):
			return ERR_INVALID_DATA
		if has_inventory_change:
			candidate["inventory"] = menu_inventory.duplicate(true)
		if has_gear_change:
			candidate["monsters"] = _live.monsters.duplicate(true)
			for member_index: int in gear_changes.member_indices:
				candidate.monsters[member_index]["nativeArguments"] = \
					proposed.monsters[member_index]["nativeArguments"].duplicate()
	output.assign(candidate)
	return OK


func _menu_expected_discard_progress(proposed: Dictionary) -> Dictionary:
	var before: Variant = SaveData.monsters(_live)
	var after: Variant = SaveData.monsters(proposed)
	if not before is Array or not after is Array or before.size() != after.size() + 1:
		return {}
	for index in range(before.size()):
		var candidate: Dictionary = _live.duplicate(true)
		if MenuModel.discard_party_member(candidate, index) == MenuModel.Discard.DISCARDED and \
				candidate == proposed:
			return candidate
	return {}


func _menu_party_order_valid(proposed: Dictionary) -> bool:
	if proposed.has("partyOrder") and not proposed.partyOrder is Array:
		return false
	var before := MenuModel.native_party_order(_live)
	var after := MenuModel.native_party_order(proposed)
	if before.size() == after.size():
		return before.all(func(index: Variant) -> bool: return after.has(index))
	if after.size() == before.size() + 1 and after.slice(0, before.size()) == before:
		if not after.back() is int:
			return false
		var admitted: Dictionary = _live.duplicate(true)
		return MenuModel.join_party(admitted, _catalog, after.back()) == \
				MenuModel.PartyChange.CHANGED and \
			MenuModel.native_party_order(admitted) == after
	if after.size() != before.size() - 1:
		return false
	for index: Variant in before:
		var remaining := before.duplicate()
		remaining.erase(index)
		if remaining == after:
			return true
	return false


func _menu_expected_item_use(proposed: Dictionary, item_id: int) -> Dictionary:
	var monsters: Variant = SaveData.monsters(_live)
	var member_count := 0
	if monsters is Array:
		member_count = monsters.size()
	for member_index in range(member_count):
		var candidate: Dictionary = _live.duplicate(true)
		var result := MenuModel.use_item(candidate, _catalog,
			item_id, member_index)
		if result.get("ok", false) and candidate == proposed:
			return candidate
	return {}


func _menu_snapshot_matches_except_mutations(live: Dictionary, proposed: Dictionary) -> bool:
	var expected := live.duplicate(true)
	var actual := proposed.duplicate(true)
	for state: Dictionary in [expected, actual]:
		state.erase("partyOrder")
		state.erase("inventory")
		state.erase("monsters")
	if expected != actual:
		return false
	var live_monsters: Variant = SaveData.monsters(live)
	var proposed_monsters: Variant = SaveData.monsters(proposed)
	if not live_monsters is Array or not proposed_monsters is Array or \
			live_monsters.size() != proposed_monsters.size():
		return false
	for index in range(live_monsters.size()):
		if not live_monsters[index] is Dictionary or not proposed_monsters[index] is Dictionary:
			return false
		var before: Dictionary = live_monsters[index].duplicate(true)
		var after: Dictionary = proposed_monsters[index].duplicate(true)
		before.erase("nativeArguments")
		after.erase("nativeArguments")
		if before != after:
			return false
	return true


func _menu_inventory_counts(value: Variant) -> Variant:
	if not value is Dictionary:
		return null
	var counts := {}
	for key: Variant in value:
		if not key is String or not key.is_valid_int() or key.length() > 9 or \
				not value[key] is int or value[key] < 0:
			return null
		var canonical := str(int(key))
		if counts.has(canonical):
			return null
		counts[canonical] = value[key]
	return counts


func _menu_inventory_changes(before: Variant, after: Variant) -> Variant:
	var old_counts: Variant = _menu_inventory_counts(before)
	var new_counts: Variant = _menu_inventory_counts(after)
	if old_counts == null or new_counts == null:
		return null
	var changed_id := -1
	var direction := 0
	var ids: Dictionary = {}
	for key: String in old_counts:
		ids[key] = true
	for key: String in new_counts:
		ids[key] = true
	for key: String in ids:
		var old_count: int = old_counts.get(key, 0)
		var new_count: int = new_counts.get(key, 0)
		if old_count == new_count:
			continue
		var item_id := int(key)
		if item_id < ItemKind.id_of(ItemKind.Kind.CONSUMABLE, 0) or \
				item_id >= ItemKind.id_of(ItemKind.Kind.MATERIAL, 0) or \
				absi(new_count - old_count) != 1 or changed_id >= 0:
			return null
		changed_id = item_id
		if new_count < old_count:
			direction = 1
		else:
			direction = -1
	if changed_id < 0:
		return {}
	return {"item_id": changed_id, "direction": direction}


func _menu_equipment_changes(before: Variant, after: Variant) -> Variant:
	if not before is Array or not after is Array or before.size() != after.size():
		return null
	var item_directions := {}
	var changed_members: Array[int] = []
	for member_index in range(before.size()):
		var old_member: Variant = before[member_index]
		var new_member: Variant = after[member_index]
		if not old_member is Dictionary or not new_member is Dictionary:
			return null
		var old_member_fields: Dictionary = old_member.duplicate(true)
		var new_member_fields: Dictionary = new_member.duplicate(true)
		var old_args: Variant = old_member_fields.get("nativeArguments")
		var new_args: Variant = new_member_fields.get("nativeArguments")
		old_member_fields.erase("nativeArguments")
		new_member_fields.erase("nativeArguments")
		if old_member_fields != new_member_fields:
			return null
		if old_args == new_args:
			continue
		if not old_args is Array or not new_args is Array or old_args.size() != 5 or \
				new_args.size() != 5 or not old_args.all(
				func(value: Variant) -> bool: return value is int) or \
				not new_args.all(func(value: Variant) -> bool: return value is int):
			return null
		for argument_index in range(5):
			if argument_index != 3 and old_args[argument_index] != new_args[argument_index]:
				return null
		var old_index: int = old_args[3]
		var new_index: int = new_args[3]
		if old_index == new_index or (old_index != -1 and new_index != -1):
			return null
		var equipment_index := old_index
		if old_index == -1:
			equipment_index = new_index
		var equipment_item_id := ItemKind.id_of(ItemKind.Kind.EQUIPMENT, equipment_index)
		if equipment_item_id < ItemKind.id_of(ItemKind.Kind.EQUIPMENT, 0) or \
				equipment_item_id >= ItemKind.id_of(ItemKind.Kind.MATERIAL, 0) or \
				item_directions.has(equipment_item_id):
			return null
		if old_index == -1:
			item_directions[equipment_item_id] = 1
		else:
			item_directions[equipment_item_id] = -1
		changed_members.append(member_index)
	if item_directions.size() > 1:
		return null
	if item_directions.is_empty():
		return {"member_indices": []}
	var item_id: int = item_directions.keys()[0]
	return {"member_indices": changed_members, item_id: item_directions[item_id]}
