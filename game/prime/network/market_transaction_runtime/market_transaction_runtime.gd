extends RefCounted
## 事务准备和回执结算只修改副本；宿主负责持久化成功后才替换活存档。

const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")


static func is_business_rejection(operation: String, status: int, result: Dictionary) -> bool:
	if not result.get("error") is String or not result.get("message") is String or \
			result.message.is_empty():
		return false
	match status:
		400:
			return operation == "market-buy" and result.error == "self_purchase"
		403:
			return operation in ["market-cancel", "market-collect"] and result.error == "not_owner"
		404:
			return operation in ["market-buy", "market-cancel", "market-collect"] and \
				result.error == "listing_missing"
		409:
			if result.error == "listing_closed":
				return operation in ["market-buy", "market-cancel", "market-collect"]
			if result.error == "already_collected":
				return operation == "market-collect"
			return operation == "market-buy" and result.error == "price_changed"
	return false


static func prepare(progress: Dictionary, action: String, parameters: Dictionary,
		service_id: String, username: String, id: String) -> TransactionPreparation:
	var slot: int = int(progress.get("slot", -1))
	if not Story.validate_progress(progress, slot):
		return TransactionPreparation.technical_error("市场交易存档无效。")
	if progress.has(Transaction.KEY):
		return TransactionPreparation.technical_error("已有待确认的市场交易。")
	var next: Dictionary = progress.duplicate(true)
	var pending: Dictionary = {"version": Transaction.VERSION, "id": id, "service_id": service_id,
		"username": username, "action": action, "listing_id": "",
		"body_json": "", "removed_index": -1, "removed_monster": {}}
	if action == "market-create":
		if not parameters.get("index") is int or not parameters.get("price") is int:
			return TransactionPreparation.technical_error("出售精灵下标或价格类型无效。")
		var index: int = parameters.index
		var price: int = parameters.price
		if price <= 0 or price > 1000000 or index < 0 or index >= next.monsters.size():
			return TransactionPreparation.technical_error("出售精灵下标或价格无效。")
		if index in Array(next.get("partyOrder", [])):
			return TransactionPreparation.rejected("出战中的精灵不能出售。")
		var record: Dictionary = Story.remove_monster_at(next, index)
		if record.is_empty():
			return TransactionPreparation.technical_error("出售精灵不存在。")
		pending.removed_index = index
		pending.removed_monster = record
		pending.body_json = JSON.stringify({"monster": record, "price": price}, "", true, true)
	elif action == "market-buy":
		if not parameters.get("price") is int:
			return TransactionPreparation.technical_error("市场购买价格类型无效。")
		var price: int = parameters.price
		if price <= 0 or price > 1000000:
			return TransactionPreparation.technical_error("市场购买价格无效。")
		if Story.money_of(next) < price or \
				SaveData.monsters(next).size() >= SaveData.monster_capacity(next):
			return TransactionPreparation.rejected("金币不足或精灵球袋已满。")
		pending.listing_id = parameters.get("id", "")
		pending.body_json = JSON.stringify({"expected_price": price})
	else:
		pending.listing_id = parameters.get("id", "")
	if not Transaction.valid(pending):
		return TransactionPreparation.technical_error("市场交易参数无效。")
	next[Transaction.KEY] = pending
	if not Story.validate_progress(next, slot):
		return TransactionPreparation.technical_error("市场交易无法写入存档。")
	return TransactionPreparation.prepared(next)


## 回执结算：4xx 业务拒绝放弃本地预留；成功回执入账；回执或存档不符为技术错误。
static func settle(progress: Dictionary, status: int, receipt: Dictionary) -> TransactionSettlement:
	var slot: int = int(progress.get("slot", -1))
	if not progress.get(Transaction.KEY) is Dictionary:
		return TransactionSettlement.technical_error("待确认市场交易无效。")
	var pending: Dictionary = progress[Transaction.KEY]
	if not Story.validate_progress(progress, slot) or not Transaction.valid(pending):
		return TransactionSettlement.technical_error("待确认市场交易无效。")
	if receipt.get("transaction_id") != pending.id or \
			receipt.get("service_id") != pending.service_id or not receipt.get("result") is Dictionary:
		return TransactionSettlement.technical_error("市场事务回执无法确认，存档未更改。")
	var result: Dictionary = receipt.result
	var next: Dictionary = progress.duplicate(true)
	var gain_effects: Array[Dictionary] = []
	var action: String = pending.action
	if status >= 400 and status < 500:
		if not is_business_rejection(action, status, result):
			return TransactionSettlement.technical_error("市场事务技术错误：HTTP %d %s" % [status, result])
		var abandoned: TransactionSettlement = abandon(progress)
		if abandoned.status != TransactionSettlement.Status.SETTLED:
			return abandoned
		next = abandoned.progress
	elif (status == 201 and action == "market-create") or \
			(status == 200 and action != "market-create"):
		if not result.get("listing") is Dictionary:
			return TransactionSettlement.technical_error("市场事务结果无效，存档未更改。")
		var listing: Dictionary = result.listing
		if not _valid_listing(pending, listing):
			return TransactionSettlement.technical_error("市场事务结果无效，存档未更改。")
		if action in ["market-buy", "market-cancel"]:
			var outcome: MonsterAcquisition.Outcome = _receive_monster(next, action, listing,
				gain_effects)
			if outcome == MonsterAcquisition.Outcome.BAG_FULL:
				return TransactionSettlement.rejected("精灵球袋已满，市场交易尚未结算。")
			if outcome == MonsterAcquisition.Outcome.INVALID_DATA:
				return TransactionSettlement.already_reported()
		if action == "market-buy":
			var price: int = int(listing.price)
			if Story.money_of(next) < price:
				return TransactionSettlement.rejected("金币不足，市场交易尚未结算。")
			Story.add_money_to(next, -price)
		elif action == "market-collect":
			RewardGrant.money(next, int(listing.price),
				func(_kind: String, effect: Dictionary) -> void: gain_effects.append(effect))
	else:
		return TransactionSettlement.technical_error("市场事务状态无法确认，存档未更改。")
	next.erase(Transaction.KEY)
	if not Story.validate_progress(next, slot):
		return TransactionSettlement.technical_error("市场事务结果不符合存档格式。")
	return TransactionSettlement.settled(next, result, status, gain_effects)


## 购买走统一入包；撤单取回的是自己挂出的精灵，只校验球袋容量。
static func _receive_monster(progress: Dictionary, action: String, listing: Dictionary,
		gain_effects: Array[Dictionary]) -> MonsterAcquisition.Outcome:
	var monster: Dictionary = Story.normalize_integer_types(listing.monster)
	if action == "market-buy":
		return MonsterAcquisition.obtain(progress, monster, AssetCatalog.load_gameplay_catalog(),
			func(_kind: String, effect: Dictionary) -> void: gain_effects.append(effect))
	var capacity: int = SaveData.monster_capacity(progress)
	if capacity <= 0:
		return MonsterAcquisition.Outcome.INVALID_DATA
	if SaveData.monsters(progress).size() >= capacity:
		return MonsterAcquisition.Outcome.BAG_FULL
	var monsters: Array = progress["monsters"]
	monsters.append(monster)
	return MonsterAcquisition.Outcome.OBTAINED


## 放弃未确认的旧账户事务时只恢复本地预留，不声称服务端请求未执行；任何不符都是技术错误。
static func abandon(progress: Dictionary) -> TransactionSettlement:
	var slot: int = int(progress.get("slot", -1))
	if not Story.validate_progress(progress, slot) or not progress.get(Transaction.KEY) is Dictionary:
		return TransactionSettlement.technical_error("待放弃的市场事务无效。")
	var pending: Dictionary = progress[Transaction.KEY]
	if not Transaction.valid(pending):
		return TransactionSettlement.technical_error("待放弃的市场事务无效。")
	var next: Dictionary = progress.duplicate(true)
	if pending.action == "market-create":
		var index: int = pending.removed_index
		var monsters: Array = next.monsters
		if index > monsters.size():
			return TransactionSettlement.technical_error("无法恢复出售精灵的位置。")
		var removed: Dictionary = pending.removed_monster
		monsters.insert(index, removed.duplicate(true))
		if next.get("partyOrder") is Array:
			_restore_party_indices(next.partyOrder, index)
	next.erase(Transaction.KEY)
	if not Story.validate_progress(next, slot):
		return TransactionSettlement.technical_error("恢复出售精灵后的存档无效。")
	var no_effects: Array[Dictionary] = []
	return TransactionSettlement.settled(next, {}, 0, no_effects)


static func _restore_party_indices(order: Array, index: int) -> void:
	for i: int in order.size():
		if int(order[i]) >= index:
			order[i] = int(order[i]) + 1


static func _valid_listing(pending: Dictionary, listing: Dictionary) -> bool:
	if not Transaction._hex(listing.get("id"), 16) or \
			not listing.get("monster") is Dictionary or listing.monster.is_empty():
		return false
	if not (listing.get("price") is int or listing.get("price") is float):
		return false
	var price: float = float(listing.price)
	if not is_finite(price) or floor(price) != price or price <= 0.0 or price > 1000000.0:
		return false
	var action: String = pending.action
	if action == "market-create":
		var parser: JSON = JSON.new()
		if parser.parse(pending.body_json) != OK:
			return false
		return listing.get("seller") == pending.username and listing.get("status") == "active" and \
			listing.price == parser.data.price and \
			Transaction._matches_json(pending.removed_monster, listing.monster)
	if listing.id != pending.listing_id:
		return false
	if action == "market-buy":
		var parser: JSON = JSON.new()
		if parser.parse(pending.body_json) != OK:
			return false
		return listing.get("buyer") == pending.username and listing.get("status") == "sold" and \
			listing.price == parser.data.expected_price
	if action == "market-cancel":
		return listing.get("seller") == pending.username and listing.get("status") == "cancelled"
	return listing.get("seller") == pending.username and listing.get("status") == "sold" and \
		listing.get("collected") == true
