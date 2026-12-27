extends "res://tests/unit/gut_case.gd"

const Wild = preload("res://game/field/encounters/wild_encounters/wild_encounters.gd")
const WildSkillTables = preload("res://game/field/encounters/wild_skill_tables/wild_skill_tables.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
const EncounterRules = preload("res://game/field/encounters/encounter_rules/encounter_rules.gd")
const EncounterDefinition = preload("res://engine/data/encounter_definition/encounter_definition.gd")
const EncounterWeights = preload("res://game/field/encounters/encounter_weights/encounter_weights.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Settlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")
const ItemEffect = preload("res://game/battle/combat/item_effect/item_effect.gd")


class DynamicStory extends RefCounted:
	var catalog: GameplayData
	var encounter_level := 0
	var encounter_awakening_percent := 5
	var encounter_pool: Array = []
	var map := {"id": 97}
	var progress := {"parameter": {"level": 1, "development": {"growth": [1, 1, 1, 1, 1, 1]}},
		"partyOrder": [], "monsters": []}

	func _init(data: GameplayData) -> void:
		catalog = data

	func _gameplay() -> GameplayData:
		return catalog

	func _player_level() -> int:
		return 25

	func map_standard_progress() -> Dictionary:
		return {"level": 25}

	func _roll(_limit: int) -> int:
		return 0


func _monster(point: Vector2, state: int = 5) -> Dictionary:
	return {"id": 10024, "species": 24, "x": point.x / 16, "y": point.y / 16,
		"action": state, "direction": 32, "emotion": null,
		"wild": {"home": point, "target": point + Vector2(30, 0), "state": state,
			"idle": 0.0, "idle_seconds": 0.4}}


func test_wild_contact_boundary_and_pursuit() -> void:
	var terrain := {"width_tiles": 50, "height_tiles": 50, "cell_flags": []}
	for y in 50:
		terrain.cell_flags.append([])
		for x in 50:
			terrain.cell_flags[y].append(0)
	var random := func(_limit: int) -> int: return 0
	var hero := Vector2(200, 200)
	var monster := _monster(hero + Vector2(24, 5))
	assert_true(Wild.contact([monster], hero).is_empty(), "strict squared contact boundary 601")
	monster.y = 203.0 / 16.0
	assert_true(Wild.contact([monster], hero) == monster, "contact inside native 600 threshold")
	monster = _monster(hero + Vector2(60, 0))
	Wild.advance([monster], terrain, hero, 0.05, random)
	assert_true(monster.wild.state == 7 and monster.emotion == 7 and
		is_equal_approx(monster.x * 16, 256), "nearby monster alerts and pursues at 4px/50ms")


func test_bind_keeps_spawn_homes_and_unique_actor_ids() -> void:
	var actors := [
		{"id": 10024, "species": 24, "x": 1, "y": 2},
		{"id": 10024, "species": 24, "x": 3, "y": 4},
	]
	var spawns := [{"tile_x": 5, "tile_y": 6}, {"tile_x": 7, "tile_y": 8}]
	Wild.bind(actors, spawns, AssetCatalog)
	assert_eq([actors[0].wild.home, actors[1].wild.home], [Vector2(80, 96), Vector2(112, 128)])
	assert_ne(actors[0].id, actors[1].id)


func test_wild_skill_rarity_boundaries() -> void:
	var books := WildSkillTables.new()
	books.books = [[[10], [20], [30]]]
	for rarity in [79, 80, 94, 95]:
		var rolls := [rarity, 0]
		var roll := func(_limit: int) -> int: return rolls.pop_front()
		var expected := 20
		if rarity < 80:
			expected = 10
		elif rarity >= 95:
			expected = 30
		assert_eq(Wild._roll_skill(books, 0, roll), expected)
		assert_true(rolls.is_empty())


func test_wild_skill_table_validation_rejects_invalid_ids() -> void:
	var tables := WildSkillTables.new()
	tables.books = [[[0], [1], [2]], [[0], [1], [2]], [[0], [1], [2]], [[0], [1], [2]]]
	assert_eq(tables.validation_error(), "")
	for invalid: Variant in [-1, ItemKind.ID_SCALE, "1"]:
		tables.books[3][2] = [invalid]
		assert_eq(tables.validation_error(), "野怪技能编号无效")


## 原生 `Map_mifLOAD` 的动态池（97–121 号图）：按玩家等级取权重行，
## 每一档稀有度随机取一只该稀有度的物种。
func test_dynamic_level_boundaries_without_battle() -> void:
	var catalog: GameplayData = Fixtures.data({
		"encounters": {
			97: {"mode": "native-dynamic-unimplemented", "world_level": 0},
			1: {"world_level": 40},
		},
	})
	var dynamic: EncounterDefinition = catalog.encounter(97)
	var fixed: EncounterDefinition = catalog.encounter(1)
	assert_eq(EncounterRules.resolved_world_level(dynamic, 25), 25)
	assert_eq(EncounterRules.resolved_world_level(fixed, 25), 40)
	assert_eq(EncounterRules.dynamic_monster_level(dynamic, 0), 5)
	assert_eq(EncounterRules.dynamic_monster_level(dynamic, 100), 85)


func test_dynamic_pool() -> void:
	var catalog: GameplayData = Fixtures.data({
		"monsters": [
			{"id": 0, "attribute_entry": 0}, {"id": 1, "attribute_entry": 1},
			{"id": 2, "attribute_entry": 2}, {"id": 3, "attribute_entry": 3},
			{"id": 4, "attribute_entry": 4}, {"id": 5, "attribute_entry": 5},
		],
		"encounters": {97: {"mode": "native-dynamic-unimplemented", "world_level": 0}},
	})
	var encounter: EncounterDefinition = catalog.encounter(97)
	var pool: Array = EncounterRules.dynamic_pool(catalog, encounter, 25,
		func(_limit: int) -> int: return 0)
	assert_eq(pool.map(func(entry: EncounterEntry) -> int: return entry.weight),
		[32, 35, 30, 2, 1], "player level 25 uses the row-2 rarity weights")
	assert_eq(pool.map(func(entry: EncounterEntry) -> int: return entry.species),
		[0, 1, 2, 3, 4], "each non-zero rarity column picks its own grade")
	assert_eq(EncounterRules.dynamic_monster_level(encounter, 25), 20,
		"dynamic monster level uses the resolved level row")
	var original: EncounterWeights = AssetCatalog.encounter_weights as EncounterWeights
	AssetCatalog.encounter_weights = Resource.new()
	assert_eq(EncounterRules.weight_error(), "动态遭遇权重表未配置或类型无效",
		"拒绝非遭遇权重类型的资源")
	AssetCatalog.encounter_weights = original
	var changed := original.duplicate(true) as EncounterWeights
	changed.rows[2] = [0, 0, 0, 0, 0, 7]
	AssetCatalog.encounter_weights = changed
	var custom: Array = EncounterRules.dynamic_pool(catalog, encounter, 25,
		func(_limit: int) -> int: return 0)
	assert_eq([custom[0].species, custom[0].weight], [5, 7], "遭遇池使用内容配置的权重")
	changed.rows[2] = [0, 0, 0, 0, 0, 0]
	assert_true(EncounterRules.dynamic_pool(catalog, encounter, 25,
		func(_limit: int) -> int: return 0).is_empty())
	assert_push_error("动态遭遇权重行为空")
	assert_null(Wild.battle_entry(DynamicStory.new(catalog), {"species": 0}),
		"无法重建遭遇池时拒绝开战")
	assert_push_error("动态遭遇权重行为空")
	AssetCatalog.encounter_weights = original


func test_wild_skill_tables_are_configurable_and_invalid_tables_stop_battle() -> void:
	var original: Resource = AssetCatalog.wild_skill_tables
	var changed := original.duplicate(true)
	changed.books[0][0] = [3]
	changed.books[0][2] = [23]
	AssetCatalog.wild_skill_tables = changed
	assert_eq(Wild._roll_skill(changed, 0, func(limit: int) -> int: return limit - 1), 23,
		"野怪技能从内容配置的概率档抽取")
	var story := DynamicStory.new(Fixtures.battle_catalog())
	var entry := EncounterEntry.new()
	entry.species = 49
	entry.weight = 1
	story.encounter_pool = [entry]
	var battle := Wild.battle_entry(story, {"species": 49})
	assert_eq(battle.balls[0].native_arguments[6], 3, "开战时使用内容配置的野怪技能")
	changed.books[0][2].clear()
	assert_null(Wild.battle_entry(DynamicStory.new(Fixtures.battle_catalog()), {"species": 49}))
	assert_push_error("野怪技能表为空")
	AssetCatalog.wild_skill_tables = original


func _wild_story() -> DynamicStory:
	var story := DynamicStory.new(AssetCatalog.load_gameplay_catalog())
	var entry := EncounterEntry.new()
	entry.species = 49
	entry.weight = 1
	story.encounter_pool = [entry]
	story.progress.monsters = [{"species": 49, "nativeArguments": [49, 1, 0, -1, 0],
		"nickname": 0, "hp": 10, "sp": 1, "experience": 0}]
	story.progress.partyOrder = [0]
	return story


func test_awakened_wild_target_shows_awakened_body_and_yellow_name() -> void:
	var story := _wild_story()
	story.map.id = 1
	var battle := Wild.battle_entry(story, {"species": 49})
	var shown: Array[Dictionary] = battle.presentation_balls()
	# 战斗快照以当前觉醒状态为准，显示目标无需建球参数。
	shown[0].erase("native_arguments")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var scene: Control = preload("res://game/battle/field/field.tscn").instantiate()
	viewport.add_child(scene)
	scene.configure(AssetCatalog)
	var poses: Array[Dictionary] = []
	for ball in shown:
		poses.append({"action": AniAction.Clip.IDLE})
	var auxiliary: Array[Dictionary] = []
	scene.present(shown, poses, auxiliary, -1, "target", 3, 0, [0])
	var enemy: Control = scene.scene_motion_targets(shown)[0]
	assert_eq(enemy.battle_pose.monster.playback_state().identity, "mon2/m_b_049_2")
	await wait_seconds(0.2)
	RenderingServer.force_draw(false)
	# 目标条在 Hud/TargetInfo 的 26–49 行，等级与名字分别着色。
	var banner := viewport.get_texture().get_image().get_region(Rect2i(0, 26, 400, 24))
	var yellow := 0
	for y in banner.get_height():
		for x in banner.get_width():
			if banner.get_pixel(x, y) == Color.YELLOW:
				yellow += 1
	assert_gt(yellow, 0, "觉醒目标的名称为黄色")


func test_awakened_capture_uses_encounter_map_even_on_own_island() -> void:
	var story := _wild_story()
	var spent := []
	var consume := func(id, _amount):
		spent.append(id)
		return true
	var ultimate := {"id": 7030, "type": 7, "index": 30}
	# DynamicStory 的零点掷骰会生成觉醒目标，两场都从本地地图进入。
	story.map.id = 1
	var field := Wild.battle_entry(story, {"species": 49})
	field.actor = 3
	var refused: Dictionary = field.capture(ultimate, 0, consume)
	assert_eq([refused.ok, refused.block, spent.size(), field.turns],
		[false, Battle.CaptureBlock.ISLAND_ONLY, 0, 0])
	story.map.id = 97
	var island := Wild.battle_entry(story, {"species": 49})
	island.actor = 3
	var caught: Dictionary = island.capture(ultimate, 0, consume)
	assert_eq([caught.caught, caught.record.nativeArguments[2], spent], [true, 1, [7030]])


func test_mixed_passives_survive_wild_rebuild_and_settlement() -> void:
	var catalog := Fixtures.battle_catalog()
	catalog.passives.append(Fixtures.passive({"id": 180, "effect": 20, "base": 50}))
	catalog.passives.append(Fixtures.passive({"id": 181, "effect": 23, "base": 25}))
	var story := DynamicStory.new(catalog)
	var enemy_skill := Wild._roll_skill(AssetCatalog.wild_skill_tables, 0, story._roll)
	if catalog.passive(enemy_skill) == null:
		catalog.passives.append(Fixtures.passive({"id": enemy_skill, "effect": 1, "base": 10}))
	story.progress.parameter["moneyBalance"] = 400
	story.progress.parameter.development.growth = [2, 3, 4, 5, 6, 7]
	story.progress["inventory"] = {"4180": 1, "4181": 1}
	story.progress.monsters = [{"species": 49, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "hp": 40, "sp": 1, "experience": 0}]
	story.progress.partyOrder = [0]
	for id in [180, 181]:
		var book := {"id": 4000 + id, "detail_slots": [0, 0, 0]}
		assert_eq(Menu.mix_item(story.progress, book, 0, catalog).code, ItemEffect.Code.MIX_DONE)
	var entry := EncounterEntry.new()
	entry.species = 49
	entry.weight = 1
	story.encounter_pool = [entry]
	var battle := Wild.battle_entry(story, {"species": 49})
	var member: Dictionary = battle.balls[3]
	assert_eq(int(battle.kind), 2)
	var island := Wild.battle_entry(story, {"species": 49}, true)
	assert_eq(int(island.kind), 10)
	assert_eq([island.balls[3].hp, island.balls[3].sp], [40, 1])
	assert_eq([member.hp, member.sp], [40, 1], "普通准备不套用公会战全恢复")
	assert_eq(member.passive_slots.slice(0, 2), [[180, 1], [181, 1]], "重建后保留合成槽")
	assert_eq([member.passives[20], member.passives[23]], [50, 25], "战斗效果表保留两个技能")
	var field: Dictionary = Menu.native_member_details(story.progress, catalog, 0).ball
	var expected := Battle.make_ball(catalog, [49, 10, 2 + int(member.attribute), 0, 0, 0, 0, 0, -1, -1],
		0, member.passive_slots)
	assert_eq(field.stats, expected.stats, "野外面板按对应属性的流派等级计算六项数值")
	assert_eq([member.stats, member.max_hp, member.max_sp], [field.stats, field.max_hp, field.max_sp])
	var without := Battle.make_ball(catalog, member.native_arguments, int(member.nickname))
	assert_true(member.max_hp > without.max_hp, "生命上限被动实际改变战斗数值")
	var settlement: BattleSettlement = Settlement.create(battle, story.progress, catalog, func(limit: int) -> int: return limit - 1)
	var base: int = settlement.rows[0].experience_gain
	assert_eq(settlement.rows[1].experience_gain, base + (base * 25 + 99) / 100,
		"合成的经验被动作用于精灵结算")


## 缺记录时的降级球不能让 `nickname` 保持 -1：原生 `Ball_stdSet` 对负数
## `nickname_code` 写的是 `EFC_mainGetRAND() % 7`，所以落下来的性格必须落在 0..6，
## 否则 `Battle.make_ball` 会报告无效性格。
func test_unknown_ball_nickname() -> void:
	var catalog: GameplayData = Fixtures.data({"monsters": [{"id": 24, "attribute_group": 3}]})
	var species: MonsterDefinition = catalog.monster(24)
	var roll := func(limit: int) -> int: return limit - 1
	var unspecified: Dictionary = Wild._unknown_ball(
		species, 24, 5, Battle.NICKNAME_UNSPECIFIED, roll, false)
	assert_eq(unspecified.nickname, Battle.NICKNAMES.size() - 1,
		"neither record nor caller supplies a personality: Ball_stdSet rolls rand()%7")
	var record_personality := Battle.NICKNAMES.size() - 2
	var recorded: Dictionary = Wild._unknown_ball(species, 24, 5, record_personality, roll, true)
	assert_eq(recorded.nickname, record_personality, "the record's own personality is kept as-is")
	assert_eq([unspecified.feel_state, recorded.feel_state],
		[ItemEffect.FeelState.NORMAL, ItemEffect.FeelState.AWAKENED], "降级球保留觉醒状态")
