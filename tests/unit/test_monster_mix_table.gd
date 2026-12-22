extends "res://tests/unit/gut_case.gd"

const MonsterMixStones = preload("res://game/growth/monster_mix/monster_mix_stones.gd")

## 合成页（`GAME_STATE_MONSTER_MIX` = 22）的数据表：`Game_Monster_Mix_Proc` 的候选判定树、
## `.rodata` 0x990CC 的属性组表和 `Game_Monster_Mix_Percent` 的品级成功率表。
## 数据由 `script\export_monster_mix.py` 生成（纯离线），取证见 `wiki\growth\monster-mix.md`。


func test_mix_table_uses_configured_content() -> void:
	var original: String = AssetCatalog.monster_mix_file
	AssetCatalog.monster_mix_file = "res://tests/unit/monster_mix_override.tres"
	assert_eq([MonsterMixTable.percent(0), MonsterMixTable.target_group(0, 0),
		MonsterMixTable.pick(2, 2, 0)], [25, 4, 1], "使用配置的合成表")
	var original_stones: Resource = AssetCatalog.monster_mix_stones
	var stones := MonsterMixStones.new()
	stones.scales = {9: 200}
	AssetCatalog.monster_mix_stones = stones
	assert_true(MonsterMix.is_stone(7009), "合成石编号由内容配置")
	assert_false(MonsterMix.is_stone(7004), "不保留未配置的旧编号")
	assert_eq(MonsterMixTable.percent(0, 9), 50, "使用配置的倍率")
	AssetCatalog.monster_mix_stones = original_stones
	AssetCatalog.monster_mix_file = ""
	assert_null(MonsterMixTable.data(), "缺少配置时显式拒绝")
	assert_push_error("Monster mix table is not configured")
	AssetCatalog.monster_mix_file = original


func test_mix_table_shape_selection_and_probability() -> void:
	var table := MonsterMixTable.data()
	assert_eq([table.percent_by_grade.size(), table.target_group_by_pair.size(),
		table.candidate_pick.size()], [6, 11, 4], "成功率 6 项、组表 11 项、判定树 4 个候选数")
	# 判定树的维度：候选数 2–5 × 主位同族数 2–5 × 序号和 0–8，共 144 格。
	var cells := 0
	for candidate_count: int in table.candidate_pick:
		for family_count: int in table.candidate_pick[candidate_count]:
			assert_eq(table.candidate_pick[candidate_count][family_count].size(), 9,
				"判定树 (%d, %d) 应覆盖和 0–8" % [candidate_count, family_count])
			cells += 1
	assert_eq(cells, 16, "判定树 4×4 个分支")
	# 关键格：候选数 2、主位同族数 4 时和 0 取候选 1（不是 0）；和 3 落进 `& 0xE` 取候选 0。
	assert_eq([MonsterMixTable.pick(2, 4, 0), MonsterMixTable.pick(2, 4, 3),
		MonsterMixTable.pick(5, 5, 8), MonsterMixTable.pick(2, 2, 3),
		MonsterMixTable.pick(6, 3, 0)],
		[1, 0, 3, MonsterMixTable.PICK_NONE, MonsterMixTable.PICK_NONE],
		"判定树关键格与超出范围的候选数")
	# 成功率：品级 0 → 90、品级 5 → 0；合成石 5 是 ×2.2（60 × 220 / 100 = 132 截到 100），
	# 合成石 4 是 ×1.7（5 × 170 / 100 = 8，整数截断）。
	assert_eq([MonsterMixTable.percent(0), MonsterMixTable.percent(5),
		MonsterMixTable.percent(1, 5),
		MonsterMixTable.percent(3, 4)],
		[90, 0, 100, 8], "品级成功率与合成石倍率")
	# 组表：0–10 各一项，越界按原生初始化值 0。
	assert_eq([MonsterMixTable.target_group(0, 0), MonsterMixTable.target_group(1, 2),
		MonsterMixTable.target_group(5, 5), MonsterMixTable.target_group(5, 6)],
		[3, 1, 1, 0], "属性组之和 → 后代属性组")


func test_m099_m102_stone_probability() -> void:
	for v in [[-1,[90,60,40,5,3,0]], [4,[100,100,68,8,5]], [5,[100,100,88,11,6]]]:
		for grade in v[1].size():
			assert_eq(MonsterMixTable.percent(grade, v[0]), v[1][grade], str([grade, v[0]]))
	assert_eq(MonsterMixTable.percent(2, MonsterMix.stone_definition_id(6005)), 40)


func test_m111_m112_mix_outcomes() -> void:
	for v in [[2,39,true,3], [2,40,false,1], [0,90,false,0]]:
		var success := MonsterMix.is_success(MonsterMixTable.percent(v[0]), v[1])
		assert_eq(success, v[2])
		assert_eq(MonsterMix.grade_after(v[0], success), v[3])


## Game_Monster_Mix_Proc:195–207 的表按字节索引，第 6 字节是 6。
func test_m113_mix_ability_bonus() -> void:
	for ability in [0, 30, 31]:
		var bonus := MonsterMix.ability_bonus(ability, 0, 10)
		assert_eq(bonus, 6 if ability == 31 else 0)
		assert_eq(MonsterMix.is_success(MonsterMixTable.percent(0) + bonus, 92), ability == 31)


## libjconvertor.so:0x990CC 的 11 项小端常量，按属性和查表。
## Game_Monster_Mix_Proc:324–655 的分支期望来自原版工具 export_monster_mix.reference_pick，
## 该函数独立转写跳转控制流。每行依次为亲本序号和 0–8 的候选下标。
func test_m115_native_candidate_mapping() -> void:
	var groups := [3,3,4,1,5,2,0,3,4,5,1]
	for first in 6:
		for second in 6:
			assert_eq(MonsterMixTable.target_group(first, second), groups[first + second])
	var expected := [
		[[0,0,1,-1,-1,-1,-1,-1,-1], [0,1,0,1,1,-1,-1,-1,-1],
			[1,0,0,0,1,1,1,-1,-1], [0,0,0,0,1,1,1,1,0]],
		[[0,1,2,-1,-1,-1,-1,-1,-1], [0,0,1,2,2,-1,-1,-1,-1],
			[2,0,0,1,1,2,2,-1,-1], [0,0,0,1,1,2,2,2,0]],
		[[0,1,2,-1,-1,-1,-1,-1,-1], [0,0,1,2,3,-1,-1,-1,-1],
			[3,0,0,1,2,3,3,-1,-1], [0,0,0,1,2,1,3,3,3]],
		[[0,1,2,-1,-1,-1,-1,-1,-1], [0,1,2,3,4,-1,-1,-1,-1],
			[0,0,1,2,3,4,4,-1,-1], [0,1,0,1,2,3,4,4,3]],
	]
	for count in range(2, 6):
		for family in range(2, 6):
			var row: Array = expected[count - 2][family - 2]
			for total in 9:
				assert_eq(MonsterMixTable.pick(count, family, total), row[total])
			# 同族亲本定义号从 1 起，属性和为 0，成功后应落到属性组下标 3 的候选。
			var catalog := GameplayData.new()
			for i in family + count:
				var definition := MonsterDefinition.new()
				definition.id = i + 1
				definition.attribute_group = 1 if i < family else 4
				definition.attribute_entry = 0 if i < family else 1
				catalog.monsters.append(definition)
			for primary in family:
				for secondary in family:
					var result := MonsterMix.resolve(catalog, catalog.monsters[primary],
						catalog.monsters[secondary], true)
					var position: int = row[primary + secondary]
					assert_eq(result.species, family + 1 + position)


func _parent(level: int, brain: int, feel: int, nickname: int, awakened: int) -> Dictionary:
	return {"species":49, "level":level, "brainCurrent":brain, "feel":feel, "nickname":nickname,
		"nativeArguments":[49,level,awakened,-1,0]}


func test_m107_m110_mix_parent_traits() -> void:
	var roll := func(limit: int) -> int: return 13 % limit
	for v in [[0,4,4], [4,0,4], [0,0,6]]:
		for states in [[0,0,0], [0,1,0], [1,0,0], [1,1,1]]:
			var child := MonsterMix.child_record(1, _parent(10,3,50,v[0],states[0]),
				_parent(13,6,53,v[1],states[1]), roll)
			assert_eq([child.level, child.brainCurrent, child.feel], [11,4,51])
			assert_eq(child.nickname, v[2])
			assert_eq(child.nativeArguments, [1,11,states[2],-1,0])


class MixProvider:
	extends RefCounted

	func load_gameplay() -> GameplayData:
		return AssetCatalog.load_gameplay_catalog()


func _mix_story() -> StoryRuntime:
	var story := StoryRuntime.new(MixProvider.new(), StoryRuntime.initial_progress(0, 0),
		preload("res://game/field/runtime/story_battle/story_battle.gd"))
	story.notice_sink = func(_kind, _effect): pass
	story.progress.monsters = [_parent(10,3,50,0,1), _parent(13,6,53,4,1)]
	story.progress.partyOrder = []
	story.progress.parameter.moneyBalance = 300
	story.progress.inventory = {"7004": 2}
	return story


func test_m106_m114_charge_once_per_result() -> void:
	var directory := "user://native-mix-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var store := preload("res://engine/data/save_store/save_store.gd").new(directory,
		Callable(StoryRuntime, "initial_progress"), Callable(StoryRuntime, "validate_progress"),
		Callable(StoryRuntime, "save_summary"))
	assert_eq(store.check_storage(), OK)
	var catalog := AssetCatalog.load_gameplay_catalog()
	for money in [199,200,300]:
		for roll in [67,68]:
			var story := _mix_story()
			story.progress.parameter.moneyBalance = money
			var parents: Array = story.progress.monsters
			for index in 2:
				parents[index].species = 53 + index
				parents[index].nativeArguments[0] = 53 + index
			var success := MonsterMix.is_success(MonsterMixTable.percent(2, 4), roll)
			var result := MonsterMix.resolve(catalog, catalog.monster(53), catalog.monster(54), success)
			assert_eq(result.grade, 3 if roll == 67 else 1)
			var species: int = result.species
			var child := MonsterMix.child_record(species, parents[0], parents[1], func(_n): return 0)
			assert_eq(story.commit_mix(0, 1, 7004, child), money >= 200)
			assert_eq(story.progress.monsters.size(), 1 if money >= 200 else 2)
			assert_eq(story.progress.inventory, {"7004": 1 if money >= 200 else 2})
			assert_eq(story.progress.parameter.moneyBalance, money - 200 if money >= 200 else 199)
			if money == 300:
				assert_eq(store.save(0, story.progress), OK)
				var saved: Dictionary = store.load_slot(0).progress
				assert_eq(saved.inventory, {"7004":1})
				assert_eq(saved.parameter.moneyBalance, 100)
				assert_eq(saved.monsters.size(), 1)
				assert_eq(saved.monsters[0].species, species)
			story.dispose()
	_cleanup(directory)


func test_m116_passive_inheritance() -> void:
	var story := _mix_story()
	var parents: Array = story.progress.monsters
	var catalog := AssetCatalog.load_gameplay_catalog()
	parents[0].passiveSlots = [[0,9],[0,0],[0,0],[0,0],[0,0],[0,0]]
	parents[1].passiveSlots = [[2,1],[0,0],[0,0],[0,0],[0,0],[0,0]]
	assert_eq(MonsterMix.inherited_passives(catalog, parents[0], parents[1]),
		[[2,1],[0,0],[0,0],[0,0],[0,0],[0,0]])
	parents[0].passiveSlots = [[0,9],[4,7],[7,5],[0,0],[0,0],[0,0]]
	parents[1].passiveSlots = [[2,1],[10,8],[0,0],[0,0],[0,0],[13,8]]
	var child := MonsterMix.child_record(1, parents[0], parents[1], func(_n): return 0)
	assert_true(story.commit_mix(0, 1, -1, child))
	assert_eq(BattleModel.member_passive_slots(story.progress.monsters[0]),
		[[2,1],[10,8],[0,0],[0,0],[0,0],[0,0]])
	story.dispose()
