extends RefCounted
## 邮箱待确认事务；成功后的存档快照与请求一起持久化，回执确认前禁止使用槽位。

const KEY := "pendingMailTransaction"
const VERSION := 1
const MAX_PRICE := 20000
const ACTIONS := ["mail-send", "mail-claim", "mail-delete"]
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")


static func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and \
		float(value) == floor(float(value)) and value >= minimum and value <= maximum


static func valid_gift(value: Variant) -> bool:
	if not value is Dictionary or not value.get("kind") is String:
		return false
	match value.kind:
		"money":
			return value.size() == 2 and _integer(value.get("amount"), 1, 999999999)
		"monster":
			return value.size() == 2 and value.get("monster") is Dictionary and \
				not value.monster.is_empty()
		"item":
			return value.size() == 3 and _integer(value.get("id"), 0, 22999) and \
				_integer(value.get("quantity"), 1, 65535)
	return false


static func valid(value: Variant) -> bool:
	if not value is Dictionary or value.get("version") != VERSION or \
			not MarketTransaction._hex(value.get("id"), 32) or \
			not MarketTransaction._hex(value.get("service_id"), 32) or \
			not value.get("username") is String or value.username.is_empty() or \
			value.username.length() > 24 or value.get("action") not in ACTIONS or \
			not value.get("body_json") is String or not value.get("success_progress") is Dictionary or \
			value.success_progress.has(KEY):
		return false
	var parser := JSON.new()
	if parser.parse(value.body_json) != OK or not parser.data is Dictionary:
		return false
	var body: Dictionary = parser.data
	if value.has("deferred_claim") and (value.action != "mail-claim" or \
			value.deferred_claim != true or value.has("gain_effects")):
		return false
	if value.has("gain_effects"):
		if value.action != "mail-claim" or not body.get("gift") is Dictionary or \
				body.gift.get("kind") != "money" or not valid_gift(body.gift) or \
				value.gain_effects != [RewardGrant.money_effect(int(body.gift.amount))]:
			return false
	if value.action == "mail-send":
		if body.has("present_day"):
			if body.size() != 3 or not body.present_day is String or \
					body.present_day.length() != 8 or body.present_day[4] != "-" or \
					not body.present_day.substr(0, 4).is_valid_int() or \
					not body.present_day.substr(5, 3).is_valid_int():
				return false
		elif body.has("price"):
			if body.size() != 3 or not _integer(body.price, 1, MAX_PRICE) or \
					not body.get("gift") is Dictionary or body.gift.get("kind") != "monster":
				return false
		elif body.size() != 2:
			return false
		return value.get("mail_id") == "" and \
			body.get("recipient_id") is String and IslandId.is_valid(body.recipient_id) and \
			valid_gift(body.get("gift"))
	if not MarketTransaction._hex(value.get("mail_id"), 16):
		return false
	if value.action == "mail-delete":
		return body.is_empty()
	if body.has("price"):
		return body.size() == 2 and _integer(body.price, 1, MAX_PRICE) and \
			valid_gift(body.get("gift")) and body.gift.kind == "monster"
	return body.size() == 1 and valid_gift(body.get("gift"))


static func receipt_matches(pending: Dictionary, status: int, receipt: Variant) -> bool:
	if not valid(pending) or not receipt is Dictionary or \
			receipt.get("transaction_id") != pending.id or \
			receipt.get("service_id") != pending.service_id or not receipt.get("result") is Dictionary:
		return false
	var result: Dictionary = receipt.result
	if status >= 400 and status < 500:
		return result.get("error") is String and not result.error.is_empty() and \
			result.get("message") is String
	var parser := JSON.new()
	if parser.parse(pending.body_json) != OK:
		return false
	var body: Dictionary = parser.data
	if pending.action == "mail-delete":
		return status == 200 and result.get("id") == pending.mail_id and result.get("deleted") == true
	var message: Variant = result.get("message")
	if not message is Dictionary or not MarketTransaction._hex(message.get("id"), 16) or \
			not message.get("from") is String or not IslandId.is_valid(message.from) or \
			not MarketTransaction._matches_json(body.gift, message.get("gift")) or \
			not _integer(message.get("price", 0), 0, MAX_PRICE) or \
			int(message.get("price", 0)) != int(body.get("price", 0)):
		return false
	if pending.action == "mail-send":
		return status == 201 and result.get("recipient_id") == body.recipient_id
	return status == 200 and message.id == pending.mail_id
