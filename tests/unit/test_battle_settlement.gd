extends "res://tests/unit/gut_case.gd"

## 原生胜利结算（`Battle_Win_SetResult`／`Battle_Win_mRun`／
## `Battle_Drop_*`／`Param_expSET`／`Ball_stdEXP`）的数值与写回。

const Battle = preload("res://game/battle/combat/battle.gd")
const GuildBattle = preload("res://game/field/guild/guild_battle/guild_battle.gd")
const DropTables = preload("res://game/battle/combat/battle_drop_tables/battle_drop_tables.gd")
const Settlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")
const ExperienceProgress = preload("res://game/growth/experience_progress/experience_progress.gd")
const QuestReward = preload("res://game/field/quests/quest_reward/quest_reward.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")


## P007–P010 · Param_expINIT:7–10、Param_expSET:16–38。
## 初始等级、余量、能力点、奖励 → 最终等级、余量、能力点、下级门槛。
func test_hero_experience_carries_over_and_stops_at_native_cap() -> void:
	for sample in [
		[1, 0, 0, 64, 1, 64, 0, 65],
		[1, 0, 0, 65, 2, 0, 3, 260],
		[1, 0, 0, 66, 2, 1, 3, 260],
		[1, 0, 4, 325, 3, 0, 10, 585],
		[98, 624259, 1, 1, 99, 0, 4, 637065],
		[99, 0, 7, 1, 99, 0, 7, 637065],
		[99, 0, 7, 637065, 99, 0, 7, 637065],
		[99, 0, 7, 1000000, 99, 0, 7, 637065],
	]:
		var parameter := {"level": sample[0], "development": {"experience": sample[1], "points": sample[2]}}
		ExperienceProgress.add_hero_experience(parameter, sample[3])
		assert_eq([parameter.level, parameter.development.experience, parameter.development.points,
			ExperienceProgress.hero_threshold(parameter.level)], sample.slice(4), str(sample.slice(0, 4)))


## P011–P013、P017 · Param_expINIT:14–19、Param_expSET:10–38。
## 首选流派为 2。每组独立验证流派等级、经验余量以及能力点不会增加。
func test_mastery_thresholds_depend_on_preference_and_level() -> void:
	for sample in [
		[2, 1, 119, 1, 119], [2, 1, 120, 2, 0], [2, 1, 121, 2, 1],
		[5, 1, 129, 1, 129], [5, 1, 130, 2, 0], [5, 1, 131, 2, 1],
		[2, 2, 480, 3, 0], [5, 2, 480, 2, 480], [5, 99, 1, 99, 0],
	]:
		var development: Dictionary = _progress().parameter.development
		var attribute: int = sample[0]
		development.points = 8
		development.growth[attribute] = sample[1]
		var gains: Array[int] = [0, 0, 0, 0, 0, 0]
		gains[attribute] = sample[2]
		ExperienceProgress.add_mastery_experience(development, gains, 2)
		assert_eq([development.growth[attribute], development.masteryExperience[attribute],
			development.points], [sample[3], sample[4], 8], str(sample.slice(0, 3)))


func test_experience_rules_are_shared_with_settlement() -> void:
	var parameter := {"level": 1, "development": {"experience": 0, "points": 0}}
	assert_true(ExperienceProgress.add_hero_experience(parameter, 325), "跨两级")
	assert_eq(parameter, {"level": 3, "development": {"experience": 0, "points": 6}},
		"主角经验与能力点同时更新")
	assert_eq(Settlement.advance_levels(98, 1000000, 65),
		{"level": 99, "threshold": 637065, "remainder": 0, "levels": 1},
		"结算继承相同的满级规则")
	var mastery := {"growth": [1, 1, 1, 1, 1, 1], "masteryExperience": [0, 0, 0, 0, 0, 0]}
	assert_eq(ExperienceProgress.add_mastery_experience(mastery, [120, 0, 0, 0, 0, 0], 0),
		[0], "基础层可独立升级流派")
	assert_eq(mastery["growth"][0], 2, "写回流派等级")


## 固定随机序列：序列用完后一直返回最后一项，再按 `limit` 取整。
## 原生每个 `rand() % 100` 抽取值都由序列逐位给出，便于逐条核对掉落分支。
func _sequence(values: Array) -> Callable:
	var state := {"index": 0}
	return func(limit: int) -> int:
		var index: int = mini(int(state.index), values.size() - 1)
		state.index = index + 1
		return int(values[index]) % limit


## 永远返回 `limit - 1`：`rand()%100 == 99` 时不掉金币、不掉道具。
func _quiet(limit: int) -> int:
	return limit - 1


func _progress() -> Dictionary:
	var monsters: Array = []
	for species: int in [49, 62, 86]:
		monsters.append({"species": species, "level": 10,
			"nativeArguments": [species, 10, 0, -1, 0], "nickname": 0, "experience": 0,
			"hp": 40, "sp": 8})
	return {
		"parameter": {"identity": 0, "level": 1, "moneyBalance": 0,
			"standardProgressPoints": 0, "preferredMastery": 0,
			"development": {"experience": 0, "growth": [1, 1, 1, 1, 1, 1],
				"points": 0, "allocated": [0, 0, 0],
				"masteryExperience": [0, 0, 0, 0, 0, 0]}},
		"monsters": monsters, "partyOrder": [0, 1, 2], "inventory": {},
		"itemCapacity": [72, 72, 72, 72, 72, 72], "monsterCapacity": 20,
	}


func test_quest_reward_uses_shared_paced_and_fast_grants() -> void:
	var reward := QuestReward.new({"reward_experience": 65, "reward_money": 20,
		"reward_item": 0, "reward_item_count": 0}, _progress())
	var first := reward.step(false)
	assert_eq([reward.rows[0].experience_left, reward.money_left, first["done"]],
		[61, 19, false], "任务奖励按同一节奏推进")
	var fast := reward.step(true)
	assert_eq([reward.rows[0].level, reward.rows[0].points, reward.money_left, fast["done"]],
		[2, 3, 0, true], "快进完成升级与金币发放")


func test_quest_grant_matches_display_after_partial_progress_and_at_level_cap() -> void:
	for level: int in [1, 98, 99]:
		var progress := _progress()
		progress.monsters = []
		progress.partyOrder = []
		progress.parameter.level = level
		if level < 99:
			progress.parameter.development.experience = ExperienceProgress.hero_threshold(level) - 20
		else:
			progress.parameter.development.experience = 0
		progress.parameter.development.points = 7
		var reward := QuestReward.new({"reward_experience": 100, "reward_money": 20,
			"reward_item": 0, "reward_item_count": 0}, progress)
		reward.step(false)
		reward.step(true)
		var row: Dictionary = reward.rows[0]
		var effects: Array = []
		reward.apply(progress, null,
			func(_kind: String, effect: Dictionary) -> void: effects.append(effect))
		assert_eq([progress.parameter.level, progress.parameter.development.experience,
			progress.parameter.development.points],
			[row.level, row.experience, 7 + row.points])
		assert_eq(effects.size(), 2)


func test_equipment_drop_preserves_grade_roll_boundaries() -> void:
	var catalog := Fixtures.battle_catalog()
	var settlement: BattleSettlement = Settlement.create(_won_battle(catalog), _progress(), catalog, _quiet)
	for example: Array in [[1, 79, 0], [1, 80, 1], [2, 59, 0], [2, 90, 2],
			[3, 74, 1], [3, 75, 2], [4, 39, 0], [4, 40, 1],
			[4, 98, 6], [4, 99, 7], [5, 98, 6], [5, 99, 7]]:
		var grade: int = example[0]
		var slot: int = example[2]
		settlement._random = _sequence([example[1], 0])
		var equipment_index: int = settlement._drop_tables.equipment[grade][slot][0]
		assert_eq(settlement._drop_equip(grade), ItemKind.id_of(ItemKind.Kind.EQUIPMENT, equipment_index))


func test_drops_use_content_tables_and_reject_invalid_configuration() -> void:
	var catalog: GameplayData = Fixtures.battle_catalog()
	var battle: RefCounted = _won_battle(catalog)
	var original: Resource = AssetCatalog.battle_drop_tables
	var changed: DropTables = original.duplicate(true) as DropTables
	changed.item1_grade[0] = 19
	AssetCatalog.battle_drop_tables = changed
	var settlement: BattleSettlement = Settlement.create(battle, _progress(), catalog, _quiet)
	settlement._random = _sequence([0, 20])
	assert_eq(settlement._drop_item1(0, 0), 3019, "掉落使用注入的内容表")
	changed.item1_grade[0] = 21
	settlement._random = _sequence([0, 20])
	assert_eq(settlement._drop_item1(0, 0), 3019, "已创建的结算保留自己的内容快照")
	var original_book: int = changed.books[0][0][0]
	changed.books[0][0][0] = original_book + 1
	settlement._random = _sequence([0, 99, 0, 0])
	assert_eq(settlement._drop_item3(0), ItemKind.id_of(ItemKind.Kind.SKILL_BOOK, original_book),
		"嵌套表也属于结算快照")
	changed.item2_low.clear()
	assert_eq(Battle.drop_table_error(), "战斗掉落 ITEM2 表无效", "开战前验证表结构")
	assert_eq(GuildBattle.create_battle(catalog, _progress(), []), {},
		"公会战在构建前拒绝无效配置")
	assert_push_error("战斗掉落 ITEM2 表无效")
	var invalid: BattleSettlement = Settlement.create(battle, _progress(), catalog, _quiet)
	assert_push_error("战斗掉落 ITEM2 表无效")
	assert_null(invalid, "无效配置不会构造结算对象")
	AssetCatalog.battle_drop_tables = original


func test_native_party_only_restore_skips_middle_slot() -> void:
	var battle := _won_battle(Fixtures.battle_catalog())
	var progress := _progress()
	battle.balls[4] = {}
	battle.bind_party(progress, progress.partyOrder)
	for slot in [3, 5]:
		battle.balls[slot].hp = 0
		battle.balls[slot].sp = 0
		progress.monsters[slot - 3].hp = 0
		progress.monsters[slot - 3].sp = 0
	var reserve: Dictionary = progress.monsters[1].duplicate(true)
	var enemies: Array = battle.balls.slice(0, 3).duplicate(true)
	battle.commit_party_vitals(true)
	for slot in [3, 5]:
		var member: Dictionary = progress.monsters[slot - 3]
		assert_eq([member.hp, member.sp], [battle.balls[slot].max_hp, battle.balls[slot].max_sp])
	assert_eq(battle.balls.slice(0, 3), enemies)
	assert_eq(progress.monsters[1], reserve)


func test_guild_battle_with_short_party() -> void:
	var enemy := [49, 10, -1, 0, 0, 0, 0, 0, -1, -1]
	for order: Array in [[2], [2, 0]]:
		var progress := _progress()
		progress.partyOrder = order
		for index in order:
			progress.monsters[index].hp = 0
			progress.monsters[index].sp = 0
		var reserve: Dictionary = progress.monsters[1].duplicate(true)
		var entry := GuildBattle.create_battle(Fixtures.battle_catalog(), progress,
			[enemy, enemy, enemy], _quiet)
		assert_true(entry.ok, str(entry.get("error", "")))
		if not entry.ok:
			continue
		var battle: RefCounted = entry.battle
		assert_eq(battle.unavailable, "")
		assert_eq(battle.balls.size(), 6)
		assert_eq(int(battle.kind), 3)
		for ball: Dictionary in battle.balls:
			if not ball.is_empty():
				assert_eq([ball.hp, ball.sp], [ball.max_hp, ball.max_sp])
		for slot in order.size():
			assert_eq(battle.balls[3 + slot].species, progress.monsters[order[slot]].species)
		for slot in range(3 + order.size(), 6):
			assert_eq(battle.balls[slot], {})
		battle.commit_party_vitals(true)
		assert_eq(progress.monsters[1], reserve, "未出战精灵不参与公会战恢复")


func test_guild_battle_does_not_persist_vitals_loss() -> void:
	var progress := _progress()
	var constructors: Array = []
	for _index in range(3):
		constructors.append([49, 10, -1, 0, 0, 0, 0, 0, -1, -1])
	var entry := GuildBattle.create_battle(Fixtures.battle_catalog(), progress, constructors, _quiet)
	assert_true(entry.ok, str(entry.get("error", "")))
	var battle: RefCounted = entry.battle
	var member: Dictionary = progress.monsters[0]
	var full_hp := int(member.hp)
	var full_sp := int(member.sp)
	battle.balls[3].hp = 1
	battle.balls[3].sp = 0
	assert_eq([member.hp, member.sp], [full_hp, full_sp], "公会战中的损耗只影响战斗副本")
	battle.commit_party_vitals(true)
	assert_eq([member.hp, member.sp], [full_hp, full_sp], "公会战胜利恢复队伍生命与技能点")


## 三只 10 级敌人（属性组 3 → 属性索引 2、品级 0）＋三名存活队员，已判胜。
func _won_battle(catalog: GameplayData, enemy_level := 10) -> RefCounted:
	var enemies: Array = []
	for index in 3:
		enemies.append(Battle.make_ball(catalog, [49, enemy_level, -1, 0, 0, 0, 0, 0, -1, -1], 0))
	var party: Array = []
	for species: int in [49, 62, 86]:
		party.append(Battle.make_ball(catalog, [species, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0))
	var battle := Battle.new(enemies, party)
	for ball: Dictionary in battle.balls.slice(0, 3):
		ball.hp = 0
	battle.select_actor()
	return battle


## Battle_Win_SetResult:178–185,198,238,240,265。
## 敌方等级和 29，基础经验 773。加成合计 −19%，负数截断为 −146；个人 1% 向上取整为 7。
func test_auto_experience_combines_percentages_before_rounding() -> void:
	var catalog := Fixtures.battle_catalog()
	var battle := _won_battle(catalog)
	battle.balls[0].level = 9
	battle.balls[3].passives[24] = 1
	battle.balls[3].passives[23] = 1
	var progress := _progress()
	progress.parameter[StoryRuntime.EXP_BONUS_KEY] = 1
	var settlement := Settlement.create(battle, progress, catalog, _quiet, true)
	assert_eq(settlement.rows[0].experience_gain, 627)
	assert_eq(settlement.rows[1].experience_gain, 634)
	assert_eq(settlement.mastery_experience, [0, 0, 62, 62, 0, 0])


func test_network_experience_uses_native_mode_divisor() -> void:
	var catalog := Fixtures.battle_catalog()
	var battle := _won_battle(catalog)
	assert_eq(Settlement.create(battle, _progress(), catalog, _quiet).rows[0].experience_gain, 800)
	battle.kind = Battle.Kind.RANKED
	assert_eq(Settlement.create(battle, _progress(), catalog, _quiet).rows[0].experience_gain, 400)
	battle.kind = Battle.Kind.FRIENDLY
	assert_eq(Settlement.create(battle, _progress(), catalog, _quiet).rows[0].experience_gain, 200)


func test_win_modes_respect_survival_food_and_recovery() -> void:
	var catalog := Fixtures.battle_catalog()
	for kind in Battle.Kind.values():
		var battle := _won_battle(catalog)
		battle.kind = kind
		var progress := _progress()
		battle.bind_party(progress, progress.partyOrder)
		battle.balls[3].hp = 1
		battle.balls[3].sp = 0
		battle.balls[4].hp = 0
		battle.balls[4].passives[56] = 100
		battle.balls[4].passives[23] = 100
		progress.monsters[1].experience = 17
		progress.monsters[1].food = 7
		battle.commit_party_vitals()
		var result := Settlement.create(battle, progress, catalog, _quiet)
		var fallen: Dictionary = result.rows[2]
		assert_eq([fallen.survived, fallen.experience_gain, fallen.experience_left],
			[false, 0, 0], "阵亡队员即使有经验加成也没有待发经验")
		result.step(false)
		assert_eq(fallen.experience, 17)
		result.apply(progress)
		var alive: Dictionary = progress.monsters[0]
		var down: Dictionary = progress.monsters[1]
		assert_eq([down.experience, down.food, down.feel], [17, 7, 0])
		var ordinary: bool = kind in [0, 2, 10]
		assert_eq(result.minimum_food, 95 if ordinary else 7, "回满后再检查饱食度")
		assert_eq(alive.food, 95 if ordinary or kind == Battle.Kind.GUILD else 100)
		assert_gt(alive.feel, 0)
		assert_gt(progress.monsters[2].experience, 0, "第二槽倒下不影响第三槽")
		if ordinary:
			assert_eq([alive.hp, alive.sp, down.hp], [1, 0, 0])
		else:
			for index in [0, 1]:
				var details := Menu.native_member_details(progress, catalog, index)
				assert_eq([details.hp, details.sp], [details.ball.max_hp, details.ball.max_sp])


## Battle_Win_SetResult:521–585，金币判定包含 29，30 落空；被动 61 对总额向上取整。
func test_money_roll_boundary_and_party_bonus_are_applied_once() -> void:
	var catalog := Fixtures.battle_catalog()
	var battle := _won_battle(catalog)
	battle.balls[3].passives[61] = 1
	var progress := _progress()
	# 三次战后 SP 判定、三名敌人各三次掉落均落空，最后三次为金币。
	var rolls := _sequence([99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 29, 30, 99])
	var settlement := Settlement.create(battle, progress, catalog, rolls)
	assert_eq(settlement.money, 61)
	settlement.apply(progress)
	settlement.apply(progress)
	assert_eq(progress.parameter.moneyBalance, 61)


func test_passive_rewards_belong_to_party_members() -> void:
	var catalog := Fixtures.battle_catalog()
	var battle := _won_battle(catalog)
	battle.balls[0].passives[23] = 90
	battle.balls[3].passives[23] = 10
	battle.balls[4].passives[23] = 20
	battle.balls[3].passives[24] = 25
	battle.balls[3].passives[61] = 50
	battle.balls[3].passives[56] = 50
	battle.balls[3].passives[62] = 100
	var progress := _progress()
	progress.monsters[0].sp = 0
	var settlement: BattleSettlement = Settlement.create(battle, progress, catalog, _quiet)
	assert_eq(settlement.passive_notices, [
		{"owner": 3, "effect": 24}, {"owner": 3, "effect": 56},
		{"owner": 3, "effect": 62}, {"owner": 3, "effect": 23},
		{"owner": 4, "effect": 23}, {"owner": 3, "effect": 61}],
		"按原版顺序保留每次被动发动，包括相同效果的不同持有者")
	assert_eq(settlement.rows.map(func(row: Dictionary) -> int: return row.experience_gain),
		[1000, 1100, 1200, 1000], "队员经验加成取己方对应槽，队伍经验加成共享")
	settlement._random = func(_limit: int) -> int: return 0
	settlement._build_money(battle)
	assert_eq(settlement.money, 270, "存活队员的金币加成参与结算")
	var max_hp: int = battle.balls[3].max_hp
	var max_sp: int = battle.balls[3].max_sp
	settlement.apply(progress)
	assert_eq([progress.monsters[0].hp, progress.monsters[0].sp],
		[mini(max_hp, 40 + max_hp / 2), max_sp], "战后恢复被动写回存档")


func test_reward_notices_repeat_and_skip_fallen_members() -> void:
	var catalog: GameplayData = Fixtures.battle_catalog()
	var battle: RefCounted = _won_battle(catalog)
	battle.balls[3].passives[24] = 10
	battle.balls[4].passives[24] = 10
	battle.balls[5].passives[24] = 10
	battle.balls[5].hp = 0
	battle.balls[4].passives[61] = 10
	var settlement: BattleSettlement = Settlement.create(battle, _progress(), catalog, _quiet)
	assert_eq(settlement.passive_notices, [
		{"owner": 3, "effect": 24}, {"owner": 4, "effect": 24},
		{"owner": 4, "effect": 61}],
		"相同效果逐只提示，倒下队员不参与")


func test_ranked_battle_adds_ranking_drop() -> void:
	var catalog := Fixtures.battle_catalog()
	var item := ItemDefinition.new()
	item.id = 7000
	item.type = ItemKind.Kind.CASH_ITEM
	item.index = 0
	catalog.items.append(item)
	var battle := _won_battle(catalog)
	battle.kind = Battle.Kind.RANKED
	var settlement: BattleSettlement = Settlement.create(battle, _progress(), catalog, _quiet)
	settlement._random = _sequence([99, 99, 99, 99, 99, 99, 99, 99, 99, 1, 0])
	settlement._build_items(battle)
	assert_eq(settlement.items, [{"id": 7000, "type": ItemKind.Kind.CASH_ITEM, "index": 0, "count": 1}])
	settlement._random = _sequence([2])
	assert_eq(settlement._drop_ranking(), -1)


## P015、P016 · Battle_Win_SetResult:238–272,316,360；Battle_Win_mRun:142–170。
## 三只 10 级敌人的共享经验 800，经被动 24 提升至 1000。被动 23 只影响本人。
func test_mastery_uses_shared_experience_once_per_surviving_attribute() -> void:
	var catalog := Fixtures.battle_catalog()
	var battle := _won_battle(catalog)
	battle.balls[3].attribute = 0
	battle.balls[4].attribute = 0
	battle.balls[5].attribute = 1
	battle.balls[5].hp = 0
	battle.balls[5].passives[24] = 50
	for sample in [[0, 0, 800, 800, 80], [25, 50, 1000, 1500, 100]]:
		battle.balls[3].passives[24] = sample[0]
		battle.balls[3].passives[23] = sample[1]
		var progress := _progress()
		var settlement := Settlement.create(battle, progress, catalog, _quiet)
		assert_eq([settlement.rows[0].experience_gain, settlement.rows[1].experience_gain],
			[sample[2], sample[3]])
		settlement.apply(progress)
		assert_eq(progress.parameter.development.masteryExperience, [sample[4], 0, 0, 0, 0, 0])


## Battle_Win_mRun:142–170 只给正收益格调用 Param_expSET。
## 存档允许保留达到当前阈值的余量；未参战的流派不能因其他流派入账而升级。
func test_battle_leaves_unrewarded_mastery_at_saved_level() -> void:
	var catalog := Fixtures.battle_catalog()
	var battle := _won_battle(catalog)
	for slot in range(3, 6):
		battle.balls[slot].attribute = 1
	var progress := _progress()
	var development: Dictionary = progress.parameter.development
	development.masteryExperience = [120, 50, 0, 0, 0, 0]
	Settlement.create(battle, progress, catalog, _quiet).apply(progress)
	assert_eq(development.growth, [1, 2, 1, 1, 1, 1])
	assert_eq(development.masteryExperience, [120, 0, 0, 0, 0, 0])


func test_battle_grants_attribute_experience() -> void:
	var catalog := Fixtures.battle_catalog()
	var battle := _won_battle(catalog)
	var progress := _progress()
	var settlement: BattleSettlement = Settlement.create(battle, progress, catalog, _quiet)
	settlement.step(true)
	settlement.apply(progress)
	var development: Dictionary = progress["parameter"]["development"]
	var gains: Array = development["masteryExperience"]
	# 本场每行经验 800 → 六格各 `800 / 10 = 80`（在场且存活队员的属性；同属性共享）。
	var expected := [0, 0, 0, 0, 0, 0]
	for index in range(3, battle.balls.size()):
		var ball: Dictionary = battle.balls[index]
		if not ball.is_empty() and int(ball.hp) != 0:
			expected[int(ball.attribute)] = 80
	assert_eq(gains, expected, "战斗结束按总经验 / 10 增加在场队员的属性经验")


func test_captured_enemy_contributes_to_victory_rewards() -> void:
	var catalog := Fixtures.battle_catalog()
	var defeated := _won_battle(catalog)
	var captured := _won_battle(catalog)
	captured.result = null
	captured.balls[0].hp = captured.balls[0].max_hp
	captured.allow_flee = true
	captured.hero_level = captured.balls[0].level
	captured.actor = 3
	captured._random = func(_limit: int) -> int: return 0
	var attempt: Dictionary = captured.capture({"id": 5001, "type": 5, "index": 1}, 0,
		func(_id: int, _count: int) -> bool: return true)
	var event_drop := func(_species: int) -> int: return 1000
	var expected: BattleSettlement = Settlement.create(defeated, _progress(), catalog, _quiet, false, event_drop)
	var actual: BattleSettlement = Settlement.create(captured, _progress(), catalog, _quiet, false, event_drop)
	expected._random = func(_limit: int) -> int: return 0
	actual._random = func(_limit: int) -> int: return 0
	expected._build_money(defeated)
	actual._build_money(captured)
	assert_true(attempt.caught and captured.result == "won")
	assert_eq([actual.rows[0].experience_gain, actual.items, actual.money],
		[expected.rows[0].experience_gain, expected.items, expected.money],
		"捕获与击败同样产生经验和道具")
	assert_true(actual.rows[0].experience_gain > 0 and actual.items.size() == 3 and actual.money == 180)


func test_legacy_suite() -> void:
	var catalog := Fixtures.battle_catalog()
	var battle := _won_battle(catalog)
	var progress := _progress()
	var quiet: BattleSettlement = Settlement.create(battle, progress, catalog, _quiet)
	assert_true(quiet.rows.size() == 4 and
		quiet.rows.all(func(row: Dictionary) -> bool: return int(row.experience_left) == 800) and
		int(quiet.money) == 0 and quiet.items.is_empty(),
		"base experience is (80 x 10 x 3) / 3 per row and a quiet roll drops nothing")
	quiet.step(true)
	quiet.apply(progress)
	assert_true(int(progress.parameter.level) == 3 and
		int(progress.parameter.development.experience) == 475 and
		int(progress.parameter.development.points) == 6,
		"level ups spend 65 x level^2 and keep the remaining experience")
	var money: BattleSettlement = Settlement.create(battle, progress, catalog, _quiet)
	money._random = _sequence([0, 0, 0])
	money._build_money(battle)
	assert_true(int(money.money) == 180, "three level-10 enemies drop 60 gold each")
	# 经验／金币按 GAIN_FRAMES 帧均摊：到第 n 帧就发完，不会像原生 1%／帧那样拖几百帧。
	var paced: BattleSettlement = Settlement.create(battle, _progress(), catalog, _quiet)
	paced.step(false)
	var moved: int = int(paced.rows[0].experience_left)
	assert_true(moved < 800 and not paced.is_finished(),
		"one tick spends part of the remainder instead of the whole gain")
	for frame in Settlement.GAIN_FRAMES:
		paced.step(false)
	assert_true(paced.is_finished(), "the gain animation finishes within GAIN_FRAMES ticks")
	# 战斗和任务都按属性赋值，同属性的两只怪不叠加。
	# 49／62 属属性组 3（下标 2），86 属属性组 4（下标 3）。
	var quest: BattleSettlement = Settlement.create(battle, _progress(), catalog, _quiet, false, Callable(), 800)
	assert_true(quest.mastery_experience == [0, 0, 80, 80, 0, 0],
		"each surviving member credits total/10 to its attribute slot once, never doubled")
	var saved := _progress()
	saved.parameter.development.masteryExperience = [5, 0, 5, 0, 0, 0]
	Settlement.create(battle, saved, catalog, _quiet, false, Callable(), 800).apply(saved)
	assert_true(saved.parameter.development.masteryExperience == [5, 0, 85, 80, 0, 0],
		"apply() adds the six slots onto development.masteryExperience")
	battle.balls[4] = {}
	battle.balls[5].hp = 0
	var absent: BattleSettlement = Settlement.create(battle, _progress(), catalog, _quiet, false, Callable(), 800)
	assert_true(absent.mastery_experience == [0, 0, 80, 0, 0, 0],
		"absent or knocked-out members credit no attribute experience")
	# 流派阈值（`Param_expINIT`／`Param_expSET`）：偏好流派 `120 × 等级²`、
	# 其余 `130 × 等级²`，「达到」才升级；升级不加能力点，余数留在 `masteryExperience`。
	var mastery := {"growth": [1, 1, 1, 1, 1, 1], "points": 0,
		"masteryExperience": [0, 0, 0, 0, 0, 0]}
	Settlement.add_mastery_experience(mastery, [119, 129, 0, 0, 0, 0], 0)
	assert_true(mastery.growth == [1, 1, 1, 1, 1, 1] and
		mastery.masteryExperience == [119, 129, 0, 0, 0, 0],
		"119 points stay below the 120 x level^2 preferred threshold, 129 below the 130 x level^2 other one")
	Settlement.add_mastery_experience(mastery, [1, 1, 0, 0, 0, 0], 0)
	assert_true(mastery.growth == [2, 2, 1, 1, 1, 1] and
		mastery.masteryExperience == [0, 0, 0, 0, 0, 0] and int(mastery.points) == 0,
		"the 120th and 130th points each level once, keep no remainder and grant no ability points")
	# 掉落入口由调用方给出时（故事层的 `_add_inventory_item`），`apply` 逐件回调并把结果记进报告。
	var dropped: BattleSettlement = Settlement.create(battle, _progress(), catalog, _quiet)
	dropped.items = [{"id": 3001, "type": 3, "index": 1, "count": 1}]
	var added: Array = []
	var hooked := dropped.apply(_progress(), func(item_id: int, count: int) -> bool:
		added.append([item_id, count])
		return true)
	assert_eq([added, hooked.items], [[[3001, 1]], [3001]],
		"apply() hands every drop to the supplied inventory entry instead of its own rule")
	# 战後心情到 999 的觉醒（`Battle_Win_SetResult` 的 `Ball_stdFeel` → `Ball_stdFeel`
	# 的 LABEL_5）：觉醒档置 1、心情归 0、HP／SP 按 `Ball_stdBasic` 重算后的上限回满。
	var awakening := _progress()
	awakening.monsters[0]["feel"] = ItemEffect.FEEL_MAX - 1
	awakening.monsters[0]["passiveSlots"] = [[3, 1], [39, 1], [3, 1], [39, 1], [0, 0], [0, 0]]
	var evolution_settlement: BattleSettlement = Settlement.create(_won_battle(catalog), awakening, catalog, _quiet)
	watch_signals(evolution_settlement)
	evolution_settlement.apply(awakening)
	evolution_settlement.apply(awakening)
	assert_signal_emit_count(evolution_settlement, "evolution_requested", 1, "重复结算不得重复入队")
	assert_eq(get_signal_parameters(evolution_settlement, "evolution_requested"),
		[int(awakening.monsters[0].nativeArguments[0]), 0])
	var evolved: Dictionary = awakening.monsters[0]
	var evolved_ball: Variant = Menu.native_member_details(awakening, catalog, 0).ball
	assert_eq([int(evolved.nativeArguments[2]), int(evolved.feel), int(evolved.hp),
		int(evolved.sp), int(evolved_ball.max_hp)],
		[1, 0, int(evolved_ball.max_hp), int(evolved_ball.max_sp), int(evolved_ball.max_hp)],
		"feel 999 awakens the record: awakened flag, feel reset and HP/SP refilled")
	assert_eq(evolved.passiveSlots, [[3, 1], [39, 1], [0, 0], [0, 0], [0, 0], [0, 0]],
		"settlement clears the awakened member's slots 2-5")
