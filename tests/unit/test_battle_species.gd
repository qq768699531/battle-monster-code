extends "res://tests/unit/gut_case.gd"

const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")


func test_skill_configuration_comes_from_species_table() -> void:
	assert_false(BattleActionProfile.skill_selects_target(1062), "变体共享基础物种目标选择")
	assert_eq(BattleActionProfile.skill_cooldown(62), 2, "内容设置特殊冷却")
	assert_true(BattleActionProfile.skill_selects_target(42), "未配置时选择目标")
	assert_eq(BattleActionProfile.skill_cooldown(42), 1, "未配置时冷却一步")
	var original: String = AssetCatalog.battle_species_file
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_override.tres"
	assert_false(BattleActionProfile.skill_selects_target(42), "读取替换表中的目标选择")
	assert_eq(BattleActionProfile.skill_cooldown(42), 3, "可替换冷却")
	AssetCatalog.battle_species_file = original


func test_invalid_skill_configuration_is_reported() -> void:
	var table := BattleSpeciesTable.new()
	table.species = {42: {"skill_cooldown": 0}}
	assert_eq(table.skill_configuration_error(), "Invalid skill cooldown: 42")
	table.species = {42: {"skill_select_target": 1}}
	assert_eq(table.skill_configuration_error(), "Invalid skill target selection: 42")
	var original: String = AssetCatalog.battle_species_file
	AssetCatalog.battle_species_file = "res://tests/unit/battle_species_invalid.tres"
	assert_false(BattleSpeciesTable.has(42), "加载时拒绝无效的技能配置")
	assert_push_error("Invalid skill cooldown: 42")
	AssetCatalog.battle_species_file = original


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
