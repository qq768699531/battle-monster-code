extends RefCounted

## 战斗运行字段与存档字段不能共用同一字典：前者包含状态槽和派生属性，后者会被保存。
## 心情等持久字段保存在原记录；HP／SP 属于战斗副本，由战斗结束流程决定是否写回。

const RECORD_KEY := "_member_record"
const FIELDS := {"feel": "feel", "food": "food", "brain_current": "brainCurrent"}


static func bind(ball: Dictionary, member: Dictionary) -> void:
	for key: String in FIELDS:
		var record_key: String = FIELDS[key]
		if not member.has(record_key) or member[record_key] == null:
			member[record_key] = ball[key]
		ball.erase(key)
	ball[RECORD_KEY] = member
	member["passiveSlots"] = ball["passive_slots"]


static func value(ball: Dictionary, key: String, default: Variant = null) -> Variant:
	if ball.has(RECORD_KEY) and FIELDS.has(key):
		var member: Dictionary = ball[RECORD_KEY]
		return member.get(FIELDS[key], default)
	return ball.get(key, default)


static func set_value(ball: Dictionary, key: String, value: Variant) -> void:
	if ball.has(RECORD_KEY) and FIELDS.has(key):
		var member: Dictionary = ball[RECORD_KEY]
		member[FIELDS[key]] = value
	else:
		ball[key] = value


static func snapshot(ball: Dictionary) -> Dictionary:
	var shown := ball.duplicate(true)
	if ball.has(RECORD_KEY):
		shown.erase(RECORD_KEY)
		for key: String in FIELDS:
			shown[key] = value(ball, key)
	return shown
