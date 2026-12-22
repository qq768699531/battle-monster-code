extends RefCounted
## 将本机服务的出战记录构造成独立战斗。原生 `Game_Online_Battle_init` 从服务器
## 还原最多三名对手；`Game_Ready_Battle_mRun` 对联网双方调用 `Param_ballFULL(1)`。
## 服务记录不是原版网络包；先检查资源与字段，禁止用缺失数据生成替代个体。

const Battle = preload("res://game/battle/combat/battle.gd")
const Passives = preload("res://game/battle/combat/passives/passives.gd")
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const PARTY_SIZE := 3


static func create(catalog: GameplayData, progress: Dictionary, opponent: Variant,
		kind: Battle.Kind, random: Callable = Callable()) -> Dictionary:
	if catalog == null:
		return {"ok": false, "error": "缺少战斗数值资源。"}
	if kind not in [Battle.Kind.QUICK, Battle.Kind.RANKED, Battle.Kind.FRIENDLY,
			Battle.Kind.CHALLENGE, Battle.Kind.REMATCH]:
		return {"ok": false, "error": "联网战斗类型无效。"}
	opponent = Story.normalize_integer_types(opponent)
	var order: Variant = progress.get("partyOrder", [])
	var members: Variant = progress.get("monsters")
	var parameter: Variant = progress.get("parameter")
	if not parameter is Dictionary or not parameter.get("level") is int or \
			parameter.level < 0 or parameter.level > 99:
		return {"ok": false, "error": "主角等级无效。"}
	if not members is Array or not order is Array or order.is_empty() or order.size() > PARTY_SIZE:
		return {"ok": false, "error": "出战队伍为空或无效。"}
	if not opponent is Array or opponent.is_empty() or opponent.size() > PARTY_SIZE:
		return {"ok": false, "error": "对手出战队伍为空或无效。"}
	var seen := {}
	var party_records: Array = []
	for index: Variant in order:
		if not index is int or index < 0 or index >= members.size() or seen.has(index):
			return {"ok": false, "error": "出战队伍的存档下标无效。"}
		seen[index] = true
		party_records.append(members[index])
	var party := _build_side(catalog, party_records, parameter)
	if not party.ok:
		return party
	var enemies := _build_side(catalog, opponent)
	if not enemies.ok:
		return enemies
	var model := Battle.new(enemies.balls, party.balls, random)
	model.kind = kind
	if not model.unavailable.is_empty():
		return {"ok": false, "error": model.unavailable}
	model.catalog = catalog
	model.hero_level = parameter.level
	return {"ok": true, "battle": model}


static func _build_side(catalog: GameplayData, records: Array, parameter: Dictionary = {}) -> Dictionary:
	var balls: Array = []
	var temporary_progress := {"monsters": records, "parameter": parameter}
	for index in records.size():
		var member: Variant = records[index]
		if not Story.valid_monster(member) or int(member.level) == 0:
			return {"ok": false, "error": "出战精灵记录无效。"}
		for field: Array in [["feel", ItemEffect.FEEL_MAX], ["food", ItemEffect.FOOD_MAX]]:
			if member.has(field[0]) and (not member[field[0]] is int or \
					member[field[0]] < 0 or member[field[0]] > field[1]):
				return {"ok": false, "error": "出战精灵的状态无效。"}
		var slots: Variant = member.get("passiveSlots", [])
		if not slots is Array or (not slots.is_empty() and slots.size() != ItemEffect.PASSIVE_SLOT_COUNT):
			return {"ok": false, "error": "出战精灵的被动槽无效。"}
		var slot_error := _passive_slots_error(catalog, slots)
		if not slot_error.is_empty():
			return {"ok": false, "error": slot_error}
		if parameter.is_empty():
			var level: Variant = member.get("battleMastery", 1)
			if not level is int or level < 1 or level > 99:
				return {"ok": false, "error": "对手流派等级无效。"}
			# 每只精灵只会读取自己的属性格，不能复用上一个成员或本方的流派。
			temporary_progress.parameter = {"development": {"growth": [level, level, level, level, level, level]}}
		var details := MenuModel.native_member_details(temporary_progress, catalog, index)
		var ball: Variant = details.get("ball")
		if not ball is Dictionary:
			return {"ok": false, "error": str(details.get("unavailable", details.get("error", "精灵数据无效。")))}
		ball.hp = int(ball.max_hp)
		ball.sp = int(ball.max_sp)
		ball.feel = int(member.get("feel", 0))
		ball.food = int(member.get("food", ItemEffect.FOOD_MAX))
		balls.append(ball)
	while balls.size() < PARTY_SIZE:
		balls.append({})
	return {"ok": true, "balls": balls}


static func _passive_slots_error(catalog: GameplayData, slots: Array) -> String:
	for slot: Variant in slots:
		if not slot is Array or slot.size() != 2 or not slot[0] is int or \
				not slot[1] is int or slot[0] < 0 or slot[1] < 0:
			return "出战精灵的被动槽无效。"
		if slot[1] > 0:
			var passive: PassiveDefinition = catalog.passive(slot[0])
			if passive == null or passive.effect < 0 or passive.effect >= Passives.PASSIVE_EFFECT_COUNT:
				return "出战精灵的被动资源无效。"
	return ""
