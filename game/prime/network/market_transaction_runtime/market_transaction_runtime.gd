extends RefCounted
## 事务准备和回执结算只修改副本；宿主负责持久化成功后才替换活存档。

const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")


static func prepare(progress: Dictionary, action: String, parameters: Dictionary,
		service_id: String, username: String, id: String) -> Dictionary:
	var slot := int(progress.get("slot", -1))
	if progress.has(Transaction.KEY) or not Story.validate_progress(progress, slot):
		return {"ok": false, "error": "存档无效或已有待确认的市场交易。"}
	var next := progress.duplicate(true)
	var pending := {"version": Transaction.VERSION, "id": id, "service_id": service_id,
		"username": username, "action": action, "listing_id": "",
		"body_json": "", "removed_index": -1, "removed_monster": {}}
	if action == "market-create":
		var index: Variant = parameters.get("index")
		var price: Variant = parameters.get("price")
		if not index is int or not price is int or price <= 0 or price > 1000000 or \
				index in Array(next.get("partyOrder", [])):
			return {"ok": false, "error": "出售精灵或价格无效。"}
		var record := Story.remove_monster_at(next, index)
		if record.is_empty():
			return {"ok": false, "error": "出售精灵不存在。"}
		pending.removed_index = index
		pending.removed_monster = record
		pending.body_json = JSON.stringify({"monster": record, "price": price}, "", true, true)
	elif action == "market-buy":
		var price: Variant = parameters.get("price")
		if not price is int or price <= 0 or price > 1000000 or Story.money_of(next) < price or \
				SaveData.monsters(next).size() >= SaveData.monster_capacity(next):
			return {"ok": false, "error": "金币不足、精灵球袋已满或购买价格无效。"}
		pending.listing_id = parameters.get("id", "")
		pending.body_json = JSON.stringify({"expected_price": price})
	else:
		pending.listing_id = parameters.get("id", "")
	if not Transaction.valid(pending):
		return {"ok": false, "error": "市场交易参数无效。"}
	next[Transaction.KEY] = pending
	if not Story.validate_progress(next, slot):
		return {"ok": false, "error": "市场交易无法写入存档。"}
	return {"ok": true, "progress": next}


static func settle(progress: Dictionary, status: int, receipt: Variant) -> Dictionary:
	var slot := int(progress.get("slot", -1))
	var pending: Variant = progress.get(Transaction.KEY)
	if not Story.validate_progress(progress, slot) or not Transaction.valid(pending):
		return {"ok": false, "error": "待确认市场交易无效。"}
	if not receipt is Dictionary or receipt.get("transaction_id") != pending.id or \
			receipt.get("service_id") != pending.service_id or not receipt.get("result") is Dictionary:
		return {"ok": false, "error": "市场事务回执无法确认，存档未更改。"}
	var result: Dictionary = receipt.result
	var next := progress.duplicate(true)
	var gain_effects: Array = []
	var action: String = pending.action
	if status >= 400 and status < 500:
		if not result.get("error") is String or str(result.error).is_empty() or \
				not result.get("message") is String:
			return {"ok": false, "error": "市场事务失败回执无效，存档未更改。"}
		var abandoned := abandon(progress)
		if not abandoned.ok:
			return abandoned
		next = abandoned.progress
	elif (status == 201 and action == "market-create") or \
			(status == 200 and action != "market-create"):
		var listing: Variant = result.get("listing")
		if not _valid_listing(pending, listing):
			return {"ok": false, "error": "市场事务结果无效，存档未更改。"}
		if action in ["market-buy", "market-cancel"]:
			var failure := _receive_monster(next, action, listing, gain_effects)
			if not failure.is_empty():
				return {"ok": false, "error": failure}
		if action == "market-buy":
			var price := int(listing.price)
			if Story.money_of(next) < price:
				return {"ok": false, "error": "金币不足，市场交易尚未结算。"}
			Story.add_money_to(next, -price)
		elif action == "market-collect":
			RewardGrant.money(next, int(listing.price),
				func(_kind: String, effect: Dictionary) -> void: gain_effects.append(effect))
	else:
		return {"ok": false, "error": "市场事务状态无法确认，存档未更改。"}
	next.erase(Transaction.KEY)
	if not Story.validate_progress(next, slot):
		return {"ok": false, "error": "市场事务结果不符合存档格式。"}
	return {"ok": true, "progress": next, "result": result, "status": status,
		"gain_effects": gain_effects}


static func _receive_monster(progress: Dictionary, action: String, listing: Dictionary,
		gain_effects: Array) -> String:
	if SaveData.monsters(progress).size() >= SaveData.monster_capacity(progress):
		return "精灵球袋已满，市场交易尚未结算。"
	var monster: Dictionary = Story.normalize_integer_types(listing.monster)
	if action == "market-buy":
		return MonsterAcquisition.obtain(progress, monster, AssetCatalog.load_gameplay_catalog(),
			func(_kind: String, effect: Dictionary) -> void: gain_effects.append(effect))
	progress.monsters.append(monster)
	return ""


## 放弃未确认的旧账户事务时只恢复本地预留，不声称服务端请求未执行。
static func abandon(progress: Dictionary) -> Dictionary:
	var slot := int(progress.get("slot", -1))
	var pending: Variant = progress.get(Transaction.KEY)
	if not Story.validate_progress(progress, slot) or not Transaction.valid(pending):
		return {"ok": false, "error": "待放弃的市场事务无效。"}
	var next := progress.duplicate(true)
	if pending.action == "market-create":
		var index: int = pending.removed_index
		var monsters: Array = next.monsters
		if index > monsters.size():
			return {"ok": false, "error": "无法恢复出售精灵的位置。"}
		monsters.insert(index, pending.removed_monster.duplicate(true))
		if next.get("partyOrder") is Array:
			_restore_party_indices(next.partyOrder, index)
	next.erase(Transaction.KEY)
	if not Story.validate_progress(next, slot):
		return {"ok": false, "error": "恢复出售精灵后的存档无效。"}
	return {"ok": true, "progress": next}


static func _restore_party_indices(order: Array, index: int) -> void:
	for i in order.size():
		if int(order[i]) >= index:
			order[i] = int(order[i]) + 1


static func _valid_listing(pending: Dictionary, listing: Variant) -> bool:
	if not listing is Dictionary or not Transaction._hex(listing.get("id"), 16) or \
			not listing.get("monster") is Dictionary or listing.monster.is_empty():
		return false
	var price: Variant = listing.get("price")
	if not (price is int or price is float) or not is_finite(float(price)) or \
			floor(float(price)) != float(price) or price <= 0 or price > 1000000:
		return false
	var action: String = pending.action
	if action == "market-create":
		var parser := JSON.new()
		if parser.parse(pending.body_json) != OK:
			return false
		return listing.get("seller") == pending.username and listing.get("status") == "active" and \
			listing.price == parser.data.price and \
			Transaction._matches_json(pending.removed_monster, listing.monster)
	if listing.id != pending.listing_id:
		return false
	if action == "market-buy":
		var parser := JSON.new()
		if parser.parse(pending.body_json) != OK:
			return false
		return listing.get("buyer") == pending.username and listing.get("status") == "sold" and \
			listing.price == parser.data.expected_price
	if action == "market-cancel":
		return listing.get("seller") == pending.username and listing.get("status") == "cancelled"
	return listing.get("seller") == pending.username and listing.get("status") == "sold" and \
		listing.get("collected") == true
