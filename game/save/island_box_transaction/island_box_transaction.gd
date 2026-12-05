extends RefCounted
## 岛上宝箱的持久化意图与预计算奖励；等待回执时存档不可用于其他操作。

const KEY := "pendingIslandBoxTransaction"
const VERSION := 1
const FIRST_MAP := 97
const LAST_MAP := 121


static func _hex(value: Variant, length: int) -> bool:
	return value is String and value.length() == length and value.to_lower() == value and \
		value.is_valid_hex_number(false)


static func valid(value: Variant) -> bool:
	if not value is Dictionary or not value.get("version") is int or value.version != VERSION or \
			not _hex(value.get("id"), 32) or not _hex(value.get("service_id"), 32) or \
			not value.get("username") is String or value.username.is_empty() or \
			value.username.length() > 24 or not value.get("island_id") is String or \
			value.island_id.length() != 11 or not value.island_id.begins_with("01") or \
			not value.island_id.is_valid_int() or not value.get("map") is int or \
			value.map < FIRST_MAP or value.map > LAST_MAP or not value.get("day") is int or \
			value.day < 0 or not value.get("item") is Dictionary or \
			not value.item.get("id") is int or value.item.id < 0 or \
			not value.item.get("count") is int or value.item.count <= 0 or value.item.count > 65535 or \
			not value.get("added") is bool or not value.get("reward_progress") is Dictionary:
		return false
	if value.has("deferred_grant") and value.deferred_grant != true:
		return false
	return not value.reward_progress.has(KEY)


static func receipt_matches(pending: Dictionary, status: int, receipt: Variant) -> bool:
	if not valid(pending) or not receipt is Dictionary or \
			receipt.get("transaction_id") != pending.id or \
			receipt.get("service_id") != pending.service_id or not receipt.get("result") is Dictionary:
		return false
	var result: Dictionary = receipt.result
	if status >= 400 and status < 500:
		return result.get("error") is String and not result.error.is_empty() and \
			result.get("message") is String
	if status != 200 or result.get("island_id") != pending.island_id or \
			result.get("map") != pending.map or result.get("day") != pending.day:
		return false
	var boxes: Variant = result.get("boxes")
	return (boxes is int or boxes is float) and is_finite(float(boxes)) and \
		boxes >= 0 and boxes < (1 << 25) and float(boxes) == float(int(boxes)) and \
		(int(boxes) & (1 << (pending.map - FIRST_MAP))) != 0
