extends "res://game/field/runtime/story_runtime/story_rules.gd"

const EncounterRules = preload("res://game/field/encounters/encounter_rules/encounter_rules.gd")

## 事件演员池：进图时按地图解析 NPC 与遇敌、放置／移除演员、查询玩家等级。
## 演员记录就是 `progress["actors"]` 里的 Dictionary（原生对象池），本模块只读写它。
## 链路：`initialize()` → `_populate()`；指令 opcode 7／8 与 NPC 末帧回调 → `_actor()／remove_actor()`。

var _story

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


func _actors(placed_actor_id: int = -1) -> void:
	var effect: Dictionary = {"actors": _story.progress["actors"]}
	if placed_actor_id >= 0:
		effect["placed_actor_id"] = placed_actor_id
	_story._emit("actors", effect)


func cancel_non_player_motions() -> void:
	for motion_id: int in _story._motions.keys():
		if int(_story._motions[motion_id].actor.id) != 0:
			_story._events.cancel_move(motion_id)


## 原生 `Object_objRemove`：把对象移出对象池。指令（opcode 8）与 NPC 专用末帧回调都走这里。
## 按 id 比较，不能比较字典值相等（否则会删掉内容相同的另一个演员）。
func remove_actor(actor_id: int) -> bool:
	var removed := _actor(actor_id)
	if removed.is_empty():
		return false
	# 对象销毁时其移动目标也随之销毁，通知表现层撤销已经接收的移动。
	for motion_id: int in _story._motions.keys():
		if int(_story._motions[motion_id].actor.id) == int(removed.id):
			_story._events.cancel_move(motion_id)
	_story.progress["actors"] = _story.progress["actors"].filter(
		func(entry: Dictionary) -> bool: return int(entry["id"]) != int(removed["id"]))
	_actors()
	return true


func _actor(id: int) -> Dictionary:
	var target := id
	if id <= 1:
		target = 0
	elif id > 999:
		target = 1000 + id % 1000
	for actor: Dictionary in _story.progress["actors"]:
		if actor["id"] == target or (target >= 1000 and actor.get("species", -1) == target % 1000):
			return actor
	return {}


func _populate() -> bool:
	var population := _prepare_population(_story.map)
	if population.is_empty():
		return false
	_apply_population(population)
	return true


func sync_debug_npc() -> void:
	if not _story.cheats_enabled:
		remove_actor(DEBUG_NPC_ID)
		return
	if not _actor(DEBUG_NPC_ID).is_empty():
		return
	for npc: Dictionary in _story.map.info.npcs:
		if npc.resource_id == DEBUG_NPC_ID:
			_story.progress.actors.append(_map_npc(npc))
			_actors()
			return


func _map_npc(npc: Dictionary) -> Dictionary:
	var actor := _new_actor(npc["resource_id"], npc["tile_x"], npc["tile_y"])
	# Map_npcCREATE 的左右朝向保留 down 位，lastDirection 只记左右。
	match int(npc.get("direction_code", 0)):
		0:
			actor["direction"] = FieldActorState.Facing.LEFT | FieldActorState.Facing.DOWN
			actor["lastDirection"] = FieldActorState.Facing.LEFT
		1:
			actor["direction"] = FieldActorState.Facing.RIGHT | FieldActorState.Facing.DOWN
			actor["lastDirection"] = FieldActorState.Facing.RIGHT
		_:
			actor["direction"] = FieldActorState.Facing.DOWN
			actor["lastDirection"] = FieldActorState.Facing.DOWN
	return actor


func _prepare_population(target_map: Dictionary) -> Dictionary:
	if not target_map.get("info") is Dictionary:
		push_error("地图未加载")
		return {}
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return {}
	var encounter: EncounterDefinition = catalog.encounter(int(target_map["id"]))
	var encounter_pool: Array = []
	var encounter_level := 0
	var awakening_percent := EncounterRules.DEFAULT_AWAKENING_PERCENT
	if encounter != null:
		encounter_level = EncounterRules.resolved_world_level(encounter, _player_level())
		if EncounterRules.is_dynamic(encounter):
			# Map_mifLOAD 按地图标准等级选稀有度和觉醒率，Map_worldLEVEL 仍取主角等级。
			var standard: int = _story.map_standard_progress().level
			awakening_percent = EncounterRules.island_awakening_percent(standard)
			encounter_pool = EncounterRules.dynamic_pool(
				catalog, encounter, standard, _story._roll)
			if encounter_pool.is_empty():
				push_error("原动态地图怪物池无法生成：入口等级 %d 没有可用物种" % standard)
				return {}
		else:
			encounter_pool = encounter.pool
	var actors: Array = _story.progress["actors"].filter(func(a: Dictionary) -> bool: return a["id"] == 0)
	for npc: Dictionary in target_map["info"].get("npcs", []):
		if target_map.id == AIRSHIP_MAP_ID and npc.resource_id == DEBUG_NPC_ID and not _story.cheats_enabled:
			continue
		actors.append(_map_npc(npc))
	for row: Array in _story.progress["extraNpcs"]:
		if row[0] == target_map["id"]:
			var actor := _new_actor(row[3], row[1], row[2])
			# `Map_npcCREATE` 的事件分支：先 `DIRECT(2)`、`DIRECT(32)`，再按 direction_code
			# 1 = 左、2 = 右、0 = 下（0 会保留先写的右位，flags = 下|右）。
			match int(row[4]):
				1:
					actor["direction"] = FieldActorState.Facing.LEFT | FieldActorState.Facing.DOWN
					actor["lastDirection"] = FieldActorState.Facing.LEFT
				2:
					actor["direction"] = FieldActorState.Facing.RIGHT | FieldActorState.Facing.DOWN
					actor["lastDirection"] = FieldActorState.Facing.RIGHT
				_:
					actor["direction"] = FieldActorState.Facing.RIGHT | FieldActorState.Facing.DOWN
					actor["lastDirection"] = FieldActorState.Facing.DOWN
			actors.append(actor)
	var spawns: Array = target_map["info"].get("monster_spawns", [])
	for index in spawns.size():
		var actor := _make_wild_actor(spawns[index], index, encounter_pool, actors)
		if not actor.is_empty():
			actors.append(actor)
	return {"actors": actors, "encounter_pool": encounter_pool, "encounter_level": encounter_level,
		"awakening_percent": awakening_percent}


## Map_monMAKE 在初次进图与倒计时结束时共用地图遇敌权重。
func _make_wild_actor(spawn: Dictionary, index: int, pool: Array, actors: Array) -> Dictionary:
	var total := 0
	for entry: EncounterEntry in pool:
		total += entry.weight
	if total <= 0:
		return {}
	var choice: int = _story._roll(total)
	for entry: EncounterEntry in pool:
		choice -= entry.weight
		if choice >= 0:
			continue
		var id := 1000 + entry.species
		if actors.any(func(existing: Dictionary) -> bool: return int(existing.id) == id):
			id = 10000 + index
			while actors.any(func(existing: Dictionary) -> bool: return int(existing.id) == id):
				id += 1
		var actor := _new_actor(id, spawn["tile_x"], spawn["tile_y"])
		actor.species = entry.species
		actor.wild = {"spawn_index": index}
		return actor
	push_error("野怪遭遇权重无法选择物种")
	return {}


func respawn_wild(index: int) -> bool:
	var spawns: Array = _story.map.info.get("monster_spawns", [])
	if index < 0 or index >= spawns.size():
		push_error("野怪出生槽无效：%d" % index)
		return false
	var actor := _make_wild_actor(spawns[index], index, _story.encounter_pool, _story.progress.actors)
	if actor.is_empty():
		push_error("野怪刷新失败：遭遇池为空或无有效权重")
		return false
	_story.progress.actors.append(actor)
	return true


func _apply_population(population: Dictionary) -> void:
	cancel_non_player_motions()
	_story.encounter_pool = population["encounter_pool"]
	_story.encounter_level = population["encounter_level"]
	_story.encounter_awakening_percent = population["awakening_percent"]
	_story.progress["actors"] = population["actors"]
	_actors()
	# 原生 `Map_summonLOAD` + `Map_summonCREATE` 与地图资源在同一处（`FieldCanvas_load`、
	# `Evt_stdPROC` 的 opcode 0xB）：重建跟随对象，之前被 `Op.CLEAR_ACTORS` 销毁的在这里回来。
	_story._emit("summons-rebuilt")


func _player_level() -> int:
	return int(_story.progress["parameter"].get("level", 1))


func _set_emotion(actor: Dictionary, action: int, repeats: int) -> void:
	var count := ((repeats & 255) ^ 128) - 128
	if count > 0:
		actor["emotion"] = ((action & 255) ^ 128) - 128
	else:
		actor["emotion"] = null
	actor["emotionFrame"] = 0
	actor["emotionRepeats"] = maxi(0, count)
	actor["emotionRevision"] = actor.get("emotionRevision", 0) + 1


## 原生 `Evt_stdPROC` case 0x10：对象池里每个 `active_state > 0` 的对象都要
## `animation_id == 0` 才放行（见 wiki\field\field-animation-wait.md）。
## 表情不算「在播」：它画在对象自身的 +272／+273／+274，次数用完由 `Field_Emoticon_procSet` 清
## （`Field_Emoticon_procDraw`），不占对象池的 `animation_id`。
func _actors_animating() -> bool:
	for actor: Dictionary in _story.progress["actors"]:
		if int(actor.get("action", 0)) != 0:
			return true
	return false
