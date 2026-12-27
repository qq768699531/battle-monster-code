extends "res://tests/unit/gut_case.gd"
## 经 act 和 resolve_action_step 观察命中结果，固定基础攻防及各档随机值。
const Battle = preload("res://game/battle/combat/battle.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")

var _catalog := Fixtures.battle_catalog()
var _roll := 99
var _variance := 0
var _factors := []
var _three := []
var _percent_rolls := []
var _events := []


func _random(limit: int) -> int:
	if limit == 100:
		return _roll if _percent_rolls.is_empty() else _percent_rolls.pop_front()
	if limit == 3:
		return _variance if _three.is_empty() else _three.pop_front()
	if limit == 2 and not _factors.is_empty():
		return _factors.pop_front()
	return 0


func _setup(attack := 100, defense := 0) -> Battle:
	var balls := []
	for species in [93, 99, 13, 49, 62, 86]:
		var ball := Battle.make_ball(_catalog, [species, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		ball.passives.fill(0)
		ball.attribute = 0
		ball.kind = 0
		ball.max_hp = 500
		ball.hp = 500
		for index in 4:
			ball.stats[index] = attack if index % 2 == 0 else defense
		balls.append(ball)
	var battle := Battle.new(balls.slice(0, 3), balls.slice(3), _random)
	battle.actor = 3
	battle.balls[3].species = 1
	_roll = 99
	_variance = 0
	_factors = []
	_three = []
	_percent_rolls = []
	_events = []
	battle.passive_activated.connect(func(owner: int, effect: int): _events.append([owner, effect]))
	return battle


func _hit(battle: Battle, action := "attack", percent := 100, first := true) -> Dictionary:
	var hit := {"percent": percent, "all": false, "behind": false, "sound": 129}
	if first:
		assert_true(battle.act(action, 0, {}, {}, true, [hit]).ok)
	return battle.resolve_action_step({"pending_hits": [hit], "sounds": []})[0]


func _slot(ball: Dictionary, code: int, strength := 1, count := 1) -> void:
	# 抢先行动跳过 Battle_Delay_Proc，保证计算时的槽强度恰好等于用例输入。
	ball.priority = 100
	ball.designated_target = 0
	ball.statuses[code] = {"remaining": strength, "stacks": count}


## Param_def1ACTIVE、Param_def2ACTIVE：原版立即数按小端拆分，强度为下标。
func test_native_defense_tables() -> void:
	for action in ["attack", "skill"]:
		for sample in [[18, 130, 160, 200], [19, 130, 160, 200], [20, 130, 160, 200],
				[24, 90, 80, 70], [25, 80, 70, 60], [26, 70, 60, 50]]:
			for strength in [1, 2, 3]:
				var battle := _setup(300, 100)
				_slot(battle.balls[0], sample[0], strength)
				assert_eq(_hit(battle, action).damage, 300 - sample[strength],
					"%s 槽 %d 强度 %d" % [action, sample[0], strength])


func test_native_defense_stacking() -> void:
	for action in ["attack", "skill"]:
		for sample in [[[9], 50], [[10], 40], [[11], 30], [[9, 10, 11], 0], [[30, 31, 32, 33], 20]]:
			var battle := _setup(300, 100)
			for code in sample[0]:
				_slot(battle.balls[0], code)
			assert_eq(_hit(battle, action).damage, 300 - sample[1])


func test_native_freeze_pool() -> void:
	for code in [2, 3, 4, 5]:
		var battle := _setup(101)
		_slot(battle.balls[0], code)
		assert_eq(_hit(battle).damage, [151, 202, 252, 303][code - 2])
		assert_true(battle.balls[0].statuses.is_empty())
	var mixed := _setup()
	for code in [2, 4, 9, 10, 11]:
		_slot(mixed.balls[0], code, 1, 2 if code == 2 else 1)
	assert_eq(_hit(mixed).damage, 350)
	assert_true(mixed.balls[0].statuses.is_empty())
	var zero := _setup(100, 100)
	_slot(zero.balls[0], 33)
	_slot(zero.balls[0], 2)
	assert_eq(_hit(zero).damage, 0)
	assert_eq(zero.balls[0].statuses.keys(), [2])


func test_native_attack_rounding() -> void:
	for action in ["attack", "skill"]:
		var battle := _setup(101)
		_variance = 1
		battle.balls[3].percentages.fill(1)
		assert_eq(_hit(battle, action).damage, 104)


func test_native_attribute_ring() -> void:
	for attacker in 6:
		for offset in 6:
			var battle := _setup()
			battle.balls[3].attribute = attacker
			battle.balls[0].attribute = (attacker + offset) % 6
			assert_eq(_hit(battle).strength, [0, 1, 0, 0, 0, -1][offset])


func test_native_critical_damage_split() -> void:
	var battle := _setup(101)
	_roll = 0
	assert_eq(_hit(battle, "attack", 50).damage, 75)
	_roll = 99
	assert_eq(_hit(battle, "attack", 100, false).damage, 51)
	assert_eq(battle.balls[0].hp, 374)
	battle = _setup(109)
	_roll = 0
	assert_eq(_hit(battle, "skill").damage, 130)
	assert_eq(battle.balls[0].hp, 370)
	assert_eq(_hit(battle, "skill", 100, false).damage, 0)


func test_native_attack_modifiers() -> void:
	for count in [1, 2]:
		var battle := _setup()
		_slot(battle.balls[3], 12, 1, count)
		_factors = [0, 1]
		assert_eq(_hit(battle).damage, 200 if count == 1 else 600)
		battle = _setup()
		_slot(battle.balls[3], 23, 3, count)
		assert_eq(_hit(battle).damage, 20 if count == 1 else 0)
	for code in [14, 15, 16, 17]:
		var battle := _setup()
		_slot(battle.balls[3], code)
		assert_eq(_hit(battle, "skill").damage, [200, 250, 300, 350][code - 14])
	var mixed := _setup()
	_slot(mixed.balls[3], 12)
	_slot(mixed.balls[3], 13)
	_factors = [1]
	_three = [0, 2]
	assert_eq(_hit(mixed).damage, 1200)
	mixed = _setup()
	_slot(mixed.balls[3], 14, 1, 2)
	_slot(mixed.balls[3], 17)
	_slot(mixed.balls[3], 22, 3)
	assert_eq(_hit(mixed, "skill").damage, 490)
	for strength in [3, -3, 0]:
		var battle := _setup()
		_slot(battle.balls[3], 21, strength)
		assert_eq(_hit(battle, "skill").damage, 100 if strength == 0 else 50)


func test_native_class_passives() -> void:
	for action in ["attack", "skill"]:
		var offset := 0 if action == "attack" else 4
		for kind in [0, 1]:
			var battle := _setup()
			battle.balls[0].kind = kind
			battle.balls[3].passives[offset] = 8
			battle.balls[3].passives[offset + 1] = 13
			assert_eq(_hit(battle, action).damage, [108, 113][kind])
			assert_eq(_events, [[3, offset + kind]])
			battle = _setup(200, 100)
			battle.balls[3].kind = kind
			battle.balls[0].passives[offset + 12] = 8
			battle.balls[0].passives[offset + 13] = 13
			assert_eq(_hit(battle, action).damage, [92, 87][kind])
			assert_eq(_events, [[0, offset + 12 + kind]])


func test_native_low_hp_passives() -> void:
	for action in ["attack", "skill"]:
		var offset := 0 if action == "attack" else 4
		for hp in [29, 30]:
			var battle := _setup()
			battle.balls[3].max_hp = 103
			battle.balls[3].hp = hp
			battle.balls[3].passives[offset + 2] = 15
			assert_eq(_hit(battle, action).damage, 115 if hp == 29 else 100)
			for attribute in [5, 0]:
				battle = _setup(200, 100)
				battle.balls[0].attribute = attribute
				battle.balls[0].max_hp = 100
				battle.balls[0].hp = hp
				battle.balls[0].passives[offset + 14] = 7
				battle.balls[0].passives[offset + 15] = 12
				var damage := 100 - (7 if attribute == 5 else 0) - (12 if hp == 29 else 0)
				if action == "skill" and attribute == 5:
					damage -= damage * 60 / 100
				assert_eq(_hit(battle, action).damage, damage)


func test_native_critical_boundaries() -> void:
	for action in ["attack", "skill"]:
		for sample in [[-9, 1], [-8, 5], [-3, 5], [5, 20], [6, 30],
				[-8, 22, 0, 29], [-8, 24, 1, 29], [-8, 12, 0, 30], [-8, 14, 1, 30]]:
			for roll in [sample[1] - 1, sample[1]]:
				var battle := _setup()
				battle.balls[3].level += sample[0]
				if sample.size() == 4:
					battle.balls[0].kind = sample[2]
					battle.balls[3].hp = sample[3]
					battle.balls[3].max_hp = 100
					battle.balls[3].passives[8] = 7
					battle.balls[3].passives[9] = 9
					battle.balls[3].passives[11] = 10
				_roll = roll
				assert_eq(_hit(battle, action).critical, roll < sample[1])


func test_native_inflicted_passive_order() -> void:
	for damage in [99, 100, 101]:
		var battle := _setup(damage)
		battle.balls[0].hp = 100
		battle.balls[3].passives[25] = 100
		_hit(battle)
		assert_eq(_events, [[3, 25]] if damage == 99 else [])
	var battle := _setup()
	for code in [25, 26, 27]:
		battle.balls[3].passives[code] = 100
	_hit(battle)
	assert_eq(_events, [[3, 25]])


func _cast(battle: Battle, code: int, percent := 100) -> Array:
	var hit := {"percent": percent, "all": false, "behind": false, "sound": 129, "skill_code": code}
	assert_true(battle.act("skill", 0, {}, {}, true, [hit]).ok)
	var sounds := []
	var hits := battle.resolve_content_hit(hit, 0, sounds)
	if code in [34, 50, 255]:
		assert_true(sounds.is_empty())
	else:
		assert_eq(sounds, [129])
	return hits


func test_native_skill_slot_strength() -> void:
	for code in [12, 13, 14, 15, 16, 17, 18, 19, 20, 33]:
		var battle := _setup()
		_cast(battle, code)
		var target: Dictionary = battle.balls[0]
		assert_eq(target.hp, 500)
		assert_eq(target.statuses.get(code, {}).get("remaining", 0), 3 if code in [18, 19, 20] else 1)
		assert_eq(target.statuses.get(code, {}).get("stacks", 0), 1)


func test_control_expires_after_own_skips_without_ticking_poison() -> void:
	# Param_dmg2SKILL 相性有利写 3，否则写 -3。Battle_Character_init 跳过受控者，
	# 直到重新选到能行动的对象才进入 Battle_Poison_init。
	for attribute in [0, 1, 5]:
		var battle := _setup()
		var target: Dictionary = battle.balls[0]
		target.attribute = attribute
		_cast(battle, 9)
		battle.finish_deferred_action()
		target.statuses[27] = {"remaining": -2, "stacks": 1, "value": 100}
		for ball: Dictionary in battle.balls:
			ball.speed = 0
		battle.balls[3].speed = 100
		var turns := 3 if attribute == 1 else 2
		target.speed = 200 * turns + 1
		battle.select_actor()
		assert_eq([battle.actor, target.speed, target.statuses.keys()], [3, 1, [27]])
		battle.balls[3].speed = 0
		battle.select_actor()
		assert_eq([battle.actor, battle.settle_poison(battle.actor).damage, target.statuses.is_empty()],
			[0, 30, true])


func test_native_skill_rejection() -> void:
	for code in [34, 50, 255]:
		var battle := _setup()
		_cast(battle, code)
		assert_eq(battle.balls[0].hp, 500)
		assert_true(battle.balls[0].statuses.is_empty())


func test_native_cleanse_and_flip() -> void:
	var battle := _setup()
	for code in range(1, 34):
		_slot(battle.balls[0], code)
	_cast(battle, 35)
	assert_eq(battle.balls[0].statuses.keys(), [12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 30, 31, 32, 33])
	for direction in [0, 1]:
		battle = _setup()
		battle.balls[0].direction = direction
		_cast(battle, 49, -50)
		assert_eq(battle.balls[0].direction, 1 - direction)
		assert_eq(battle.balls[0].hp, 450)


func test_native_skill_reflection() -> void:
	for sample in [[7, 53], [8, 54], [9, 50], [10, 50], [11, 50], [27, 48], [28, 48], [29, 48]]:
		for roll in [29, 30]:
			var battle := _setup()
			battle.balls[0].passives[sample[1]] = 30
			_roll = roll
			var hits := _cast(battle, sample[0])
			assert_eq(hits[0].target, 3 if roll == 29 else 0)
			assert_eq(_events, [[0, sample[1]]] if roll == 29 else [])
			assert_true(battle.balls[hits[0].target].statuses.has(sample[0]))


func test_native_slow_uses_maximum_speed() -> void:
	for code in [38, 39, 40]:
		for roll in [29, 30]:
			var battle := _setup()
			for slot in [0, 3]:
				battle.balls[slot].stats[5] = 403
				battle.balls[slot].speed = 350
			battle.balls[3].priority = 100
			battle.balls[3].designated_target = 0
			battle.balls[0].passives[49] = 30
			_roll = roll
			var hits := _cast(battle, code)
			var target := 3 if roll == 29 else 0
			assert_eq(hits[0].target, target)
			assert_eq(_events, [[0, 49]] if roll == 29 else [])
			assert_eq(battle.balls[target].speed, [230, 149, 68][code - 38])
			assert_eq(battle.balls[3 - target].speed, 350)


func test_native_special_mode_death() -> void:
	for mode in range(4, 10):
		var battle := _setup(1)
		battle.kind = mode
		battle.balls[0].hp = 1
		battle.balls[0].feel = 100
		_hit(battle)
		assert_eq([battle.balls[0].hp, battle.balls[0].feel], [0, 100])


func test_physical_passives_settle_both_sides_on_the_same_hit() -> void:
	# Param_dmg1SKILL 先结算目标，再结算攻击方。每段按剩余量取份额。
	var hit := {"percent": 40, "all": false, "behind": false}
	var observed := []
	for effect in [30, 55, 47]:
		var battle := _setup()
		var source: Dictionary = battle.balls[3]
		var target: Dictionary = battle.balls[0]
		source.hp = 200
		target.hp = 200
		_roll = 25
		if effect == 47:
			source.passives[37] = 30
			target.passives[47] = 60
		else:
			source.passives[30] = 40
			if effect == 55:
				target.passives[55] = 60
		assert_true(battle.act("attack", 0, {}, {}, true, [hit]).ok)
		var changes := []
		for percent in [40, 100]:
			var segment := hit.duplicate()
			segment.percent = percent
			for entry: Dictionary in battle.resolve_content_hit(segment, 0, []):
				if entry.damage != 0:
					changes.append([entry.target, entry.damage])
		observed.append([source.hp, target.hp, changes])
	assert_eq(observed, [
		[300, 100, [[0, 40], [3, -40], [0, 60], [3, -60]]],
		[100, 300, [[0, -40], [3, 40], [0, -60], [3, 60]]],
		[0, 200, [[3, 200], [3, 300]]],
	], "刃刀者、吸血反射、即死反射要同时更新 HP 和战斗飘字")


func test_unspent_physical_drain_expires_before_next_action() -> void:
	var battle := _setup()
	battle.balls[3].hp = 200
	battle.balls[3].passives[30] = 40
	_roll = 25
	_hit(battle, "attack", 40)
	battle.finish_deferred_action()
	assert_eq(battle.balls[3].hp, 240)
	battle.actor = 0
	var hit := {"percent": 100, "all": false, "behind": false}
	assert_true(battle.act("attack", 3, {}, {}, true, [hit]).ok)
	battle.resolve_content_hit(hit, 3, [])
	assert_eq(battle.balls[3].hp, 140, "上次未命中的 60 点吸血不能在挨打时补发")


func test_elemental_absorption_heals_on_matching_skill_hit() -> void:
	# Param_dmg2BASIC：被动值同时决定发动概率和按伤害折算的治疗比例。
	for attribute in 6:
		var outcomes := []
		for sample in [[39, 200], [40, 200], [39, 490]]:
			var battle := _setup()
			battle.balls[3].attribute = attribute
			var target: Dictionary = battle.balls[0]
			target.attribute = attribute
			target.hp = sample[1]
			target.passives[40 + attribute] = 40
			_roll = sample[0]
			var hit := _hit(battle, "skill")
			outcomes.append([target.hp, hit.damage, _events])
		var activated := [[0, 40 + attribute]]
		assert_eq(outcomes, [[240, -40, activated], [100, 100, []], [500, -10, activated]],
			"属性 %d 应免伤并按实际回血量显示" % attribute)


func test_native_heal_limit() -> void:
	var battle := _setup(0)
	battle.balls[0].max_hp = 100
	battle.balls[0].hp = 99
	battle.balls[0].feel = 100
	battle.balls[0].drain = 5
	_hit(battle)
	assert_eq([battle.balls[0].hp, battle.balls[0].feel], [100, 100])


func test_native_physical_direction() -> void:
	for sample in [[0, true, 1], [1, true, 0], [1, false, 1]]:
		var battle := _setup()
		battle.balls[0].direction = sample[0]
		var hit := {"percent": 100, "all": false, "behind": false, "skill_code": 49 if sample[1] else 0}
		assert_true(battle.act("attack", 0, {}, {}, true, [hit]).ok)
		battle.resolve_content_hit(hit, 0, [])
		assert_eq([battle.balls[0].direction, battle.balls[0].hp], [sample[2], 400])


func test_native_passive_revival() -> void:
	var battle := _setup()
	var ball: Dictionary = battle.balls[3]
	ball.max_hp = 103
	ball.max_sp = 100
	ball.stats[5] = 100
	ball.hp = 0
	ball.sp = 1
	ball.speed = 5
	ball.ai_target_group = 1
	ball.passives[58] = 30
	assert_eq(battle.revive_by_passive(), [3])
	assert_eq([ball.hp, ball.sp, ball.speed, ball.ai_target_group], [30, 100, 5, 0])


func test_extra_commands_during_defence_are_ignored_without_an_error() -> void:
	var battle := _setup()
	battle.balls[3].speed = 450
	battle.balls[4].hp = 1
	assert_true(battle.act("guard", 0, {}, {}, true).ok)
	var item := {"id": 1000, "detail_slots": [0, 0, 0, 0, 0, 0, 0, 0, 30, 0]}
	var ignored := battle.use_item(item, 4)
	battle.act("guard", 0)
	assert_true(ignored.is_empty(), "防御期间的用药指令不产生道具结果或错误提示")
	battle.finish_deferred_action()
	assert_eq([battle.turns, battle.balls[3].speed, battle.balls[4].hp], [1, 250, 1])


func test_native_item_delay() -> void:
	var item := {"id": 1000, "detail_slots": [0, 0, 0, 0, 0, 0, 0, 0, 30, 0, 0, 0, 0, 0]}
	for wait in [0, 2]:
		var battle := _setup()
		for ball: Dictionary in battle.balls:
			ball.speed = 0
		var user: Dictionary = battle.balls[3]
		user.speed = 250
		user.ai_target_group = wait
		user.sp = 3
		battle.balls[4].speed = 150
		battle.balls[4].ai_target_group = 2
		var full := battle.use_item(item, 4)
		assert_eq([full.consumed, battle.turns, battle.actor, user.speed, Battle.skill_wait_turns(user)],
			[false, 0, 3, 250, wait], "满血时保留行动和技能间隔")
		battle.balls[4].hp = 1
		var healed := battle.use_item(item, 4)
		assert_eq([healed.consumed, battle.turns, battle.actor, user.speed],
			[true, 1, 4, 50], "用药占一次行动，重新按速度选人")
		assert_eq([user.sp, Battle.skill_wait_turns(user), Battle.skill_available(user),
				Battle.skill_wait_turns(battle.balls[4])],
			[3, 0 if wait == 0 else 1, wait == 0, 2], "只推进使用者已有的技能间隔")


func test_native_item_revival() -> void:
	var battle := _setup()
	var ball: Dictionary = battle.balls[4]
	ball.max_hp = 100
	ball.max_sp = 100
	ball.stats[5] = 100
	ball.hp = 0
	ball.sp = 1
	ball.speed = 1
	ball.ai_target_group = 1
	var item := {"id": 1017, "detail_slots": [0, 0, 0, 0, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0]}
	assert_true(battle.use_item(item, 4).consumed)
	assert_eq([ball.hp, ball.sp, ball.speed, ball.ai_target_group], [10, 1, 1, 0])


func test_critical_notice_precedes_physical_status() -> void:
	var battle := _setup()
	battle.balls[3].passives[60] = 15
	battle.balls[3].passives[26] = 30
	var hit := {"percent": 100, "all": false, "behind": false}
	assert_true(battle.act("attack", 0, {}, {}, true, [hit]).ok)
	# 普攻暴击，跳过投毒，命中限制者，后续状态判定不暴击。
	_percent_rolls = [5, 99, 10, 99, 99, 99]
	var result := battle.resolve_content_hit(hit, 0, [])
	assert_eq([result[0].damage, _events], [165, [[3, 60], [3, 26]]])


func test_native_inflicted_passive_fallthrough() -> void:
	var battle := _setup()
	battle.balls[3].passives[25] = 20
	battle.balls[3].passives[26] = 30
	battle.balls[0].passives[49] = 100
	var hit := {"percent": 100, "all": false, "behind": false}
	assert_true(battle.act("attack", 0, {}, {}, true, [hit]).ok)
	# 暴击落空，25 的等值落空，26 命中，随后 49 必反制。
	_percent_rolls = [99, 20, 29, 0]
	battle.resolve_content_hit(hit, 0, [])
	assert_eq(_events, [[3, 26], [0, 49]])


func test_native_missing_participant_at_hit() -> void:
	for removed in [0, 3]:
		var battle := _setup()
		var hit := {"percent": 100, "all": false, "behind": false}
		assert_true(battle.act("attack", 0, {}, {}, true, [hit]).ok)
		var target: Dictionary = battle.balls[0]
		battle.balls[removed] = {}
		assert_true(battle.resolve_content_hit(hit, 0, []).is_empty())
		assert_eq(target.hp, 500)


func test_native_invalid_physical_codes() -> void:
	for code in [1, 48]:
		var battle := _setup()
		var hit := {"percent": 100, "all": false, "behind": false, "skill_code": code, "sound": 129}
		assert_true(battle.act("attack", 0, {}, {}, true, [hit]).ok)
		var sounds := []
		assert_true(battle.resolve_content_hit(hit, 0, sounds).is_empty())
		assert_true(sounds.is_empty())
		assert_eq(battle.balls[0].hp, 500)


func test_multihit_poison_uses_full_power_after_partial_damage() -> void:
	# Battle_Monster_0131_procCurr 先消费 50%，再消费余量的 100% 并触发被动 25。
	for frozen in [false, true]:
		var battle := _setup()
		battle.balls[3].species = 131
		battle.balls[3].passives[25] = 100
		var target: Dictionary = battle.balls[0]
		if frozen:
			target.statuses[2] = {"remaining": 3, "stacks": 1}
		_hit(battle, "attack", 50)
		assert_false(target.statuses.has(27))
		_hit(battle, "attack", 100, false)
		assert_eq([target.statuses[27].value, target.hp], [150, 275] if frozen else [100, 350])


func test_native_strongest_poison_value() -> void:
	for power in [39, 41]:
		var battle := _setup(power)
		var target: Dictionary = battle.balls[0]
		target.statuses[27] = {"remaining": 3, "stacks": 1, "value": 40}
		_cast(battle, 27)
		assert_eq(target.statuses[27].stacks, 2)
		assert_eq(target.statuses[27].value, 40 if power == 39 else 41)
	# 技能相克加 40%，29 + floor(29 × 40%) = 40，施毒帧立即结算一次。
	var fresh := _setup(29)
	fresh.balls[0].attribute = 1
	var target: Dictionary = fresh.balls[0]
	_cast(fresh, 27)
	assert_eq(target.statuses[27].stacks, 1)
	assert_eq(target.statuses[27].remaining, 2)
	assert_eq(target.statuses[27].value, 40)


func test_native_unwritten_counter() -> void:
	# Param_atk1PASSIVE、Param_atk2PASSIVE 的计数字节在正常战斗中始终为零。
	for action in ["attack", "skill"]:
		var battle := _setup()
		battle.balls[3].passives[3 if action == "attack" else 7] = 12
		assert_eq(_hit(battle, action).damage, 100)


## 使用物种的实际技能码和目标阵营，固定同级、同属性、100 攻击、0 防御、无暴击。
func test_buff_before_delay() -> void:
	var damage := []
	for sample in [[32, 12], [40, 13], [89, 14], [97, 15], [101, 16], [108, 17]]:
		var battle := _setup()
		battle.actor = 4
		battle.balls[4].species = sample[0]
		var buff := {"percent": 100, "all": false, "behind": false, "skill_code": sample[1]}
		assert_true(battle.act("skill", 3, {}, {}, true, [buff]).ok)
		battle.resolve_content_hit(buff, 3, [])
		battle.finish_deferred_action()
		assert_true(battle.balls[3].statuses.has(sample[1]))
		battle.actor = 3
		var action := "attack" if int(sample[1]) < 14 else "skill"
		damage.append(_hit(battle, action).damage)
		assert_false(battle.balls[3].statuses.has(sample[1]))
	assert_eq(damage, [200, 200, 200, 250, 300, 350], "受益者先按增益计算伤害，再消耗一次增益")


func test_debuff_before_delay() -> void:
	var damage := []
	for sample in [[24, 21], [28, 22], [35, 23], [73, 30], [77, 31], [84, 32]]:
		var battle := _setup()
		battle.actor = 0
		battle.balls[0].species = sample[0]
		var debuff := {"percent": 100, "all": false, "behind": false, "skill_code": sample[1]}
		assert_true(battle.act("skill", 3, {}, {}, true, [debuff]).ok)
		battle.resolve_content_hit(debuff, 3, [])
		battle.finish_deferred_action()
		assert_eq(battle.balls[3].statuses[sample[1]].remaining, -3)
		var pair := []
		for turn in 2:
			battle.actor = 3
			pair.append(_hit(battle).damage)
			battle.finish_deferred_action()
		damage.append(pair)
	assert_eq(damage, [[50, 70], [40, 60], [20, 40], [130, 130], [130, 130], [130, 130]],
		"同属性施加的 -3 和 -2 档应各影响一次攻击")


func test_rejected_skill_does_not_advance_status() -> void:
	var observations := []
	for reason in ["seal", "sp", "wait", "target"]:
		var battle := _setup()
		var caster: Dictionary = battle.balls[3]
		caster.statuses[14] = {"remaining": 1, "stacks": 1}
		if reason == "seal":
			caster.statuses[7] = {"remaining": 1, "stacks": 1}
		if reason == "sp":
			caster.sp = 0
		if reason == "wait":
			caster.ai_target_group = 1
		var before: Dictionary = caster.statuses.duplicate(true)
		var sp := int(caster.sp)
		var hit := {"percent": 100, "all": false, "behind": false, "skill_code": 0}
		var result := battle.act("skill", 4 if reason == "target" else 0, {}, {}, true, [hit])
		observations.append([result.ok, caster.statuses == before, sp == caster.sp])
	var rejected := [false, true, true]
	assert_eq(observations, [rejected, rejected, rejected, rejected], "施放失败不能消耗状态或 SP")


func test_return_clears_statuses_before_revival() -> void:
	var battle := _setup()
	var victim: Dictionary = battle.balls[0]
	victim.hp = 50
	victim.passives[58] = 50
	for code in [7, 14, 24, 27, 30]:
		victim.statuses[code] = {"remaining": 1, "stacks": 1, "value": 100}
	battle.balls[1].statuses[7] = {"remaining": 1, "stacks": 1}
	_hit(battle)
	battle.finish_deferred_action()
	assert_eq(battle.revive_by_passive(), [0])
	assert_eq([victim.hp, victim.statuses.keys(), battle.balls[1].statuses.keys()],
		[250, [], [7]], "回位只清掉阵亡者身上的主动状态，复活不继承封印、变身、中毒等")
	battle.actor = 3
	victim.hp = 50
	victim.statuses[7] = {"remaining": 1, "stacks": 1}
	_hit(battle)
	battle.finish_deferred_action()
	assert_eq(battle.revive_by_passive(), [])
	assert_eq(victim.statuses, {}, "第二次阵亡也要清理，复活次数只限制复活本身")
