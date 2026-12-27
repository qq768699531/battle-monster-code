extends RefCounted
## 野外遭遇：野怪移动/接触判定与遭遇池的纯逻辑。
## 原生 Game_Ready_Battle_init 为被接触野怪的出生槽创建 200 帧占位对象；
## Object_procRUN 先检查计数再递减，第 201 帧由 Map_monMAKE 按地图权重重抽物种。
## 计时只在野外对象池运行且事件步号不大于 0 时推进，战斗使用另一对象池。

const EncounterRules = preload("res://game/field/encounters/encounter_rules/encounter_rules.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const WorldMapRules = preload("res://game/field/map/world_map_rules/world_map_rules.gd")
const WildSkillTables = preload("res://game/field/encounters/wild_skill_tables/wild_skill_tables.gd")
const TILE := 16.0
const CONTACT_SQUARED := 600.0
const AGGRO_SQUARED := 4000.0
const LEASH_SQUARED := 16000.0
const SPEED := 80.0
const RESPAWN_FRAMES := 200
const RESPAWN_SECONDS := FramePacing.NATIVE_FRAME_SECONDS * (RESPAWN_FRAMES + 1)


static func bind(actors: Array, spawns: Array, assets: Node) -> void:
	var index := 0
	var identities := {}
	for actor: Dictionary in actors:
		if int(actor.id) < 1000:
			continue
		if not actor.has("wild") or not actor.wild.has("home"):
			if not _bind_actor(actor, spawns, assets, index, identities):
				continue
		identities[int(actor.id)] = true
		index += 1


static func _bind_actor(actor: Dictionary, spawns: Array, assets: Node,
		index: int, identities: Dictionary) -> bool:
	var species := int(actor.get("species", int(actor.id) % 1000))
	var definition: MonsterDefinition = assets.load_gameplay_catalog().monster(species)
	if definition == null or definition.idle_frames <= 0:
		push_error("Wild species has no recorded idle animation: %d" % species)
		return false
	var idle_seconds: float = FramePacing.seconds_of_frames(definition.idle_frames)
	var home := Vector2(actor.x, actor.y) * TILE
	var spawn_index: int = int(actor.get("wild", {}).get("spawn_index", index))
	if spawn_index < spawns.size():
		home = Vector2(spawns[spawn_index].tile_x, spawns[spawn_index].tile_y) * TILE
	actor.species = species
	if identities.has(int(actor.id)):
		actor.id = 10000 + index
		while identities.has(int(actor.id)):
			actor.id += 1
	actor.wild = {"spawn_index": spawn_index, "home": home, "target": home, "state": 0,
		"idle": idle_seconds, "idle_seconds": idle_seconds}
	return true


static func contact(actors: Array, hero: Vector2) -> Dictionary:
	var nearest := {}
	var distance := CONTACT_SQUARED
	for actor: Dictionary in actors:
		if not actor.has("wild"):
			continue
		var squared := hero.distance_squared_to(Vector2(actor.x, actor.y) * TILE)
		if squared < distance:
			nearest = actor
			distance = squared
	return nearest


static func _arrive(actor: Dictionary, target: Vector2, state: int) -> void:
	actor.wild.target = target
	actor.wild.state = state
	actor.action = state


static func _emotion(actor: Dictionary, action: int) -> void:
	actor.emotion = action
	actor.emotionFrame = 0
	actor.emotionRepeats = 1
	actor.emotionRevision = int(actor.get("emotionRevision", 0)) + 1


static func _passable(terrain: Dictionary, point: Vector2) -> bool:
	var tile := Vector2i((point + Vector2(8, 8)) / TILE)
	return tile.x >= 0 and tile.y >= 0 and tile.x < terrain.width_tiles and \
		tile.y < terrain.height_tiles and (int(terrain.cell_flags[tile.y][tile.x]) & 7) == 0


static func advance(actors: Array, terrain: Dictionary, hero: Vector2,
		delta: float, random: Callable) -> void:
	for actor: Dictionary in actors:
		if not actor.has("wild"):
			continue
		var state: Dictionary = actor.wild
		var point := Vector2(actor.x, actor.y) * TILE
		var squared := point.distance_squared_to(hero)
		if int(state.state) == 0:
			state.idle -= delta
			if state.idle > 0:
				continue
			_arrive(actor, state.home + Vector2(random.call(81) - 40,
				random.call(81) - 40), 5)
		if int(state.state) == 5 and squared < AGGRO_SQUARED:
			_emotion(actor, 7)
			_arrive(actor, hero, 7)
		if int(state.state) == 7:
			if squared < LEASH_SQUARED:
				state.target = hero
			else:
				_emotion(actor, 6)
				_arrive(actor, state.home, 8)
		var target: Vector2 = state.target
		var offset := target - point
		var step := Vector2.ZERO
		if offset != Vector2.ZERO:
			var squared_length := offset.length_squared()
			# JC_mathNORMAL truncates each integer square-root component, including diagonals.
			var vector := Vector2(
				floorf(sqrt(floorf(16.0 * offset.x * offset.x / squared_length))) * signf(offset.x),
				floorf(sqrt(floorf(16.0 * offset.y * offset.y / squared_length))) * signf(offset.y))
			step = vector * (SPEED * delta / 4.0)
			step.x = clampf(step.x, minf(0, offset.x), maxf(0, offset.x))
			step.y = clampf(step.y, minf(0, offset.y), maxf(0, offset.y))
		# Map_tileMove resolves the secondary axis before the facing/dominant axis.
		var axes := [Vector2(0, step.y), Vector2(step.x, 0)]
		if absf(step.x) <= absf(step.y):
			axes = [Vector2(step.x, 0), Vector2(0, step.y)]
		var next := point
		for axis: Vector2 in axes:
			if _passable(terrain, next + axis):
				next += axis
		if offset != Vector2.ZERO:
			actor.lastDirection = _direction_for_offset(offset)
			actor.direction = actor.lastDirection
		actor.x = next.x / TILE
		actor.y = next.y / TILE
		if next == point or next.is_equal_approx(target):
			_finish_movement(actor, state, next)


static func _direction_for_offset(offset: Vector2) -> int:
	if absf(offset.x) > absf(offset.y):
		if offset.x > 0:
			return 2
		return 1
	if offset.y > 0:
		return 32
	return 16


static func _finish_movement(actor: Dictionary, state: Dictionary, position: Vector2) -> void:
	if int(state.state) == 7:
		_emotion(actor, 6)
		_arrive(actor, state.home, 8)
		return
	if int(state.state) == 8:
		state.home = position
	state.state = 0
	state.idle = state.idle_seconds
	actor.action = FieldAction.Hero.IDLE


## 队伍成员原始参数不可用（`MenuModel.native_member_details` 拿不到 `ball`）时的降级球：只留
## 显示要用的字段，数值与上限留 null 由战斗侧按不可用处理。性格按 `Ball_stdSet` 落
## 合法值——调用方给 `Battle.NICKNAME_UNSPECIFIED` 时掷 `EFC_mainGetRAND() % 7`，所以这里的
## `nickname` 恒在 0..6，不会以 −1 进 `Battle.make_ball`（那一步只报一次错并按
## `Ball_stdNickAbils` 回落第 0 行）。
static func _unknown_ball(species: MonsterDefinition, id: int, level: int,
		nickname: int, roll: Callable, awakened: bool) -> Dictionary:
	var feel_state := ItemEffect.FeelState.NORMAL
	if awakened:
		feel_state = ItemEffect.FeelState.AWAKENED
	return {"species": id, "level": level,
		"nickname": Battle.nickname_or_roll(nickname, roll),
		"attribute": species.attribute_group - 1, "direction": 0,
		"feel_state": feel_state,
		"hp": null, "max_hp": null, "sp": null, "max_sp": null}


static func _species(catalog: GameplayData, id: int) -> MonsterDefinition:
	return catalog.monster(id)


static func _roll_skill(books: WildSkillTables, grade: int, roll: Callable) -> int:
	var rarity := int(roll.call(100))
	var index := 2
	if rarity < 80:
		index = 0
	elif rarity < 95:
		index = 1
	var table: Array = books.books[grade][index]
	return int(table[int(roll.call(table.size()))])


static func _append_weighted_candidate(candidates: Array, pool: Array, choice: int) -> void:
	for row: EncounterEntry in pool:
		choice -= row.weight
		if choice < 0:
			candidates.append(row.species)
			return


static func battle_entry(story: RefCounted, contacted: Dictionary, visiting_island := false) -> RefCounted:
	var books := AssetCatalog.wild_skill_tables as WildSkillTables
	if books == null:
		push_error("野怪技能表未配置或类型无效")
		return null
	var table_error := books.validation_error()
	if not table_error.is_empty():
		push_error(table_error)
		return null
	var catalog: GameplayData = story._gameplay()
	# 进图时 `Map_mifLOAD` 已经定好物种池与怪物等级（动态图按入口等级生成）。
	var level: int = story.encounter_level
	var awakening_percent: int = story.encounter_awakening_percent
	var pool: Array = story.encounter_pool
	var encounter: EncounterDefinition = null
	if pool.is_empty():
		encounter = catalog.encounter(story.map.id)
	if encounter != null:
		if EncounterRules.is_dynamic(encounter):
			var error := EncounterRules.weight_error()
			if not error.is_empty():
				push_error(error)
				return null
		level = EncounterRules.resolved_world_level(encounter, int(story._player_level()))
		if EncounterRules.is_dynamic(encounter):
			var standard: int = story.map_standard_progress().level
			awakening_percent = EncounterRules.island_awakening_percent(standard)
			pool = EncounterRules.dynamic_pool(catalog, encounter, standard, story._roll)
		else:
			pool = encounter.pool
	var count := int(story._roll(2)) + 1
	if level > 9:
		count += 1
	var enemies: Array = []
	var party: Array = []
	var total := 0
	for row: EncounterEntry in pool:
		total += row.weight
	var candidates := [int(contacted.species)]
	if total > 0:
		for slot in 2:
			var choice := int(story._roll(total))
			_append_weighted_candidate(candidates, pool, choice)
	var mastery: Variant = story.progress.get("parameter", {}).get("development", {}).get("growth")
	var known_mastery: bool = mastery is Array and mastery.size() == 6 and mastery.all(
		func(value: Variant) -> bool: return value is int and value >= 1)
	var growth := 0
	if known_mastery:
		var sorted: Array = mastery.duplicate()
		sorted.sort()
		growth = maxi(0, int((int(sorted[3]) + int(sorted[4]) + int(sorted[5])) / 3) - 1)
	var passive_id := 0
	var passive_level := 0
	for slot in count:
		var id: int = candidates[slot]
		var species: MonsterDefinition = _species(catalog, id)
		var enemy_level := maxi(1, level - 2 + int(story._roll(4)))
		# Game_Ready_monSetData 在等级浮动后对每只敌人独立判定一次。
		var awakened := int(story._roll(100)) < awakening_percent
		var grade := species.attribute_entry
		if int(story._roll(100)) < 30 and grade in range(books.books.size()):
			passive_id = _roll_skill(books, grade, story._roll)
			passive_level = 1
		var nickname := Battle.roll_nickname(story._roll)
		if known_mastery:
			enemies.append(Battle.make_ball(catalog,
				[id, enemy_level, growth, 0, 0, int(awakened), passive_id, passive_level, -1, -1],
				nickname))
		else:
			enemies.append(_unknown_ball(species, id, enemy_level, nickname, story._roll, awakened))
	for index: int in MenuModel.native_party_order(story.progress):
		var details := MenuModel.native_member_details(story.progress, catalog, index)
		var member: Dictionary = story.progress.monsters[index]
		var ball: Dictionary
		if details.ball != null:
			ball = details.ball.duplicate(true)
			if member.get("hp") != null:
				ball.hp = member.hp
			else:
				ball.hp = ball.max_hp
			if member.get("sp") != null:
				ball.sp = member.sp
			else:
				ball.sp = ball.max_sp
			ball.feel = int(member.get("feel", 0))
			ball.food = int(member.get("food", ItemEffect.FOOD_MAX))
		else:
			# 记录自带性格就照抄（原生记录里本来就有 `nickname_code`）；记录缺这一项时按
			# `Ball_stdSet` 的负数分支掷 `EFC_mainGetRAND() % 7`。`nativeArguments`
			# 在存档载入时已校验成 5 个整数（`story.gd` 的 `_integer_array(…, 5)`），可直接取等级。
			var recorded: Variant = member.get("nickname")
			var nickname := Battle.NICKNAME_UNSPECIFIED
			if recorded is int:
				nickname = int(recorded)
			ball = _unknown_ball(_species(catalog, int(member.species)),
				int(member.species), int(member.nativeArguments[1]),
				nickname,
				story._roll, Battle.record_awakened(member))
		party.append(ball)
	while enemies.size() < 3:
		enemies.append({})
	while party.size() < 3:
		party.append({})
	var battle := Battle.new(enemies, party)
	# Game_Ready_Battle_mRun:10–15，只有从联网入口 25、26 进入才用类型 10。
	battle.kind = Battle.Kind.ISLAND if visiting_island else Battle.Kind.WILD
	battle.catalog = catalog
	battle.bind_party(story.progress, MenuModel.native_party_order(story.progress))
	battle.allow_flee = true
	# Battle_Target_mKeyPressed 读 Map_worldGET 的列号 > 99，自己的岛也符合，
	# 不能按访问他人岛屿的战斗类型判断。
	var world := AssetCatalog.load_world_map()
	if world == null:
		return null
	battle.allow_awakened_capture = WorldMapRules.interior(world, story.map.id)
	battle.hero_level = int(story.progress.parameter.level)
	# 捕获率用到的三个主角参数（`Battle_Capture_Action_IsCapture`）。
	var parameter: Dictionary = story.progress.parameter
	var development: Dictionary = parameter.get("development", {})
	var allocated: Variant = development.get("allocated", [])
	battle.hero_ability = 0
	if allocated is Array and allocated.size() == 3:
		battle.hero_ability = int(allocated[2])
	battle.preferred_mastery = int(parameter.get("preferredMastery", -1))
	battle.standard_level = MenuModel.standard_level(story.progress)
	return battle
