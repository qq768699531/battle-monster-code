extends RefCounted
## 挑战连胜与完成时间随对局结果同一存档写入；原版十连胜后抽取一项奖励。
## 中途离开保留连胜；day 使用宿主的每日刷新日界，跨日重新计数。
## 旧记录未保存日界，不能证明仍在有效期，继续挑战时按过期处理。
## 十连胜只登记抽中的奖励；战果回执确认后由宿主入账并保存领取标记，再显示确认窗。

const Journal = preload("res://game/save/battle_transaction/battle_transaction.gd")
const KEY := "networkBattleChallenge"
const VERSION := 1
const WIN_LIMIT := 10
const REWARDS := [[7000, 5], [7002, 5], [7004, 5], [7005, 5], [7006, 5],
	[7007, 5], [7011, 1], [7012, 1], [7013, 2], [7014, 2],
	[7019, 5], [7020, 5], [7022, 3], [26000, 10000], [26000, 20000]]


static func valid(value: Variant) -> bool:
	return value is Dictionary and value.get("version") == VERSION and \
		value.get("active") is bool and value.get("wins") is int and \
		value.wins >= 0 and value.wins <= WIN_LIMIT and \
		(not value.active or value.wins < WIN_LIMIT) and \
		value.get("completed_at") is int and value.completed_at >= 0 and \
		(not value.has("day") or (value.day is int and value.day >= 0)) and \
		(not value.has("reward") or (not value.active and value.wins == WIN_LIMIT and \
			value.completed_at > 0 and _valid_reward(value.reward))) and \
		Journal.Transaction._hex(value.get("service_id"), 32) and \
		Journal._valid_name(value.get("username"))


static func can_continue(value: Variant, today: int) -> bool:
	return valid(value) and value.active and value.has("day") and value.day == today


static func _valid_reward(value: Variant) -> bool:
	return value is Dictionary and value.get("item") is int and value.get("count") is int and \
		[value.item, value.count] in REWARDS and value.get("claimed") is bool and \
		value.get("announced") is bool and (value.claimed or not value.announced)


static func reward_notice_pending(value: Variant) -> bool:
	return valid(value) and value.has("reward") and not value.reward.announced


static func start(progress: Dictionary, service_id: String, username: String,
		now: int, today: int, completed_day: int) -> Dictionary:
	var previous: Variant = progress.get(KEY)
	if previous != null and not valid(previous):
		return {"ok": false, "error": "挑战赛进度无效。"}
	if now <= 0 or today < 0:
		return {"ok": false, "error": "无法确认服务器时间，不能开始挑战。"}
	if previous is Dictionary and previous.has("reward") and not previous.reward.claimed:
		return {"ok": false, "error": "还有挑战赛奖励待领取，请整理背包后返回挑战赛领取。"}
	if can_continue(previous, today):
		if previous.service_id != service_id or previous.username != username:
			return {"ok": false, "error": "挑战赛所属账户或服务不匹配。"}
		return {"ok": true}
	if previous is Dictionary and previous.completed_at > 0 and completed_day == today:
		return {"ok": false, "error": "今天已经完成挑战赛。"}
	var completed_at := 0
	if previous is Dictionary:
		completed_at = int(previous.completed_at)
	progress[KEY] = {"version": VERSION, "active": true, "wins": 0,
		"day": today,
		"completed_at": completed_at,
		"service_id": service_id, "username": username}
	return {"ok": true}


static func finish(progress: Dictionary, result: String, now: int, today: int, roll: Callable) -> Dictionary:
	var state: Variant = progress.get(KEY)
	if not valid(state) or not state.active or result not in ["win", "loss"] or now <= 0 or today < 0:
		return {"ok": false, "error": "挑战赛结果或进度无效。"}
	if not can_continue(state, today):
		state.wins = 0
		state.day = today
	if result == "loss":
		state.active = false
		return {"ok": true, "complete": false}
	state.wins += 1
	if state.wins < WIN_LIMIT:
		return {"ok": true, "complete": false}
	var selected := int(roll.call(REWARDS.size()))
	if selected < 0 or selected >= REWARDS.size():
		return {"ok": false, "error": "挑战赛奖励随机值无效。"}
	var reward: Array = REWARDS[selected]
	state.active = false
	state.completed_at = now
	state["reward"] = {"item": int(reward[0]), "count": int(reward[1]),
		"claimed": false, "announced": false}
	return {"ok": true, "complete": true, "reward": reward}
