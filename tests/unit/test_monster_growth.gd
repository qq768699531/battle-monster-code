extends "res://tests/unit/gut_case.gd"

const Growth = preload("res://game/growth/monster_growth/monster_growth.gd")
const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")
const QuestReward = preload("res://game/field/quests/quest_reward/quest_reward.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")


## Battle_Win_SetResult:145–165,275–280。物种49的属性与首选不同，
## 10级我方队员面对15、10、6级敌人时分别获得1、2、3点心情。
func _victory(feel: int, enemy_level: int) -> Dictionary:
	var catalog := Fixtures.battle_catalog()
	var progress := Story.initial_progress(0, 0)
	progress.parameter.preferredMastery = 0
	progress.monsters = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 1, "feel": feel, "food": 100}]
	progress.partyOrder = [0]
	var enemy := Battle.make_ball(catalog, [49, enemy_level, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var member := Battle.make_ball(catalog, [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var battle := Battle.new([enemy, {}, {}], [member, {}, {}])
	battle.balls[0].hp = 0
	battle.select_actor()
	var quiet := func(limit: int) -> int: return limit - 1
	return {"progress": progress, "catalog": catalog,
		"settlement": BattleSettlement.create(battle, progress, catalog, quiet)}


## M002 · Ball_stdFeel:11–46，恰好到顶和超过上限均触发觉醒。
func test_m002_feel_threshold() -> void:
	for sample in [[15, 998, 0], [10, 0, 1], [6, 0, 1]]:
		var win := _victory(997, sample[0])
		win.settlement.apply(win.progress)
		var member: Dictionary = win.progress.monsters[0]
		assert_eq([member.feel, member.nativeArguments[2]], [sample[1], sample[2]])


## M003 · Ball_stdFeel:23–36。存档用基础编号和觉醒档共同表示原生定义号1049。
func test_m003_awakening_identity_and_event() -> void:
	var win := _victory(998, 15)
	watch_signals(win.settlement)
	win.settlement.apply(win.progress)
	var member: Dictionary = win.progress.monsters[0]
	var details := Menu.native_member_details(win.progress, win.catalog, 0)
	assert_eq([member.nativeArguments[0], member.nativeArguments[2], details.ball.feel_state, member.feel],
		[49, 1, 3, 0])
	assert_signal_emit_count(win.settlement, "evolution_requested", 1)


## M004 · Ball_stdFeel:28–31，Ball_stdPassive:6–13。
func test_m004_awakening_clears_four_passives() -> void:
	var win := _victory(998, 15)
	win.progress.monsters[0].passiveSlots = [[3, 2], [39, 3], [4, 4], [5, 5], [6, 6], [7, 7]]
	win.settlement.apply(win.progress)
	assert_eq(win.progress.monsters[0].passiveSlots,
		[[3, 2], [39, 3], [0, 0], [0, 0], [0, 0], [0, 0]])


## M005 · Ball_stdFeel:32–36。战斗经验不足以升级，恢复只可能由觉醒触发。
func test_m005_awakening_refills_new_limits() -> void:
	var win := _victory(998, 15)
	var ball := Battle.make_ball(win.catalog, [49,10,-1,0,0,0,0,0,-1,-1], 0)
	ball.hp = 1
	ball.sp = 1
	ball.feel = 998
	var result := ItemEffect.change_feel(ball, 1, Battle.awaken_ball.bind(win.catalog))
	assert_true(result.ok)
	assert_eq(int(result.evolved), 1)
	assert_eq([ball.hp, ball.sp], [ball.max_hp, ball.max_sp])
	win.settlement.apply(win.progress)
	var member: Dictionary = win.progress.monsters[0]
	var details := Menu.native_member_details(win.progress, win.catalog, 0)
	assert_eq(member.level, 10)
	assert_eq([member.hp, member.sp], [details.ball.max_hp, details.ball.max_sp])


## M006 · Ball_stdFeel:18–46。战后不再给已觉醒成员加心情，改由
## Ball_stdUse:881–894 的不匹配食物加5，构造合计999和1001两条路径。
func test_m006_feeding_does_not_awaken_twice() -> void:
	for feel in [994, 996]:
		var subject := {"species": 49, "feel_state": 3, "feel": feel, "food": 50,
			"hp": 1, "attribute": 2, "passive_slots": [[3, 1], [39, 1], [4, 1]]}
		var result := ItemEffect.apply(subject, {"id": 1031, "type": 1, "index": 31})
		assert_false(result.evolved)
		assert_eq([subject.feel, subject.feel_state, subject.species, subject.passive_slots[2]],
			[999, 3, 49, [4, 1]])


## M010 · Ball_stdEXP:16–36，Ball_stdEXPS:2–6。
func test_m010_monster_experience_threshold() -> void:
	for sample in [[64, 1, 64], [65, 2, 0], [66, 2, 1]]:
		var row := BattleSettlement.make_row("member", 0, 49, 0, 1, 0)
		BattleSettlement.grant(row, sample[0])
		assert_eq([row.level, row.experience], [sample[1], sample[2]])


## M011 · Ball_stdEXP:16–36，Ball_stdEXPS:2–6。以任务结算精确发放326点。
func test_m011_multiple_levels_restore_vitals() -> void:
	var progress := Story.initial_progress(0, 0)
	progress.monsters = [{"species": 49, "level": 1, "nativeArguments": [49, 1, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 1, "feel": 0, "food": 100}]
	progress.partyOrder = [0]
	var catalog := Fixtures.battle_catalog()
	var reward := QuestReward.new({"reward_experience": 326, "reward_money": 0,
		"reward_item": 0, "reward_item_count": 0}, progress)
	reward.apply(progress, catalog)
	var member: Dictionary = progress.monsters[0]
	var details := Menu.native_member_details(progress, catalog, 0)
	assert_eq([member.level, member.experience, reward.rows[1].threshold], [3, 1, 585])
	assert_eq([member.hp, member.sp], [details.ball.max_hp, details.ball.max_sp])


## M012 · Ball_stdEXP:20–36，98级阈值624260，升到99级不保留多余的1点。
func test_m012_max_level_discards_excess_experience() -> void:
	var row := BattleSettlement.make_row("member", 0, 49, 0, 98, 0)
	assert_true(BattleSettlement.grant(row, 624261))
	assert_eq([row.level, row.experience], [99, 0])


func test_default_enhancer_requirement_uses_injected_indexes() -> void:
	var species := MonsterDefinition.new()
	species.attribute_group = 4
	var item_indexes: Array[int] = [25, 26, 27, 30, 28, 29]
	var required: Dictionary = Growth.enhancer_requirement(species, 2, false, item_indexes)
	var expected_id: int = ItemKind.id_of(ItemKind.Kind.CONSUMABLE, 30)
	assert_eq(required, {"id": expected_id, "count": 3},
		"强化剂按物种属性组读取注入的内容定义号")
	assert_true(Growth.is_ready({expected_id: 3}, species, 2, false, item_indexes),
		"持有该组默认强化剂足量时可以强化")
	assert_false(Growth.is_ready({expected_id: 2}, species, 2, false, item_indexes),
		"数量不足时不能强化")


func test_failed_enchant_locks_current_brain_and_success_increases_it() -> void:
	var monster := {"brainCurrent": 7, "brainLimit": 99}
	Growth.apply_brain(monster, false)
	assert_eq(monster["brainLimit"], 7)
	var other := {"brainCurrent": 7, "brainLimit": 99}
	Growth.apply_brain(other, true)
	assert_eq(other["brainCurrent"], 8)


func test_m013_experience_after_cap() -> void:
	var row := BattleSettlement.make_row("member", 0, 49, 0, 99, 0)
	assert_false(BattleSettlement.grant(row, 1000))
	assert_eq([row.level, row.experience], [99, 0])


func test_m088_m089_material_count() -> void:
	var species := MonsterDefinition.new()
	species.attribute_group = 1
	var indexes: Array[int] = [25, 26, 27, 30, 28, 29]
	var normal := ItemKind.id_of(ItemKind.Kind.CONSUMABLE, 25)
	assert_false(Growth.is_ready({normal: 4}, species, 4, false, indexes))
	assert_true(Growth.is_ready({normal: 5}, species, 4, false, indexes))
	assert_true(Growth.is_ready({7019: 1}, species, 4, true, indexes))
	assert_eq(Growth.enhancer_requirement(species, 4, true, indexes), {"id": 7019, "count": 1})


func test_m091_m093_enchant_probability() -> void:
	for v in [[0,-1,100], [40,-1,60], [98,-1,2], [40,0,70], [40,1,80], [5,0,100]]:
		assert_eq(Growth.percent(v[0], v[1]), v[2], str(v))


func test_m094_m095_roll_and_lock() -> void:
	for roll in [95, 96]:
		var member := {"brainCurrent": 4, "brainLimit": 99}
		var success := Growth.is_success(Growth.percent(4, -1), roll)
		Growth.apply_brain(member, success)
		assert_eq([member.brainCurrent, member.brainLimit], [5, 99] if roll == 95 else [4, 4])
		if roll == 96:
			Growth.apply_brain(member, true)
			assert_eq([member.brainCurrent, member.brainLimit], [4, 4])


func test_m096_m097_enchant_ability_threshold() -> void:
	for v in [[0,10], [1,10], [30,10], [31,20], [240,80]]:
		assert_eq(Growth.ability_chance(v[0]), v[1])
		assert_eq(Growth.ability_bonus(v[0], 0, v[1]), 0)
		assert_gt(Growth.ability_bonus(v[0], 0, v[1] - 1), 0)
	for roll in [9, 10]:
		var chance := Growth.percent(10, -1) + Growth.ability_bonus(1, 0, roll)
		assert_eq(chance, 95 if roll == 9 else 90)
		assert_eq(Growth.is_success(chance, 92), roll == 9)


## Ball_stdBasic:130–164。在公开建球入口，HP 基值 3*n/2 不会产生 101，
## 取相邻的 100，并用 1% 增益验证非整数截断方向。速度基值取 110。
func _growth_catalog() -> GameplayData:
	var catalog := GameplayData.new()
	var species := MonsterDefinition.new()
	species.id = 49
	species.attribute_group = 1
	species.attribute_inputs = [0,0,0,0,0,0]
	species.ability_inputs = [0,0,0,0,118,20]
	catalog.monsters = [species]
	var equipment := ItemDefinition.new()
	equipment.type = 2
	equipment.index = 0
	equipment.id = 2000
	equipment.detail_slots = [0,0,0,0,0,1,0,0,1,0,0,0,0,0]
	catalog.items = [equipment]
	var passive := PassiveDefinition.new()
	passive.id = 3
	passive.effect = 22
	passive.base = 3
	catalog.passives = [passive]
	return catalog


func test_m078_m079_m082_nickname_and_equipment_rounding() -> void:
	var catalog := _growth_catalog()
	for v in [[0,100,130], [5,94,120], [6,106,141]]:
		var ball := Battle.make_ball(catalog, [49,1,1,0,0,0,0,0,-1,-1], v[0])
		assert_eq([ball.stats[4], ball.max_hp], [v[1], v[2]])
	var equipped := Battle.make_ball(catalog, [49,1,1,0,0,0,0,0,0,-1], 0)
	assert_eq(equipped.max_hp, 132)
	assert_eq(equipped.speed, 112)


func test_m080_awakened_sp_uses_ten_instead_of_five() -> void:
	var catalog := _growth_catalog()
	for awakened in [0,1]:
		var ball := Battle.make_ball(catalog, [49,1,1,0,0,awakened,0,0,-1,-1], 0,
			[[3,1],[0,0],[0,0],[0,0],[0,0],[0,0]])
		assert_eq(ball.passives[22], 3)
		assert_eq(ball.max_sp, 8 if awakened == 0 else 13)


func test_m001_defeat_feel_floor() -> void:
	for change in [[-4,0], [-3,0], [-2,1]]:
		var subject := {"feel":3, "feel_state":0}
		assert_false(ItemEffect.change_feel(subject, change[0]).evolved)
		assert_eq(subject.feel, change[1])
	var catalog := Fixtures.battle_catalog()
	for v in [[19,0], [20,0], [21,1]]:
		var enemy := Battle.make_ball(catalog, [49,10,-1,0,0,0,0,0,-1,-1], 0)
		var member := enemy.duplicate(true)
		member.feel = v[0]
		member.hp = 10
		member.statuses[27] = {"value":100, "stacks":1, "remaining":1}
		var battle := Battle.new([enemy,{},{}], [member,{},{}])
		battle.settle_poison(3)
		assert_eq([battle.balls[3].hp, battle.balls[3].feel, battle.balls[3].feel_state], [0,v[1],0])


func test_m008_m009_food_bounds() -> void:
	for v in [[1,0], [2,0], [3,1]]:
		var win := _victory(10, 15)
		win.progress.monsters[0].food = v[0]
		win.settlement.apply(win.progress)
		assert_eq(win.progress.monsters[0].food, v[1])
	for initial in [99,100]:
		var subject := {"hp":1, "food":initial}
		ItemEffect.apply(subject, {"id":1037})
		assert_eq(subject.food, 100)


func test_m086_missing_enchant_target_even_with_materials() -> void:
	var indexes: Array[int] = [25,26,27,30,28,29]
	var inventory := {1025: 99, 7019: 1}
	assert_false(Growth.is_ready(inventory, null, 0, false, indexes))
	assert_false(Growth.is_ready(inventory, null, 0, true, indexes))
