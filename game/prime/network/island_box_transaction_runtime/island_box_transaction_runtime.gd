extends RefCounted
## 宝箱事务保存预检快照；回执确认后重放本地发奖，再由宿主持久化结果。

const Transaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Market = preload("res://game/save/market_transaction/market_transaction.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")


static func prepare(progress: Dictionary, rewarded: Dictionary, details: Dictionary) -> Dictionary:
	var slot := int(progress.get("slot", -1))
	if progress.has(Transaction.KEY) or progress.has(Market.KEY) or \
			not Story.validate_progress(progress, slot) or \
			not Story.validate_progress(rewarded, slot):
		return {"ok": false, "error": "存档无效或已有待确认交易。"}
	var pending := details.duplicate(true)
	pending["version"] = Transaction.VERSION
	pending["reward_progress"] = rewarded.duplicate(true)
	var next := progress.duplicate(true)
	next[Transaction.KEY] = pending
	if not Story.validate_progress(next, slot):
		return {"ok": false, "error": "未知岛宝箱事务参数无效。"}
	return {"ok": true, "progress": next}


static func settle(progress: Dictionary, status: int, receipt: Variant,
		resources: Object = null) -> Dictionary:
	var slot := int(progress.get("slot", -1))
	if not Story.validate_progress(progress, slot):
		return {"ok": false, "error": "未知岛宝箱事务存档无效。"}
	var pending: Variant = progress.get(Transaction.KEY)
	if not Transaction.valid(pending) or not Transaction.receipt_matches(pending, status, receipt):
		return {"ok": false, "error": "未知岛宝箱回执无法确认，存档未更改。"}
	var next: Dictionary
	if status == 200:
		next = pending.reward_progress.duplicate(true)
	else:
		next = progress.duplicate(true)
	var gain_effects: Array = []
	if status == 200 and pending.get("deferred_grant", false):
		if resources == null:
			return {"ok": false, "error": "无法读取宝箱奖励所需的游戏资源。"}
		var current := progress.duplicate(true)
		current.erase(Transaction.KEY)
		var story := Story.new(resources, current, StoryBattle)
		story.notice_sink = Callable(story, "_emit")
		var granted: Dictionary = story.apply_box_drop(pending.map, pending.item)
		if not granted.get("ok", false) or granted.get("added") != pending.added or \
				story.progress != pending.reward_progress:
			story.dispose()
			return {"ok": false, "error": "宝箱奖励与预检结果不一致。"}
		for effect: Dictionary in story.take_effects():
			if effect.kind in ["item-obtained", "monster-obtained", "quest-progress"]:
				gain_effects.append(effect)
		next = story.progress.duplicate(true)
		story.dispose()
	elif status == 200 and pending.added:
		gain_effects.append({"itemId": pending.item.id, "count": pending.item.count})
	next.erase(Transaction.KEY)
	if not Story.validate_progress(next, slot):
		return {"ok": false, "error": "未知岛宝箱结算结果无效。"}
	return {"ok": true, "progress": next, "result": receipt.result, "status": status,
		"gain_effects": gain_effects}
