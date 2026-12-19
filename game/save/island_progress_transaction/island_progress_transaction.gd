extends RefCounted
## 校验未知岛积分上报所需的请求参数。

const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const MAX_POINTS := 99000


static func _hex(value: Variant) -> bool:
	return value is String and value.length() == 32 and value.to_lower() == value and \
		value.is_valid_hex_number(false)


static func valid(value: Variant) -> bool:
	return value is Dictionary and \
		_hex(value.get("id")) and _hex(value.get("service_id")) and \
		value.get("username") is String and IslandId.is_valid(value.username) and \
		value.get("island_id") is String and IslandId.is_valid(value.island_id) and \
		value.get("map") is int and value.map >= 97 and value.map <= 121
