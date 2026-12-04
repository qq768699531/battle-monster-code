extends RefCounted
## 槽内待确认的市场操作；请求正文保留原始 JSON，以便重启后按同一事务重发。

const KEY := "pendingMarketTransaction"
const VERSION := 1
const ACTIONS := ["market-create", "market-buy", "market-cancel", "market-collect"]


static func _hex(value: Variant, length: int) -> bool:
	return value is String and value.length() == length and \
		value.to_lower() == value and value.is_valid_hex_number(false)


static func _matches_json(original: Variant, decoded: Variant) -> bool:
	if (original is int or original is float) and (decoded is int or decoded is float):
		return is_equal_approx(float(original), float(decoded))
	if original is Array and decoded is Array:
		if original.size() != decoded.size():
			return false
		for index in original.size():
			if not _matches_json(original[index], decoded[index]):
				return false
		return true
	if original is Dictionary and decoded is Dictionary:
		if original.size() != decoded.size():
			return false
		for key: Variant in original:
			if not (key is String or key is StringName) or not decoded.has(str(key)) or \
					not _matches_json(original[key], decoded[str(key)]):
				return false
		return true
	return original == decoded


static func valid(value: Variant) -> bool:
	if not value is Dictionary or not value.get("version") is int or value.version != VERSION or \
			not _hex(value.get("id"), 32) or not _hex(value.get("service_id"), 32) or \
			not value.get("username") is String or value.username.is_empty() or \
			value.username.length() > 24 or value.get("action") not in ACTIONS or \
			not value.get("body_json") is String:
		return false
	var action: String = value.action
	if action != "market-create":
		if not _hex(value.get("listing_id"), 16) or value.get("removed_index") != -1 or \
				value.get("removed_monster") != {}:
			return false
		if action != "market-buy":
			return value.body_json == ""
		var buy_parser := JSON.new()
		if buy_parser.parse(value.body_json) != OK or not buy_parser.data is Dictionary:
			return false
		var buy_price: Variant = buy_parser.data.get("expected_price")
		return (buy_price is int or buy_price is float) and is_finite(float(buy_price)) and \
			floor(float(buy_price)) == float(buy_price) and buy_price > 0 and buy_price <= 1000000
	if value.get("listing_id") != "" or not value.get("removed_index") is int or \
			value.removed_index < 0 or not value.get("removed_monster") is Dictionary or \
			value.removed_monster.is_empty():
		return false
	var parser := JSON.new()
	if parser.parse(value.body_json) != OK or not parser.data is Dictionary:
		return false
	var body: Dictionary = parser.data
	var price: Variant = body.get("price")
	return body.get("monster") is Dictionary and not body.monster.is_empty() and \
		_matches_json(value.removed_monster, body.monster) and \
		(price is int or price is float) and is_finite(float(price)) and \
		floor(float(price)) == float(price) and price > 0 and price <= 1000000
