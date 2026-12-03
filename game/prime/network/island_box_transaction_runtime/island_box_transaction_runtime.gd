extends RefCounted
## 宝箱事务只生成存档副本；宿主负责持久化后发送、核对回执后再次持久化。

const Transaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Market = preload("res://game/save/market_transaction/market_transaction.gd")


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


static func settle(progress: Dictionary, status: int, receipt: Variant) -> Dictionary:
	var slot := int(progress.get("slot", -1))
	if not Story.validate_progress(progress, slot):
		return {"ok": false, "error": "未知岛宝箱事务存档无效。"}
	var pending: Variant = progress.get(Transaction.KEY)
	if not Transaction.valid(pending) or not Transaction.receipt_matches(pending, status, receipt):
		return {"ok": false, "error": "未知岛宝箱回执无法确认，存档未更改。"}
	var next: Dictionary = pending.reward_progress.duplicate(true) if status == 200 else \
		progress.duplicate(true)
	next.erase(Transaction.KEY)
	if not Story.validate_progress(next, slot):
		return {"ok": false, "error": "未知岛宝箱结算结果无效。"}
	return {"ok": true, "progress": next, "result": receipt.result, "status": status}
