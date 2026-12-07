extends "res://tests/unit/gut_case.gd"

const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")


func test_skill_configuration_comes_from_species_table() -> void:
	assert_eq(BattleActionProfile.skill_target_flags(62), 65, "觉醒状态不改变物种目标标志")
	assert_eq(BattleActionProfile.skill_target_flags(32), 34, "读取单体友方目标标志")
	assert_eq(BattleActionProfile.skill_target_flags(4), 66, "读取全体友方目标标志")
	assert_eq(BattleActionProfile.skill_target_flags(42), 33, "无回调时使用原生默认值")
	var monster: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(42)
	var profile := monster.battle_profile
	monster.battle_profile = {}
	var original: String = AssetCatalog.battle_species_file
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_override.tres"
	assert_eq(BattleActionProfile.skill_target_flags(42), 66, "读取替换表中的目标标志")
	monster.battle_profile = profile
	AssetCatalog.battle_species_file = original


func test_invalid_skill_configuration_is_reported() -> void:
	var table := BattleSpeciesTable.new()
	table.species = {42: {"skill_target_flags": 0}}
	assert_eq(table.skill_configuration_error(), "Invalid skill target flags: 42")
	table.species = {42: {"skill_target_flags": true}}
	assert_eq(table.skill_configuration_error(), "Invalid skill target flags: 42")
	var monster: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(42)
	var profile := monster.battle_profile
	monster.battle_profile = {}
	var original: String = AssetCatalog.battle_species_file
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_invalid.tres"
	assert_false(BattleSpeciesTable.has(42), "加载时拒绝无效的技能配置")
	assert_push_error("Invalid skill target flags: 42")
	monster.battle_profile = profile
	AssetCatalog.battle_species_file = original


func test_monster_definition_supplies_battle_profile() -> void:
	var monsters: Array[MonsterDefinition] = AssetCatalog.load_gameplay_catalog().monsters
	var monster := MonsterDefinition.new()
	monster.id = 1998
	var original_path: String = AssetCatalog.battle_species_file
	BattleSpeciesTable.has(42)
	var segment := {"animation": 14, "hits": [], "clones": []}
	monster.battle_profile = {"attack": [segment], "skill": [segment], "status": 17,
		"skill_target_flags": 65}
	var awakened_segment := {"animation": 15, "hits": [], "clones": []}
	monster.awakened_data = {"battle_profile": {"attack": [awakened_segment], "skill": [awakened_segment],
		"status": 21, "skill_target_flags": 34}}
	monsters.append(monster)
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_override.tres"
	assert_true(BattleActionProfile.has(1998), "新物种不需要修改集中式战斗表")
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
	AssetCatalog.battle_species_file = original_path
	BattleSpeciesTable.has(42)


func test_invalid_monster_battle_profile_is_rejected() -> void:
	assert_eq(BattleSpeciesTable.profile_configuration_error(42, {"attack": []}),
		"Invalid battle profile: 42")
	assert_eq(BattleSpeciesTable.profile_configuration_error(1000,
		{"attack": [], "skill": [], "status": 0}), "Invalid battle profile: 1000")
	assert_eq(BattleSpeciesTable.profile_configuration_error(42,
		{"attack": [], "skill": [], "status": 0}), "Invalid battle profile: 42")
	var invalid_segment := {"animation": 14, "hits": [{"frame": 1}], "clones": []}
	assert_eq(BattleSpeciesTable.profile_configuration_error(42,
		{"attack": [invalid_segment], "skill": [invalid_segment], "status": 0}),
		"Invalid battle profile: 42", "拒绝缺少必需字段的命中记录")
	var segment := {"animation": 14, "hits": [], "clones": []}
	assert_eq(BattleSpeciesTable.profile_configuration_error(42,
		{"attack": [segment], "skill": [segment], "status": 0, "animation_actions": {"22": -1}}),
		"Invalid battle animation actions: 42")


func test_invalid_awakened_profile_cannot_use_cached_data() -> void:
	var monster: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(42)
	var original := monster.awakened_data
	var profile: Dictionary = monster.battle_profile.duplicate(true)
	profile["skill_target_flags"] = 0
	monster.awakened_data = {"battle_profile": profile}
	var original_path: String = AssetCatalog.battle_species_file
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_override.tres"
	assert_false(BattleActionProfile.has(42))
	assert_push_error("Awakened Invalid skill target flags: 42")
	monster.awakened_data = original
	AssetCatalog.battle_species_file = original_path
	assert_true(BattleActionProfile.has(42))


func test_table_follows_configured_content_path() -> void:
	var monster: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(42)
	var profile := monster.battle_profile
	monster.battle_profile = {}
	var original: String = AssetCatalog.battle_species_file
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_override.tres"
	assert_eq(BattleSpeciesTable.status(42), 7, "使用配置的内容表")
	monster.battle_profile = profile
	AssetCatalog.battle_species_file = original
	assert_true(BattleSpeciesTable.has(99), "恢复原表后不再使用旧缓存")


func test_table_excludes_unlisted_monsters() -> void:
	var monsters: Array[MonsterDefinition] = AssetCatalog.load_gameplay_catalog().monsters
	var excluded := AssetCatalog.load_gameplay_catalog().monster(42)
	var original: String = AssetCatalog.battle_species_file
	var index := monsters.find(excluded)
	monsters.remove_at(index)
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_override.tres"
	assert_false(BattleSpeciesTable.has(42))
	monsters.insert(index, excluded)
	AssetCatalog.battle_species_file = original
	BattleSpeciesTable.has(42)


func test_legacy_suite() -> void:
	# 132 支 `Battle_Monster_00NN_procCurr` 全部导出；1–131 是 `item_mon.dat` 里存在的物种。
	var missing: Array = []
	for species in range(1, 132):
		if not BattleSpeciesTable.has(species):
			missing.append(species)
	assert_eq(missing, [], "每个物种都有动作分段")
	# 样本：物种 86 的技能是 8 段连击（`Battle_Monster_0086_procCurr` 的 `switch (n13 - 7)`），
	# 帧号与百分比照搬 switch 的 case。
	var hits: Array = BattleSpeciesTable.segments(86, true)[0]["hits"]
	assert_eq(hits.map(func(hit: Dictionary) -> Array:
		return [int(hit["frame"]), int(hit["percent"])]),
		[[7, 12], [9, 14], [11, 16], [13, 20], [20, 25], [22, 30], [24, 50], [26, 100]],
		"物种 86 的连击帧与比率")
	assert_false(BattleSpeciesTable.has(1099), "未登记的大 ID 不能映射到旧物种")
