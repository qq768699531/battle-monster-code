extends "res://tests/unit/gut_case.gd"

const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")


func test_skill_configuration_comes_from_species_table() -> void:
	assert_eq(BattleActionProfile.skill_target_flags(1062), 65, "变体共享基础物种目标标志")
	assert_eq(BattleActionProfile.skill_target_flags(32), 34, "读取单体友方目标标志")
	assert_eq(BattleActionProfile.skill_target_flags(4), 66, "读取全体友方目标标志")
	assert_eq(BattleActionProfile.skill_target_flags(42), 33, "无回调时使用原生默认值")
	var original: String = AssetCatalog.battle_species_file
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_override.tres"
	assert_eq(BattleActionProfile.skill_target_flags(42), 66, "读取替换表中的目标标志")
	AssetCatalog.battle_species_file = original


func test_invalid_skill_configuration_is_reported() -> void:
	var table := BattleSpeciesTable.new()
	table.species = {42: {"skill_target_flags": 0}}
	assert_eq(table.skill_configuration_error(), "Invalid skill target flags: 42")
	table.species = {42: {"skill_target_flags": true}}
	assert_eq(table.skill_configuration_error(), "Invalid skill target flags: 42")
	var original: String = AssetCatalog.battle_species_file
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_invalid.tres"
	assert_false(BattleSpeciesTable.has(42), "加载时拒绝无效的技能配置")
	assert_push_error("Invalid skill target flags: 42")
	AssetCatalog.battle_species_file = original


func test_monster_definition_supplies_battle_profile() -> void:
	var monsters: Array[MonsterDefinition] = AssetCatalog.load_gameplay_catalog().monsters
	var monster := MonsterDefinition.new()
	monster.id = 998
	var original_path: String = AssetCatalog.battle_species_file
	BattleSpeciesTable.has(42)
	var segment := {"animation": 14, "hits": [], "clones": []}
	monster.battle_profile = {"attack": [segment], "skill": [segment], "status": 17,
		"skill_target_flags": 65}
	monsters.append(monster)
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_override.tres"
	assert_true(BattleActionProfile.has(998), "新物种不需要修改集中式战斗表")
	assert_eq(BattleActionProfile.status(998), 17, "物种定义提供战斗行为")
	assert_eq(BattleActionProfile.skill_target_flags(1998), 65, "觉醒形态共享物种定义")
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


func test_table_follows_configured_content_path() -> void:
	var original: String = AssetCatalog.battle_species_file
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_override.tres"
	assert_eq(BattleSpeciesTable.status(42), 7, "使用配置的内容表")
	AssetCatalog.battle_species_file = original
	assert_true(BattleSpeciesTable.has(99), "恢复原表后不再使用旧缓存")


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
	# 觉醒变体在物种号上加 1000，共用基础物种的动作回调。
	assert_true(BattleSpeciesTable.has(1099) and
		BattleSpeciesTable.segments(1099, false) == BattleSpeciesTable.segments(99, false),
		"1099 与 99 共用分段")
