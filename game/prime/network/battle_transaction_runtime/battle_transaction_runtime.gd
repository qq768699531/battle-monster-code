extends RefCounted
## 构造日志、核对快照与回执；宿主必须先持久化返回的副本，再发送或继续。

const Journal = preload("res://game/save/battle_transaction/battle_transaction.gd")
const Market = preload("res://game/save/market_transaction/market_transaction.gd")
const Island = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Challenge = preload("res://game/save/battle_challenge/battle_challenge.gd")


static func prepare(progress: Dictionary, service_id: String, username: String,
		encounter_id: String, opponent: String, mode: String, now := 0) -> Dictionary:
	var slot := int(progress.get("slot", -1))
	if progress.has(Journal.KEY) or progress.has(Market.KEY) or progress.has(Island.KEY) or \
			not Story.validate_progress(progress, slot):
		return {"ok": false, "error": "存档无效或已有待确认的事务。"}
	var next := progress.duplicate(true)
	if mode == "challenge":
		var previous: Variant = next.get(Challenge.KEY)
		var completed_at := 0
		if previous is Dictionary:
			completed_at = int(previous.get("completed_at", 0))
		var started := Challenge.start(next, service_id, username, now, Story.island_day(now),
			Story.island_day(completed_at))
		if not started.ok:
			return started
	next[Journal.KEY] = {"version": Journal.VERSION, "id": encounter_id, "service_id": service_id,
		"username": username, "opponent": opponent, "mode": mode, "phase": "create"}
	if not Story.validate_progress(next, slot):
		return {"ok": false, "error": "对局身份或存档无效。"}
	return {"ok": true, "progress": next}


static func activate(progress: Dictionary, status: int, receipt: Variant) -> Dictionary:
	var pending: Variant = progress.get(Journal.KEY)
	if not Story.validate_progress(progress, int(progress.get("slot", -1))) or \
			not Journal.valid(pending) or pending.phase != "create" or status not in [200, 201] or \
			not _receipt_matches(pending, receipt, "active"):
		return {"ok": false, "error": "对局回执无效，未开始战斗。"}
	var encounter: Dictionary = receipt.encounter
	var own: Variant = Story.normalize_integer_types(encounter.get("own_team"))
	var enemy: Variant = Story.normalize_integer_types(encounter.get("team"))
	var party := []
	for index: Variant in progress.get("partyOrder", []):
		if not index is int or index < 0 or index >= progress.monsters.size():
			return {"ok": false, "error": "出战队伍的存档下标无效。"}
		party.append(progress.monsters[index])
	if not Market._matches_json(party, own) or not enemy is Array:
		return {"ok": false, "error": "对局快照与本地队伍不一致。"}
	var next := progress.duplicate(true)
	next[Journal.KEY].merge({"phase": "active", "own_team": own, "team": enemy}, true)
	if not Story.validate_progress(next, int(next.slot)):
		return {"ok": false, "error": "对局快照包含无效队伍。"}
	return {"ok": true, "progress": next}


## 奖励与结果由调用方先写入同一副本；成功保存后才能报告服务器。
static func record_result(progress: Dictionary, result: String) -> Dictionary:
	var pending: Variant = progress.get(Journal.KEY)
	if not Story.validate_progress(progress, int(progress.get("slot", -1))) or \
			not Journal.valid(pending) or pending.phase != "active" or result not in ["win", "loss", "draw"]:
		return {"ok": false, "error": "无法记录对局结果。"}
	var next := progress.duplicate(true)
	next[Journal.KEY].phase = "result"
	next[Journal.KEY].result = result
	if not Story.validate_progress(next, int(next.slot)):
		return {"ok": false, "error": "对局结算存档无效。"}
	return {"ok": true, "progress": next}


static func matches_active(progress: Dictionary, status: int, receipt: Variant) -> bool:
	var pending: Variant = progress.get(Journal.KEY)
	return Story.validate_progress(progress, int(progress.get("slot", -1))) and \
		Journal.valid(pending) and pending.phase == "active" and status == 200 and \
		_receipt_matches(pending, receipt, "active") and \
		Market._matches_json(receipt.encounter.get("own_team"), pending.own_team) and \
		Market._matches_json(receipt.encounter.get("team"), pending.team)


static func acknowledge(progress: Dictionary, status: int, receipt: Variant) -> Dictionary:
	var pending: Variant = progress.get(Journal.KEY)
	if not Story.validate_progress(progress, int(progress.get("slot", -1))) or \
			not Journal.valid(pending) or pending.phase != "result" or status != 200 or \
			not _receipt_matches(pending, receipt, "complete") or \
			receipt.encounter.get("result") != pending.result or \
			not Market._matches_json(receipt.encounter.get("own_team"), pending.own_team) or \
			not Market._matches_json(receipt.encounter.get("team"), pending.team):
		return {"ok": false, "error": "对局结果尚未得到匹配回执。"}
	var next := progress.duplicate(true)
	next.erase(Journal.KEY)
	return {"ok": true, "progress": next}


static func _receipt_matches(pending: Dictionary, receipt: Variant, status: String) -> bool:
	if not receipt is Dictionary or receipt.get("service_id") != pending.service_id or \
			receipt.get("username") != pending.username or not receipt.get("encounter") is Dictionary:
		return false
	var encounter: Dictionary = receipt.encounter
	return encounter.get("id") == pending.id and encounter.get("opponent") == pending.opponent and \
		encounter.get("mode") == pending.mode and encounter.get("status") == status
