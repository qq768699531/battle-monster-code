extends RefCounted
## 邮箱操作先保存意图；领取在回执确认后走本地奖励入口，再由宿主写盘并展示提示。

const Transaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
const HIGH_GRADE_GIFT_ITEM := 7022
const FREE_GIFT_GRADE_MAX := 3


static func prepare(progress: Dictionary, action: String, parameters: Dictionary,
		service_id: String, username: String, id: String, resources: Object = null) -> Dictionary:
	var slot := int(progress.get("slot", -1))
	if progress.has(Transaction.KEY) or not Story.validate_progress(progress, slot):
		return {"ok": false, "error": "存档无效或已有待确认的邮箱交易。"}
	var next := progress.duplicate(true)
	var body := {}
	var mail_id := ""
	if action == "mail-send":
		var gift: Variant = parameters.get("gift")
		if not Transaction.valid_gift(gift):
			return {"ok": false, "error": "赠送内容无效。"}
		var price: Variant = parameters.get("price", 0)
		if not Transaction._integer(price, 0, Transaction.MAX_PRICE) or \
				(int(price) > 0 and (gift.kind != "monster" or parameters.has("present_day"))):
			return {"ok": false, "error": "要求付款金额无效。"}
		if int(price) > 0:
			body["price"] = int(price)
		if parameters.has("present_day"):
			body["present_day"] = parameters.present_day
		elif gift.kind == "money":
			if Story.money_of(next) < int(gift.amount):
				return {"ok": false, "error": "金币不足。"}
			Story.add_money_to(next, -int(gift.amount))
		elif gift.kind == "monster":
			var index: Variant = parameters.get("index")
			if not index is int or index in SaveData.party_order(next) or \
					index < 0 or index >= next.monsters.size() or \
					not Story.valid_monster(gift.monster) or \
					next.monsters[index] != gift.monster:
				return {"ok": false, "error": "赠送精灵无效或已在队伍中。"}
			if resources == null:
				return {"ok": false, "error": "无法读取精灵赠送所需的游戏资源。"}
			var story := Story.new(resources, next, StoryBattle)
			var catalog: GameplayData = story._gameplay()
			var definition: MonsterDefinition = null
			if catalog != null:
				definition = catalog.monster(int(gift.monster.species))
			if definition == null:
				story.dispose()
				return {"ok": false, "error": "无法读取赠送精灵的品级。"}
			if definition.attribute_entry > FREE_GIFT_GRADE_MAX and not _consume_gift_item(story):
				story.dispose()
				return {"ok": false, "error": "赠送高品级精灵需要道具 7022。"}
			next = story.progress.duplicate(true)
			story.dispose()
			Story.remove_monster_at(next, index)
		else:
			return {"ok": false, "error": "每日礼物尚未准备。"}
		body["recipient_id"] = parameters.get("recipient_id")
		body["gift"] = gift
	elif action == "mail-claim":
		mail_id = str(parameters.get("mail_id", ""))
		var gift: Variant = Story.normalize_integer_types(parameters.get("gift"))
		if not Transaction.valid_gift(gift):
			return {"ok": false, "error": "邮件附件无效。"}
		var price: Variant = parameters.get("price", 0)
		if not Transaction._integer(price, 0, Transaction.MAX_PRICE) or \
				(int(price) > 0 and gift.kind != "monster"):
			return {"ok": false, "error": "邮件付款金额无效。"}
		var preview := _claim(next, gift, int(price), resources)
		if not preview.ok:
			return preview
		body = {"gift": gift}
		if int(price) > 0:
			body["price"] = int(price)
	elif action == "mail-delete":
		mail_id = str(parameters.get("mail_id", ""))
	else:
		return {"ok": false, "error": "不支持的邮箱操作。"}
	var pending := {"version": Transaction.VERSION, "id": id, "service_id": service_id,
		"username": username, "action": action, "mail_id": mail_id,
		"body_json": JSON.stringify(body, "", true, true), "success_progress": next}
	if action == "mail-claim":
		pending["deferred_claim"] = true
	var saved := progress.duplicate(true)
	saved[Transaction.KEY] = pending
	if not Transaction.valid(pending) or not Story.validate_progress(saved, slot):
		return {"ok": false, "error": "邮箱事务参数无效。"}
	return {"ok": true, "progress": saved}


static func _consume_gift_item(story: Story) -> bool:
	var inventory: Dictionary = story.progress.inventory
	var held := 0
	for key: Variant in inventory:
		if str(key).is_valid_int() and int(key) == HIGH_GRADE_GIFT_ITEM:
			held += int(inventory[key])
	return held >= 1 and story._delete_inventory_item(HIGH_GRADE_GIFT_ITEM, 1)


static func settle(progress: Dictionary, status: int, receipt: Variant,
		resources: Object = null) -> Dictionary:
	var slot := int(progress.get("slot", -1))
	if not Story.validate_progress(progress, slot):
		return {"ok": false, "error": "邮箱事务存档无效。"}
	var pending: Variant = progress.get(Transaction.KEY)
	if not Transaction.valid(pending) or not Transaction.receipt_matches(pending, status, receipt):
		return {"ok": false, "error": "邮箱事务回执无法确认，存档未更改。"}
	var succeeded := status == 200 or status == 201
	var gain_effects: Array = []
	var next: Dictionary
	if succeeded:
		next = pending.success_progress.duplicate(true)
	else:
		next = progress.duplicate(true)
	if succeeded and pending.action == "mail-claim" and pending.get("deferred_claim", false):
		var body: Dictionary = JSON.parse_string(pending.body_json)
		var current := progress.duplicate(true)
		current.erase(Transaction.KEY)
		var granted := _claim(current, Story.normalize_integer_types(body.gift),
			int(body.get("price", 0)), resources)
		if not granted.ok:
			return granted
		next = granted.progress
		gain_effects = granted.gain_effects
	next.erase(Transaction.KEY)
	if not Story.validate_progress(next, slot):
		return {"ok": false, "error": "邮箱事务结算结果无效。"}
	if succeeded and pending.action == "mail-claim" and not pending.get("deferred_claim", false):
		var body: Dictionary = JSON.parse_string(pending.body_json)
		if pending.has("gain_effects"):
			gain_effects = pending.gain_effects
		elif body.gift.kind == "money":
			gain_effects = [RewardGrant.money_effect(int(body.gift.amount))]
		elif body.gift.kind == "item":
			gain_effects = [{"itemId": int(body.gift.id), "count": int(body.gift.quantity)}]
		else:
			var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
			var definition: MonsterDefinition = null
			if catalog != null:
				definition = catalog.monster(int(body.gift.monster.species))
			if definition == null:
				return {"ok": false, "error": "无法读取领取精灵的资料。"}
			gain_effects = [MonsterAcquisition.effect(body.gift.monster, definition)]
	return {"ok": true, "progress": next, "result": receipt.result, "status": status,
		"gain_effects": gain_effects}


static func _claim(progress: Dictionary, gift: Dictionary, price: int,
		resources: Object) -> Dictionary:
	if price > Story.money_of(progress):
		return {"ok": false, "error": "金币不足，无法领取此邮件。"}
	var next := progress.duplicate(true)
	var gain_effects: Array = []
	Story.add_money_to(next, -price)
	if gift.kind == "money":
		if int(gift.amount) > Story.MONEY_MAX - Story.money_of(next):
			return {"ok": false, "error": "金币已达上限，无法领取此邮件。"}
		RewardGrant.money(next, int(gift.amount),
			func(_kind: String, effect: Dictionary) -> void: gain_effects.append(effect))
	else:
		if resources == null:
			return {"ok": false, "error": "无法读取领取附件所需的游戏资源。"}
		var story := Story.new(resources, next, StoryBattle)
		story.notice_sink = Callable(story, "_emit")
		if gift.kind == "monster":
			if not Story.valid_monster(gift.monster) or \
					not gift.monster.level is int or gift.monster.level <= 0:
				story.dispose()
				return {"ok": false, "error": "邮件精灵数据无效。"}
			var error: String = story.capture_monster(gift.monster.duplicate(true))
			if not error.is_empty():
				story.dispose()
				return {"ok": false, "error": error}
		elif not story._add_inventory_item(int(gift.id), int(gift.quantity), false):
			story.dispose()
			return {"ok": false, "error": "背包已满或邮件道具无效。"}
		for effect: Dictionary in story.take_effects():
			if effect.kind in ["item-obtained", "monster-obtained", "quest-progress"]:
				effect.erase("id")
				gain_effects.append(effect)
		next = story.progress.duplicate(true)
		story.dispose()
	return {"ok": true, "progress": next, "gain_effects": gain_effects}
