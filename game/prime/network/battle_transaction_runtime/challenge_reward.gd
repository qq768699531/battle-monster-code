extends RefCounted

## 十连胜奖项在战斗结束时已抽定。战果确认后才领取，容量不足或写盘失败保留原奖项。
## 领取与已提示标记同笔写盘。再次查看已领取、已提示的奖励时只生成文字。
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const InventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const TransactionSlot = preload("res://game/save/transaction_slot/transaction_slot.gd")
const BattleTransaction = preload("res://game/save/battle_transaction/battle_transaction.gd")
const BattleChallenge = preload("res://game/save/battle_challenge/battle_challenge.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")


static func should_show(challenge: Variant, now: int) -> bool:
	return BattleChallenge.valid(challenge) and challenge.has("reward") and \
		(not challenge.reward.claimed or Story.island_day(challenge.completed_at) == Story.island_day(now))


static func claim(target: TransactionSlot, event_scripts: EventScripts, force_notice := false) -> String:
	var saved := target.read()
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary:
		push_error("无法读取挑战赛奖励存档。")
		return ""
	var challenge: Variant = progress.get(BattleChallenge.KEY)
	if not BattleChallenge.reward_notice_pending(challenge) and not force_notice:
		return ""
	if not BattleChallenge.valid(challenge) or not challenge.has("reward"):
		push_error("挑战赛奖励数据无效。")
		return ""
	if progress.has(BattleTransaction.KEY):
		return "挑战赛战果尚未确认。"
	var reward: Dictionary = challenge.reward
	var label: String
	if ItemKind.kind_of(reward.item) == InventoryRules.Pseudo.MONEY:
		label = AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MONEY_LABEL)
	else:
		var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
		var record: ItemDefinition = null
		if catalog != null:
			record = catalog.item(reward.item)
		if record == null:
			push_error("无法读取挑战赛奖励道具 %d。" % reward.item)
			return ""
		label = ""
		if not record.name_record.is_empty():
			var source := "common/item_basic.dat"
			if record.name_record.begins_with("item_skill."):
				source = "common/item_skill.dat"
			label = str(AssetCatalog.text_message(source, record.name_record))
	if label.is_empty():
		push_error("挑战赛奖励缺少名称。")
		return ""
	var notice := "挑战赛十连胜完成！\n获得%s：%d。" % [label, reward.count]
	if reward.claimed and reward.announced:
		return notice
	if not reward.claimed:
		if ItemKind.kind_of(reward.item) == InventoryRules.Pseudo.MONEY and \
				Story.money_of(progress) > RewardGrant.MONEY_MAX - reward.count:
			return "金币将超过上限；挑战赛奖励已保留，请消费金币后再领取。"
		var resources := WorldResources.new()
		if not resources.initialize(AssetCatalog, event_scripts):
			return ""
		var story := Story.new(resources, progress, StoryBattle)
		var item_status: int = story._add_inventory_item_status(reward.item, reward.count)
		if item_status != RewardGrant.ItemStatus.SUCCESS:
			story.dispose()
			if item_status == RewardGrant.ItemStatus.FULL:
				return "挑战赛奖励%s：%d。\n未能入包，已保留；整理背包后再领取。" % [label, reward.count]
			return ""
		progress = story.progress.duplicate(true)
		story.dispose()
	progress[BattleChallenge.KEY].reward.claimed = true
	progress[BattleChallenge.KEY].reward.announced = true
	if not Story.validate_progress(progress, target.index):
		push_error("挑战赛奖励领取后的存档无效，奖励未发放。")
		return ""
	var error := target.commit(progress)
	if error != OK:
		push_error("挑战赛奖励保存失败：%s；奖励已保留。" % error_string(error))
		return ""
	return notice
