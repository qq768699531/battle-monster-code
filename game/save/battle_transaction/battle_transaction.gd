extends RefCounted
## 对局日志与存档同写；确认同一服务和账户的结果回执后才能移除。

const KEY := "pendingBattleEncounter"
const VERSION := 1
const MODES := ["quick", "ranked", "friendly", "challenge", "rematch"]
const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")
const NAME_CHARS := "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"
const NAME_MAX_LENGTH := 24


static func _valid_name(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > NAME_MAX_LENGTH:
		return false
	for index in value.length():
		if not NAME_CHARS.contains(value.substr(index, 1)):
			return false
	return true


static func valid(value: Variant) -> bool:
	if not value is Dictionary or not value.get("version") is int or value.version != VERSION or \
			not Transaction._hex(value.get("id"), 32) or \
			not Transaction._hex(value.get("service_id"), 32) or \
			not _valid_name(value.get("username")) or not _valid_name(value.get("opponent")) or \
			value.opponent == value.username or value.get("mode") not in MODES or \
			value.get("phase") not in ["create", "active", "result"]:
		return false
	if value.phase == "create":
		return not value.has("own_team") and not value.has("team") and not value.has("result")
	for key in ["own_team", "team"]:
		if not value.get(key) is Array or value[key].is_empty() or value[key].size() > 3:
			return false
		for member: Variant in value[key]:
			if not member is Dictionary:
				return false
	if value.phase == "active":
		return not value.has("result")
	return value.get("result") in ["win", "loss", "draw"]
