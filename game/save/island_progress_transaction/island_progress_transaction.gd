extends RefCounted
## 战斗奖励的持久化意图；同一 id 的请求可安全重发，只有确认回执后才能清除。

const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const KEY := "pendingIslandProgressTransaction"
const VERSION := 1
const MAX_POINTS := 99000


static func _hex(value: Variant) -> bool:
	return value is String and value.length() == 32 and value.to_lower() == value and \
		value.is_valid_hex_number(false)


static func valid(value: Variant) -> bool:
	return value is Dictionary and value.get("version") is int and value.version == VERSION and \
		_hex(value.get("id")) and _hex(value.get("service_id")) and \
		value.get("username") is String and IslandId.is_valid(value.username) and \
		value.get("island_id") is String and IslandId.is_valid(value.island_id) and \
		value.get("map") is int and value.map >= 97 and value.map <= 121


static func receipt_matches(pending: Dictionary, status: int, receipt: Variant) -> bool:
	if not valid(pending) or status != 200 or not receipt is Dictionary or \
			receipt.get("transaction_id") != pending.id or \
			receipt.get("service_id") != pending.service_id or not receipt.get("result") is Dictionary:
		return false
	var result: Dictionary = receipt.result
	var points: Variant = result.get("standard_points")
	var award: Variant = result.get("award")
	var expected_award := 7
	if pending.island_id == pending.username:
		expected_award = 5
	return result.get("island_id") == pending.island_id and result.get("map") == pending.map and \
		award == expected_award and \
		(points is int or points is float) and is_finite(float(points)) and \
		float(points) == float(int(points)) and points >= 0 and points <= MAX_POINTS
