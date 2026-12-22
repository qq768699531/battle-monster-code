extends RefCounted
## 校验未知岛积分上报所需的请求参数。

const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const MAX_POINTS := 99000
## Battle_Win_SetResult@0x3322C:626–636，只有本次访问他人岛的状态 26 才加 7。
## 普通读档（Game_Continue_mRun 状态 13）和终章每胜加 5，与历史访问记录无关。
const LOCAL_AWARD := 5
const MAX_LOCAL_WINS := MAX_POINTS / LOCAL_AWARD


static func record_local_win(parameter: Dictionary) -> void:
	var points := int(parameter.get("standardProgressPoints", 0))
	if points >= MAX_POINTS:
		return
	parameter["standardProgressPoints"] = mini(MAX_POINTS, points + LOCAL_AWARD)
	parameter["islandLocalWins"] = int(parameter.get("islandLocalWins", 0)) + 1


static func _hex(value: Variant) -> bool:
	return value is String and value.length() == 32 and value.to_lower() == value and \
		value.is_valid_hex_number(false)


static func valid(value: Variant) -> bool:
	return value is Dictionary and \
		_hex(value.get("id")) and _hex(value.get("service_id")) and \
		value.get("username") is String and IslandId.is_valid(value.username) and \
		value.get("island_id") is String and IslandId.is_valid(value.island_id) and \
		value.get("map") is int and value.map >= 97 and value.map <= 121
