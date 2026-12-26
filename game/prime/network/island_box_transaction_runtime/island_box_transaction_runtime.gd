extends RefCounted
## 宝箱事务保存预检快照；回执确认后重放本地发奖，再由宿主持久化结果。

const Transaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Market = preload("res://game/save/market_transaction/market_transaction.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")


## 准备只写本地待确认快照；存档已有事务或快照无效都是技术错误（宿主应在之前拦截），本流程无业务拒绝。
static func prepare(progress: Dictionary, rewarded: Dictionary,
		details: Dictionary) -> TransactionPreparation:
	var slot: int = int(progress.get("slot", -1))
	if progress.has(Transaction.KEY) or progress.has(Market.KEY) or \
			not Story.validate_progress(progress, slot) or \
			not Story.validate_progress(rewarded, slot):
		return TransactionPreparation.technical_error("存档无效或已有待确认交易。")
	var pending: Dictionary = details.duplicate(true)
	pending["version"] = Transaction.VERSION
	pending["reward_progress"] = rewarded.duplicate(true)
	var next: Dictionary = progress.duplicate(true)
	next[Transaction.KEY] = pending
	if not Story.validate_progress(next, slot):
		return TransactionPreparation.technical_error("未知岛宝箱事务参数无效。")
	return TransactionPreparation.prepared(next)


## 回执结算：回执、资源或预检快照不符均为技术错误；本流程没有业务拒绝分支（4xx 回执由服务端判定后照常结算）。
static func settle(progress: Dictionary, status: int, receipt: Dictionary,
		resources: Object = null) -> TransactionSettlement:
	var slot: int = int(progress.get("slot", -1))
	if not Story.validate_progress(progress, slot) or not progress.get(Transaction.KEY) is Dictionary:
		return TransactionSettlement.technical_error("未知岛宝箱事务存档无效。")
	var pending: Dictionary = progress[Transaction.KEY]
	if not Transaction.valid(pending) or not Transaction.receipt_matches(pending, status, receipt):
		return TransactionSettlement.technical_error("未知岛宝箱回执无法确认，存档未更改。")
	var next: Dictionary
	if status == 200:
		next = pending.reward_progress.duplicate(true)
	else:
		next = progress.duplicate(true)
	var gain_effects: Array[Dictionary] = []
	if status == 200 and pending.get("deferred_grant", false):
		if resources == null:
			return TransactionSettlement.technical_error("无法读取宝箱奖励所需的游戏资源。")
		var current: Dictionary = progress.duplicate(true)
		current.erase(Transaction.KEY)
		var story: Story = Story.new(resources, current, StoryBattle)
		story.notice_sink = Callable(story, "_emit")
		# 回执已确认开箱。存档只结算物品，访问岛的箱子由野外现场开启。
		var added := story._add_inventory_item(pending.item.id, pending.item.count)
		# 与野外预演使用同一套本土快照规则，再核对背包和其余奖励。
		next = Story.with_saved_location(story.progress, progress, true)
		if added != pending.added or next != pending.reward_progress:
			story.dispose()
			return TransactionSettlement.technical_error("宝箱奖励与预检结果不一致。")
		for effect: Dictionary in story.take_effects():
			if effect.kind in ["item-obtained", "monster-obtained", "quest-progress"]:
				gain_effects.append(effect)
		story.dispose()
	elif status == 200 and pending.added:
		gain_effects.append({"itemId": pending.item.id, "count": pending.item.count})
	next.erase(Transaction.KEY)
	if not Story.validate_progress(next, slot):
		return TransactionSettlement.technical_error("未知岛宝箱结算结果无效。")
	var result: Dictionary = receipt.result
	return TransactionSettlement.settled(next, result, status, gain_effects)
