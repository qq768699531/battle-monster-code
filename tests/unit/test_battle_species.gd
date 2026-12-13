extends "res://tests/unit/gut_case.gd"

const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")


func test_skill_configuration_comes_from_species_definitions() -> void:
	assert_eq(BattleActionProfile.skill_target_flags(62), 65, "觉醒状态不改变物种目标标志")
	assert_eq(BattleActionProfile.skill_target_flags(32), 34, "读取单体友方目标标志")
	assert_eq(BattleActionProfile.skill_target_flags(4), 66, "读取全体友方目标标志")
	assert_eq(BattleActionProfile.skill_target_flags(42), 33, "无回调时使用原生默认值")


func test_invalid_skill_configuration_is_reported() -> void:
	var segment := {"animation": 14, "hits": [], "clones": []}
	var profile := {"attack": [segment], "skill": [segment], "status": 0, "skill_target_flags": 0}
	assert_eq(BattleActionProfile.profile_configuration_error(42, profile),
		"Invalid skill target flags: 42")
	profile["skill_target_flags"] = true
	assert_eq(BattleActionProfile.profile_configuration_error(42, profile),
		"Invalid skill target flags: 42")


func test_monster_definition_supplies_battle_profile() -> void:
	var monsters: Array[MonsterDefinition] = AssetCatalog.load_gameplay_catalog().monsters
	var monster := MonsterDefinition.new()
	monster.id = 1998
	var segment := {"animation": 14, "hits": [], "clones": []}
	monster.battle_profile = {"attack": [segment], "skill": [segment], "status": 17,
		"skill_target_flags": 65}
	var awakened_segment := {"animation": 15, "hits": [], "clones": []}
	monster.awakened_data = {"battle_profile": {"attack": [awakened_segment], "skill": [awakened_segment],
		"status": 21, "skill_target_flags": 34}}
	monsters.append(monster)
	assert_true(BattleActionProfile.has(1998), "直接从新增物种定义读取战斗行为")
	assert_eq(BattleActionProfile.status(1998), 17, "物种定义提供战斗行为")
	assert_eq(BattleActionProfile.skill_target_flags(1998), 65, "完整物种号查询目标标志")
	assert_eq(BattleActionProfile.status(1998, true), 21, "觉醒形态使用独立技能配置")
	assert_eq(BattleActionProfile.skill_target_flags(1998, true), 34, "觉醒形态使用独立目标标志")
	assert_eq(BattleActionProfile.clip_actions(1998, true), [AniAction.Clip.SKILL],
		"预载使用觉醒形态的动作")
	assert_eq(BattleActionProfile.status(42, true), BattleActionProfile.status(42),
		"没有觉醒配置时沿用普通形态")
	assert_false(BattleActionProfile.has(998), "不同物种不能因取模而混淆")
	monsters.erase(monster)


func test_invalid_monster_battle_profile_is_rejected() -> void:
	assert_eq(BattleActionProfile.profile_configuration_error(42, {"attack": []}),
		"Invalid battle profile: 42")
	assert_eq(BattleActionProfile.profile_configuration_error(1000,
		{"attack": [], "skill": [], "status": 0}), "Invalid battle profile: 1000")
	assert_eq(BattleActionProfile.profile_configuration_error(42,
		{"attack": [], "skill": [], "status": 0}), "Invalid battle profile: 42")
	var invalid_segment := {"animation": 14, "hits": [{"frame": 1}], "clones": []}
	assert_eq(BattleActionProfile.profile_configuration_error(42,
		{"attack": [invalid_segment], "skill": [invalid_segment], "status": 0}),
		"Invalid battle profile: 42", "拒绝缺少必需字段的命中记录")
	var segment := {"animation": 14, "hits": [], "clones": []}
	assert_eq(BattleActionProfile.profile_configuration_error(42,
		{"attack": [segment], "skill": [segment], "status": 0, "animation_actions": {"22": -1}}),
		"Invalid battle animation actions: 42")


func test_invalid_awakened_profile_cannot_use_cached_data() -> void:
	var monster: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(42)
	var original := monster.awakened_data
	var profile: Dictionary = monster.battle_profile.duplicate(true)
	profile["skill_target_flags"] = 0
	monster.awakened_data = {"battle_profile": profile}
	_clear_profile_cache()
	assert_false(BattleActionProfile.has(42))
	assert_push_error("Awakened Invalid skill target flags: 42")
	monster.awakened_data = original
	_clear_profile_cache()
	assert_true(BattleActionProfile.has(42))


func test_profile_updates_follow_the_monster_definition() -> void:
	var monster: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(42)
	var original := monster.battle_profile
	var updated: Dictionary = original.duplicate(true)
	updated["skill_target_flags"] = 66
	monster.battle_profile = updated
	assert_eq(BattleActionProfile.skill_target_flags(42), 66, "查询直接读取物种定义")
	monster.battle_profile = original


func test_profiles_exclude_unlisted_monsters() -> void:
	var monsters: Array[MonsterDefinition] = AssetCatalog.load_gameplay_catalog().monsters
	var excluded := AssetCatalog.load_gameplay_catalog().monster(42)
	var index := monsters.find(excluded)
	monsters.remove_at(index)
	assert_false(BattleActionProfile.has(42))
	monsters.insert(index, excluded)
	assert_true(BattleActionProfile.has(42))


func test_every_monster_has_a_valid_battle_profile() -> void:
	var monsters: Array[MonsterDefinition] = AssetCatalog.load_gameplay_catalog().monsters
	for monster: MonsterDefinition in monsters:
		assert_eq(BattleActionProfile.profile_configuration_error(monster.id, monster.battle_profile), "",
			"物种 %d 的战斗配置有效" % monster.id)


func test_species_profiles_cover_registered_ids_and_multihit_timing() -> void:
	# 132 支 `Battle_Monster_00NN_procCurr` 全部导出；1–131 是 `item_mon.dat` 里存在的物种。
	var missing: Array = []
	for species in range(1, 132):
		if not BattleActionProfile.has(species):
			missing.append(species)
	assert_eq(missing, [], "每个物种都有动作分段")
	# 样本：物种 86 的技能是 8 段连击（`Battle_Monster_0086_procCurr` 的 `switch (n13 - 7)`），
	# 帧号与百分比照搬 switch 的 case。
	var hits: Array = BattleActionProfile.segments(86, true)[0]["hits"]
	assert_eq(hits.map(func(hit: Dictionary) -> Array:
		return [int(hit["frame"]), int(hit["percent"])]),
		[[7, 12], [9, 14], [11, 16], [13, 20], [20, 25], [22, 30], [24, 50], [26, 100]],
		"物种 86 的连击帧与比率")
	assert_false(BattleActionProfile.has(1099), "未登记的大 ID 不能映射到其他物种")


func _clear_profile_cache() -> void:
	BattleActionProfile._cached_gameplay = null
	BattleActionProfile._cached_monster_count = -1
	BattleActionProfile._definitions_by_id.clear()
