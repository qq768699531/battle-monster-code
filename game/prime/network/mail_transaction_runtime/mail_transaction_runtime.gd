extends RefCounted
## 邮箱操作先保存意图；领取在回执确认后走本地奖励入口，再由宿主写盘并展示提示。

const Transaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
const HIGH_GRADE_GIFT_ITEM: int = 7022
const FREE_GIFT_GRADE_MAX: int = 3


static func prepare(progress: Dictionary, action: String, parameters: Dictionary,
		service_id: String, username: String, id: String,
		resources: Object = null) -> TransactionPreparation:
	var slot: int = int(progress.get("slot", -1))
	if not Story.validate_progress(progress, slot):
		return TransactionPreparation.technical_error("邮箱交易存档无效。")
	if progress.has(Transaction.KEY):
		return TransactionPreparation.technical_error("已有待确认的邮箱交易。")
	var next: Dictionary = progress.duplicate(true)
	var body: Dictionary = {}
	var mail_id: String = ""
	if action == "mail-send":
		if not parameters.get("gift") is Dictionary or not Transaction.valid_gift(parameters.gift):
			return TransactionPreparation.technical_error("赠送内容无效。")
		var gift: Dictionary = parameters.gift
		if not Transaction._integer(parameters.get("price", 0), 0, Transaction.MAX_PRICE):
			return TransactionPreparation.technical_error("要求付款金额无效。")
		var price: int = int(parameters.get("price", 0))
		if price > 0 and (gift.kind != "monster" or parameters.has("present_day")):
			return TransactionPreparation.technical_error("要求付款金额无效。")
		if price > 0:
			body["price"] = price
		if parameters.has("present_day"):
			body["present_day"] = parameters.present_day
		elif gift.kind == "money":
			if Story.money_of(next) < int(gift.amount):
				return TransactionPreparation.rejected("金币不足。")
			Story.add_money_to(next, -int(gift.amount))
		elif gift.kind == "monster":
			if not parameters.get("index") is int:
				return TransactionPreparation.technical_error("赠送精灵下标类型无效。")
			var index: int = parameters.index
			if index < 0 or index >= next.monsters.size() or \
					not Story.valid_monster(gift.monster) or \
					next.monsters[index] != gift.monster:
				return TransactionPreparation.technical_error("赠送精灵记录无效。")
			if index in SaveData.party_order(next):
				return TransactionPreparation.rejected("出战中的精灵不能赠送。")
			if resources == null:
				return TransactionPreparation.technical_error("无法读取精灵赠送所需的游戏资源。")
			var story: Story = Story.new(resources, next, StoryBattle)
			var catalog: GameplayData = story._gameplay()
			var definition: MonsterDefinition = null
			if catalog != null:
				definition = catalog.monster(int(gift.monster.species))
			if definition == null:
				story.dispose()
				return TransactionPreparation.technical_error("无法读取赠送精灵的品级。")
			if definition.attribute_entry > FREE_GIFT_GRADE_MAX and not _consume_gift_item(story):
				story.dispose()
				return TransactionPreparation.rejected("赠送高品级精灵需要道具 7022。")
			next = story.progress.duplicate(true)
			story.dispose()
			Story.remove_monster_at(next, index)
		else:
			return TransactionPreparation.rejected("每日礼物尚未准备。")
		body["recipient_id"] = parameters.get("recipient_id")
		body["gift"] = gift
	elif action == "mail-claim":
		mail_id = str(parameters.get("mail_id", ""))
		if not parameters.get("gift") is Dictionary:
			return TransactionPreparation.technical_error("邮件附件无效。")
		var gift: Dictionary = Story.normalize_integer_types(parameters.gift)
		if not Transaction.valid_gift(gift):
			return TransactionPreparation.technical_error("邮件附件无效。")
		if not Transaction._integer(parameters.get("price", 0), 0, Transaction.MAX_PRICE):
			return TransactionPreparation.technical_error("邮件付款金额无效。")
		var price: int = int(parameters.get("price", 0))
		if price > 0 and gift.kind != "monster":
			return TransactionPreparation.technical_error("邮件付款金额无效。")
		var preview: TransactionSettlement = _claim(next, gift, price, resources)
		if preview.status == TransactionSettlement.Status.TECHNICAL_ERROR:
			return TransactionPreparation.already_reported()
		if preview.status == TransactionSettlement.Status.REJECTED:
			return TransactionPreparation.rejected(preview.rejection)
		body = {"gift": gift}
		if price > 0:
			body["price"] = price
	elif action == "mail-delete":
		mail_id = str(parameters.get("mail_id", ""))
	else:
		return TransactionPreparation.technical_error("不支持的邮箱操作。")
	var pending: Dictionary = {"version": Transaction.VERSION, "id": id, "service_id": service_id,
		"username": username, "action": action, "mail_id": mail_id,
		"body_json": JSON.stringify(body, "", true, true), "success_progress": next}
	if action == "mail-claim":
		pending["deferred_claim"] = true
	var saved: Dictionary = progress.duplicate(true)
	saved[Transaction.KEY] = pending
	if not Transaction.valid(pending) or not Story.validate_progress(saved, slot):
		return TransactionPreparation.technical_error("邮箱事务参数无效。")
	return TransactionPreparation.prepared(saved)


static func _consume_gift_item(story: Story) -> bool:
	var inventory: Dictionary = story.progress.inventory
	var held: int = 0
	for key: String in inventory:
		if key.is_valid_int() and int(key) == HIGH_GRADE_GIFT_ITEM:
			held += int(inventory[key])
	return held >= 1 and story._delete_inventory_item(HIGH_GRADE_GIFT_ITEM, 1)


## 回执结算：回执或存档不符为技术错误；延迟领取时金币不足、包满等为业务拒绝，待确认事务保持不变。
static func settle(progress: Dictionary, status: int, receipt: Dictionary,
		resources: Object = null) -> TransactionSettlement:
	var slot: int = int(progress.get("slot", -1))
	if not Story.validate_progress(progress, slot) or not progress.get(Transaction.KEY) is Dictionary:
		return TransactionSettlement.technical_error("邮箱事务存档无效。")
	var pending: Dictionary = progress[Transaction.KEY]
	if not Transaction.valid(pending) or not Transaction.receipt_matches(pending, status, receipt):
		return TransactionSettlement.technical_error("邮箱事务回执无法确认，存档未更改。")
	var succeeded: bool = status == 200 or status == 201
	var claiming: bool = succeeded and pending.action == "mail-claim"
	var deferred: bool = claiming and pending.get("deferred_claim", false)
	var gain_effects: Array[Dictionary] = []
	var next: Dictionary
	if succeeded:
		next = pending.success_progress.duplicate(true)
	else:
		next = progress.duplicate(true)
	if deferred:
		var body: Dictionary = JSON.parse_string(pending.body_json)
		var current: Dictionary = progress.duplicate(true)
		current.erase(Transaction.KEY)
		var granted: TransactionSettlement = _claim(current, Story.normalize_integer_types(body.gift),
			int(body.get("price", 0)), resources)
		if granted.status != TransactionSettlement.Status.SETTLED:
			return granted
		next = granted.progress
		gain_effects = granted.gain_effects
	next.erase(Transaction.KEY)
	if not Story.validate_progress(next, slot):
		return TransactionSettlement.technical_error("邮箱事务结算结果无效。")
	if claiming and not deferred:
		var recorded: TransactionSettlement = _recorded_claim_effects(pending)
		if recorded.status != TransactionSettlement.Status.SETTLED:
			return recorded
		gain_effects = recorded.gain_effects
	var result: Dictionary = receipt.result
	return TransactionSettlement.settled(next, result, status, gain_effects)


## 旧版即时领取事务：奖励已在准备时写入 `success_progress`，这里只还原获得提示。
static func _recorded_claim_effects(pending: Dictionary) -> TransactionSettlement:
	var effects: Array[Dictionary] = []
	var body: Dictionary = JSON.parse_string(pending.body_json)
	if pending.has("gain_effects"):
		effects.assign(pending.gain_effects)
	elif body.gift.kind == "money":
		effects.append(RewardGrant.money_effect(int(body.gift.amount)))
	elif body.gift.kind == "item":
		effects.append({"itemId": int(body.gift.id), "count": int(body.gift.quantity)})
	else:
		var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
		var definition: MonsterDefinition = null
		if catalog != null:
			definition = catalog.monster(int(body.gift.monster.species))
		if definition == null:
			return TransactionSettlement.technical_error("无法读取领取精灵的资料。")
		effects.append(MonsterAcquisition.effect(body.gift.monster, definition))
	return TransactionSettlement.settled({}, {}, 0, effects)


## 领取附件：金币不足、金币上限、包满为业务拒绝；资源缺失或附件数据损坏为技术错误。
static func _claim(progress: Dictionary, gift: Dictionary, price: int,
		resources: Object) -> TransactionSettlement:
	if price > Story.money_of(progress):
		return TransactionSettlement.rejected("金币不足，无法领取此邮件。")
	var next: Dictionary = progress.duplicate(true)
	var gain_effects: Array[Dictionary] = []
	Story.add_money_to(next, -price)
	if gift.kind == "money":
		if int(gift.amount) > Story.MONEY_MAX - Story.money_of(next):
			return TransactionSettlement.rejected("金币已达上限，无法领取此邮件。")
		RewardGrant.money(next, int(gift.amount),
			func(_kind: String, effect: Dictionary) -> void: gain_effects.append(effect))
		return TransactionSettlement.settled(next, {}, 0, gain_effects)
	if resources == null:
		return TransactionSettlement.technical_error("无法读取领取附件所需的游戏资源。")
	var story: Story = Story.new(resources, next, StoryBattle)
	story.notice_sink = Callable(story, "_emit")
	var granted: TransactionSettlement = _grant_gift(story, gift)
	if granted.status != TransactionSettlement.Status.SETTLED:
		story.dispose()
		return granted
	for effect: Dictionary in story.take_effects():
		if effect.kind in ["item-obtained", "monster-obtained", "quest-progress"]:
			effect.erase("id")
			gain_effects.append(effect)
	next = story.progress.duplicate(true)
	story.dispose()
	return TransactionSettlement.settled(next, {}, 0, gain_effects)


## 精灵或道具附件入包；成功只表示 `story.progress` 已写入，提示由调用方从 story 取出。
static func _grant_gift(story: Story, gift: Dictionary) -> TransactionSettlement:
	if gift.kind != "monster":
		var item_status: int = story._add_inventory_item_status(int(gift.id),
			int(gift.quantity))
		if item_status == RewardGrant.ItemStatus.FULL:
			return TransactionSettlement.rejected("背包已满，无法领取此邮件。")
		if item_status != RewardGrant.ItemStatus.SUCCESS:
			return TransactionSettlement.already_reported()
		return TransactionSettlement.settled(story.progress, {}, 0, [])
	if not Story.valid_monster(gift.monster) or \
			not gift.monster.level is int or gift.monster.level <= 0:
		return TransactionSettlement.technical_error("邮件精灵数据无效。")
	var gift_monster: Dictionary = gift.monster.duplicate(true)
	var outcome: MonsterAcquisition.Outcome = MonsterAcquisition.check(story.progress, gift_monster,
		story._gameplay())
	if outcome == MonsterAcquisition.Outcome.BAG_FULL:
		return TransactionSettlement.rejected("怪物背包已满，无法领取此邮件。")
	if outcome == MonsterAcquisition.Outcome.INVALID_DATA:
		return TransactionSettlement.already_reported()
	var obtained: MonsterAcquisition.Outcome = story.capture_monster(gift_monster)
	if obtained != MonsterAcquisition.Outcome.OBTAINED:
		return TransactionSettlement.technical_error("邮件精灵入包检查通过后仍未入包：%d" % obtained)
	return TransactionSettlement.settled(story.progress, {}, 0, [])
