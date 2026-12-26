extends "res://tests/unit/gut_case.gd"
## 从战斗结果公开入口验证 Battle_Win_SetResult 及三类掉落。
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const Settlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")

var _catalog := Fixtures.battle_catalog()


func _progress() -> Dictionary:
	var monsters := []
	for species in [49, 62, 86]:
		monsters.append({"species": species, "level": 10, "nativeArguments": [species, 10, 0, -1, 0],
			"nickname": 0, "experience": 0, "hp": 40, "sp": 1, "feel": 50, "food": 50})
	return {"monsters": monsters, "partyOrder": [0, 1, 2], "inventory": {},
		"itemCapacity": [72, 72, 72, 72, 72, 72], "monsterCapacity": 20,
		"parameter": {"level": 1, "moneyBalance": 0, "preferredMastery": 0,
			"development": {"experience": 0, "growth": [1, 1, 1, 1, 1, 1],
				"points": 0, "allocated": [0, 0, 0], "masteryExperience": [0, 0, 0, 0, 0, 0]}}}


func _won(count := 3, level := 10) -> Battle:
	var balls := []
	for id in [49, 49, 49, 49, 62, 86]:
		var enemy := balls.size() < 3
		var ball := Battle.make_ball(_catalog, [id, level if enemy else 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		ball.passives.fill(0)
		balls.append({} if enemy and balls.size() >= count else ball)
	var battle := Battle.new(balls.slice(0, 3), balls.slice(3))
	for slot in count:
		battle.balls[slot].hp = 0
	battle.select_actor()
	return battle


func _rolls(sequence := []) -> Callable:
	var queue := sequence.duplicate()
	return func(limit: int) -> int:
		return limit - 1 if queue.is_empty() else int(queue.pop_front()) % limit


func test_native_shared_experience() -> void:
	for count in [1, 2, 3]:
		var reward := Settlement.create(_won(count), _progress(), _catalog, _rolls())
		assert_eq(reward.rows[0].experience_gain, [266, 533, 800][count - 1])
	for slot in 3:
		var battle := _won()
		battle.balls[slot].feel_state = 3
		var reward := Settlement.create(battle, _progress(), _catalog, _rolls())
		assert_eq(reward.rows[0].experience_gain, 1066)
	for mode in [5, 6, 8, 9, 7, 0]:
		var battle := _won()
		battle.kind = mode
		var reward := Settlement.create(battle, _progress(), _catalog, _rolls())
		assert_eq(reward.rows[0].experience_gain, {0: 800, 7: 200}.get(mode, 400))


func test_native_auto_experience() -> void:
	for sample in [[false, 0, 480], [false, 1, 640], [true, 0, 800], [true, 1, 960]]:
		var progress := _progress()
		progress.parameter[StoryRuntime.AUTO_EXPERIENCE_BONUS_KEY] = sample[0]
		progress.parameter[StoryRuntime.EXP_BONUS_KEY] = sample[1]
		var reward := Settlement.create(_won(), progress, _catalog, _rolls(), true)
		assert_eq(reward.rows[0].experience_gain, sample[2])


func test_native_survivors_only() -> void:
	var battle := _won()
	battle.balls[4].hp = 0
	battle.balls[4].passives[24] = 50
	var reward := Settlement.create(battle, _progress(), _catalog, _rolls())
	assert_eq(reward.rows.map(func(row: Dictionary): return row.experience_gain), [800, 800, 0, 800])
	assert_true(reward.passive_notices.is_empty())
	battle = _won()
	battle.balls[5].hp = 0
	battle.balls[3].passives[24] = 25
	battle.balls[3].passives[23] = 50
	reward = Settlement.create(battle, _progress(), _catalog, _rolls())
	assert_eq(reward.rows.map(func(row: Dictionary): return row.experience_gain), [1000, 1500, 1000, 0])
	assert_eq(reward.mastery_experience, [0, 0, 100, 0, 0, 0])


func test_native_feel_and_food() -> void:
	for sample in [[-4, 3, 5], [-3, 2, 5], [3, 2, 5], [4, 2, 2], [5, 1, 2]]:
		var progress := _progress()
		var battle := _won(3, 10 + sample[0])
		if sample[0] == 4:
			battle.balls[5].level = 99
			battle.balls[5].hp = 0
		var reward := Settlement.create(battle, progress, _catalog, _rolls())
		reward.apply(progress)
		assert_eq([progress.monsters[0].feel, progress.monsters[0].food], [50 + sample[1], 50 - sample[2]])
		if sample[0] == 4:
			assert_eq([progress.monsters[2].feel, progress.monsters[2].food], [50, 50])
	var progress := _progress()
	progress.parameter.preferredMastery = 2
	var battle := _won()
	battle.balls[4].feel_state = 3
	progress.monsters[1].nativeArguments[2] = 1
	Settlement.create(battle, progress, _catalog, _rolls()).apply(progress)
	assert_eq([progress.monsters[0].feel, progress.monsters[1].feel], [53, 50])
	assert_eq([progress.monsters[0].food, progress.monsters[1].food], [45, 45])


func test_native_recovery_and_food_modes() -> void:
	for mode in range(3, 11):
		var progress := _progress()
		var battle := _won()
		battle.kind = mode
		battle.balls[4].hp = 0
		progress.monsters[1].hp = 0
		progress.monsters[1].sp = 0
		Settlement.create(battle, progress, _catalog, _rolls()).apply(progress)
		assert_eq(progress.monsters[0].food, 45 if mode in [3, 10] else 50)
		for slot in 3:
			if mode <= 9:
				assert_eq(progress.monsters[slot].hp, battle.balls[slot + 3].max_hp)
				assert_eq(progress.monsters[slot].sp, battle.balls[slot + 3].max_sp)


func test_native_sp_recovery() -> void:
	for roll in [29, 30]:
		var progress := _progress()
		var battle := _won()
		battle.balls[3].passives[62] = 30
		var reward := Settlement.create(battle, progress, _catalog, _rolls([roll]))
		assert_eq(reward.rows[1].sp_full, roll == 29)
		assert_eq(reward.passive_notices.has({"owner": 3, "effect": 62}), roll == 29)
		reward.apply(progress)
		assert_eq(progress.monsters[0].sp, battle.balls[3].max_sp if roll == 29 else 1)


func test_native_money_rolls() -> void:
	for sample in [[3, [0, 29, 30], 120], [2, [30, 29], 65], [3, [0, 30, 30], 63], [3, [30, 30, 30], 0]]:
		var battle := _won()
		var sequence := []
		if sample[0] == 2:
			battle.balls[1] = {}
			battle.balls[2].level = 15
		var alive := 3
		if sample[2] in [63, 0]:
			alive = 2
			battle.balls[3].passives[61] = 2
			battle.balls[4].passives[61] = 2
			battle.balls[5].hp = 0
			battle.balls[5].passives[61] = 50
		# 存活者各一次 SP 判定，每个有效敌槽三次物品门槛。
		sequence.resize(alive + 3 * sample[0])
		sequence.fill(99)
		var reward := Settlement.create(battle, _progress(), _catalog, _rolls(sequence + sample[1]))
		assert_eq(reward.money, sample[2])


## 为所有候选项提供合法定义，避免“物品不存在”掩盖错误命中。
func _drop_catalog(attribute: int, grade: int) -> GameplayData:
	var data := Fixtures.battle_catalog()
	data.monster(49).attribute_group = attribute + 1
	data.monster(49).attribute_entry = grade
	data.items.clear()
	for kind in [1, 2, 3, 4, 5, 7]:
		for index in (170 if kind == 4 else 72):
			data.items.append(Fixtures.item({"id": kind * 1000 + index, "type": kind, "index": index}))
	return data


## 先跳过三名存活队员的 SP 判定，之后只保留第一个敌人，未列出的随机值一律取上界。
func _drops(data: GameplayData, sequence: Array, mode := 0) -> Array:
	var battle := _won(1)
	battle.kind = mode
	var reward := Settlement.create(battle, _progress(), data, _rolls([99, 99, 99] + sequence))
	return reward.items.map(func(item: Dictionary): return item.id)


func test_native_first_drop() -> void:
	var data := _drop_catalog(0, 0)
	assert_eq(_drops(data, [84, 20]), [3000])
	assert_eq(_drops(data, [85]), [])
	assert_eq(_drops(data, [0, 19, 0]), [1000])
	assert_eq(_drops(data, [0, 20]), [3000])
	for attribute in [0, 1, 2, 3]:
		data = _drop_catalog(attribute, 0)
		var expected := [1000, 1001, 1001, 1004] if attribute < 2 else [1005, 1006, 1006, 1007]
		for index in 4:
			assert_eq(_drops(data, [0, 0, [69, 70, 89, 90][index]]), [expected[index]])
	for attribute in [4, 5]:
		data = _drop_catalog(attribute, 0)
		for sample in [[79, 0, 1008], [79, 7, 1015], [80, 0, 1016], [80, 2, 1018]]:
			assert_eq(_drops(data, [0, 0, sample[0], sample[1]]), [sample[2]])


func test_native_second_drop() -> void:
	var data := _drop_catalog(0, 0)
	assert_eq(_drops(data, [99, 49, 0]), [1020])
	assert_eq(_drops(data, [99, 50]), [])
	for sample in [[9, 1020], [10, 1025], [59, 1025], [60, 1032], [89, 1032], [90, 5002]]:
		assert_eq(_drops(data, [99, 0, sample[0]]), [sample[1]])


func test_native_book_and_equipment_drop() -> void:
	var data := _drop_catalog(0, 0)
	assert_eq(_drops(data, [99, 99, 9, 9, 0, 0]), [2000])
	assert_eq(_drops(data, [99, 99, 9, 10, 0, 0]), [4036])
	assert_eq(_drops(data, [99, 99, 10]), [])
	for grade in 6:
		data = _drop_catalog(0, grade)
		assert_eq(_drops(data, [99, 99, 0, 10, 0, 0]), [[4036], [4000], [4012], [4073], [], []][grade])
	for sample in [[1, 79, 2000], [1, 80, 2001], [2, 59, 2001], [2, 60, 2012], [2, 89, 2012], [2, 90, 2013]]:
		data = _drop_catalog(0, sample[0])
		assert_eq(_drops(data, [99, 99, 0, 0, sample[1], 0]), [sample[2]])


func test_native_ranked_drops() -> void:
	var data := _drop_catalog(0, 0)
	for mode in [5, 6, 7, 8, 9]:
		assert_eq(_drops(data, [99, 99, 99, 0, 0], mode), [] if mode == 7 else [7000])
	for index in 7:
		assert_eq(_drops(data, [99, 99, 99, 1, index], 6), [[7000, 7004, 7006, 7013, 7014, 7019, 7020][index]])
	assert_eq(_drops(data, [99, 99, 99, 2, 0], 6), [])


func test_native_event_and_random_drops() -> void:
	var data := _drop_catalog(0, 0)
	var event := func(_id: int) -> int: return 1001
	var reward := Settlement.create(_won(1), _progress(), data, _rolls([99, 99, 99, 0, 20]), false, event)
	assert_eq(reward.items.map(func(item: Dictionary): return item.id), [1001, 3000])
	var progress := _progress()
	reward = Settlement.create(_won(), progress, data, _rolls(), false, event)
	assert_eq(reward.items.map(func(item: Dictionary): return item.count), [1, 1, 1])
	assert_eq(reward.apply(progress).items, [1001, 1001, 1001])


func test_native_pending_mastery_consumed_once() -> void:
	var progress := _progress()
	var reward := Settlement.create(_won(), progress, _catalog, _rolls())
	reward.mastery_experience.fill(7)
	reward.apply(progress)
	assert_eq(reward.mastery_experience, [0, 0, 0, 0, 0, 0])
	reward.apply(progress)
	assert_eq(progress.parameter.development.masteryExperience, [7, 7, 7, 7, 7, 7])
	var battle := _won()
	battle.balls[3].hp = 0
	battle.balls[4].hp = 0
	var next := Settlement.create(battle, progress, _catalog, _rolls())
	assert_eq(next.mastery_experience, [0, 0, 0, 80, 0, 0])


func test_native_food_warning_threshold() -> void:
	for remaining in [19, 20]:
		var progress := _progress()
		progress.monsters[0].food = remaining + 5
		progress.monsters[1].food = 1
		var battle := _won()
		battle.balls[4].hp = 0
		var reward := Settlement.create(battle, progress, _catalog, _rolls())
		reward.apply(progress)
		assert_eq(reward.minimum_food, remaining)
		assert_eq(reward.minimum_food < Settlement.LOW_FOOD_LIMIT, remaining == 19)


func test_native_hp_recovery_rounding() -> void:
	var data := Fixtures.battle_catalog()
	# 10 级、流派 1 级，HP 基值 100，装备再增加 1%。
	data.monster(49).ability_inputs[4] = 6
	data.monster(49).attribute_inputs[4] = 0
	data.item(2025).detail_slots[8] = 1
	for hp in [40, 90]:
		var progress := _progress()
		progress.monsters[0].brainCurrent = 0
		progress.monsters[0].nativeArguments[3] = 25
		progress.monsters[0].hp = hp
		var battle := _won()
		battle.balls[3].passives[56] = 50
		var reward := Settlement.create(battle, progress, data, _rolls())
		reward.apply(progress)
		assert_eq(progress.monsters[0].hp, 90 if hp == 40 else 101)


func test_native_guild_win_floor() -> void:
	const Guild = preload("res://game/field/guild/guild_battle/guild_battle.gd")
	for rank in [1, 2, 99]:
		for mode in range(3, 10):
			var progress := _progress()
			progress.guildCode = rank
			var battle := _won()
			battle.kind = mode
			battle.balls[4].hp = 0
			progress.monsters[1].hp = 0
			Settlement.create(battle, progress, _catalog, _rolls()).apply(progress)
			assert_true(Guild.apply_win(progress, mode).ok)
			assert_eq(progress.guildCode, maxi(rank - 1, 1) if mode == 3 else rank)
			assert_eq(progress.monsters[1].hp, battle.balls[4].max_hp)


func test_native_party_rebind_skips_missing() -> void:
	for empty in [-1, 3, 4, 5]:
		var battle := _won()
		var old := _progress()
		battle.bind_party(old, old.partyOrder)
		if empty >= 0:
			battle.balls[empty] = {}
		var next := old.duplicate(true)
		battle.bind_party(next, next.partyOrder)
		for slot in 3:
			next.monsters[slot].feel = 100 + slot
			if slot + 3 == empty:
				assert_true(battle.balls[empty].is_empty())
			else:
				assert_eq(battle.presentation_balls()[slot + 3].feel, 100 + slot)
				assert_eq(old.monsters[slot].feel, 50)


const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Driver = preload("res://game/field/runtime/story_battle/story_battle.gd")
const World = preload("res://game/field/world_resources/world_resources.gd")


func _story() -> Story:
	var world := World.new()
	assert_true(world.initialize(AssetCatalog))
	return Story.new(world, Story.initial_progress(0, 2), Driver, func(limit: int) -> int: return 22 % limit)


func test_native_quest_kill_order() -> void:
	var story := _story()
	var quests := story.quest_log()
	var table := AssetCatalog.load_quest_table()
	assert_true(quests.accept(table, 39))
	assert_true(quests.accept(table, 1, QuestLog.CONTEXT_GUILD))
	var reported := []
	story.notice_sink = func(kind: String, effect: Dictionary):
		if kind == "quest-progress":
			reported.append(effect.questId)
	var battle := _won()
	battle.balls[0].species = 91
	battle.balls[1] = {}
	battle.balls[2].species = 1
	story.combat = battle
	var reward := Settlement.create(battle, story.progress, AssetCatalog.load_gameplay_catalog(), _rolls())
	story.apply_battle_settlement(reward)
	assert_eq(reported, [1, 39])
	story.dispose()


class BoxWorld extends Resource:
	var coordinate := 99

	func column(_map: int) -> int:
		return coordinate


func test_native_box_drop_switch() -> void:
	const Rules = preload("res://game/field/map/world_map_rules/world_map_rules.gd")
	var story := _story()
	var world := BoxWorld.new()
	for value in [99, 100]:
		world.coordinate = value
		var drop := story.draw_box_drop(Rules.interior(world, 0))
		assert_eq([drop.item.id, drop.item.count], [1003, 5] if value == 99 else [7020, 1])
	story.dispose()


func test_native_capture_obtained() -> void:
	const Acquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
	const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
	var story := _story()
	story.notice_sink = func(_kind: String, _effect: Dictionary): pass
	var enemy := Battle.make_ball(_catalog, [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var battle := Battle.new([enemy, {}, {}], [enemy.duplicate(true), {}, {}],
		func(_limit: int) -> int: return 0)
	battle.actor = 3
	battle.allow_flee = true
	battle.hero_level = 10
	battle.balls[0].hp = 1
	battle.balls[0].sp = 0
	var outcome := battle.capture({"id": 5000, "type": 5, "index": 0}, 0,
		func(_id: int, _count: int) -> bool: return true)
	assert_true(outcome.caught)
	var reward: Dictionary = outcome.record
	var before: int = story.progress.monsters.size()
	assert_eq(story.capture_monster(reward), Acquisition.Outcome.OBTAINED)
	assert_eq(story.progress.monsters.size(), before + 1)
	var data := Menu.native_member_details(story.progress, AssetCatalog.load_gameplay_catalog(), before)
	assert_true(data.ok)
	assert_eq([data.ball.hp, data.ball.sp], [data.ball.max_hp, data.ball.max_sp])
	story.dispose()


func test_native_challenge_drop_rotation() -> void:
	const Challenge = preload("res://game/save/battle_challenge/battle_challenge.gd")
	var now := 2000000000
	var day := Story.island_day(now)
	for raw in [0, 14, 15]:
		var progress := Story.initial_progress(0, 0)
		assert_true(Challenge.start(progress, "a".repeat(32), "01123456789", now, day, 0).ok)
		progress[Challenge.KEY].wins = 9
		var result := Challenge.finish(progress, "win", now, day, _rolls([raw]))
		assert_eq(result.reward, [26000, 20000] if raw == 14 else [7000, 5])
