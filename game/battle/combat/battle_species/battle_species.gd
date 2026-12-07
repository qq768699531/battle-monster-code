extends Resource
class_name BattleSpeciesTable
## 每个战斗物种的动作分段：本体按顺序播哪几段 `animation_id`、每段在哪一帧命中、
## 什么时候生成分身、动作音效及技能附带什么状态码。
##
## 原版数据由解包仓库的 `tools\export_battle_species.py` 生成；物种定义里的非空
## `battle_profile` 可提供新增物种或替换该物种的完整战斗配置，不需要修改生成表。
##
##     species = {
##       6: {"attack": [segment], "skill": [segment], "status": 0,
##           "skill_target_flags": 33},
##     }
##     segment = {
##       "animation": 14 | 15 | 20 | …,           # 原生 `animation_id`
##       "hits": [{"frame", "percent", "status", "behind", "all"}, …],
##       "sounds": [{"frame", "id"}, …],          # 不依赖命中结果的音效
##       "clones": [{"frame", "animation", "dash", "dash_addend", "all"}, …],
##       "dash": int,                              # 本体在该段每帧 `x += dash * (n + dash_addend)`
##       "dash_addend": int,                       # 括号里那个常数 k（`~n`／`(n + 1)` 是 +1，`x -= dash * n` 是 0）
##     }
##
## `all` 在命中上是「对行动者那一侧的所有对象逐个结算」（`BattleData + 20676` 的循环），
## 在分身上是「对每个敌人各建一具」（`Battle_Monster_0062_procCurr` 的 `Object_objCreate` 循环）。
## 技能命中（`Battle_dmg2SKILL`／`Param_dmg2SKILL`）的那一条另带 `skill_code`：调用点写死的
## `n0x31` 实参，即 `Param_dmg2SKILL` 的技能码（也是主动效果槽号，`switch` 按它选
## 附哪个状态、取哪个受方被动做反弹）；符号化的物种取该物种 `_procSkill` 的返回值。
## 命中记录的 `sound` 只在原生伤害／状态处理返回成功时播放；`miss_sound` 表示
## 调用经 `Battle_dmg1SKILL`／`Battle_dmg2SKILL` 包装，失败时播放 138。
## `draw` 按 ANI 动作号／动作内绝对帧号保存 `procDraw` 的光柱参数；`draw_awakened`
## 只保存与基础形态不同的觉醒配置。绘制组件只接收这些数据，不按物种分支。

## 觉醒状态与物种号分开；未定义觉醒战斗配置时沿用普通形态。
## 命中记录里没有 `skill_code` 时的返回值（原生技能码只到 0x31，负数不会与真实值冲突）。
const SKILL_CODE_UNRECORDED := -1
const DEFAULT_SKILL_TARGET_FLAGS := 33
const SKILL_TARGET_FLAGS := [33, 34, 65, 66]

@export var species: Dictionary = {}

## 查表缓存。`load()` 每次都要走 ResourceLoader 的路径规范化与缓存查找，而战斗表现每帧都会按
## 物种反查分段（`field._body_dash` 每帧 6 个对象各查一次），所以这里只取一次。
static var _table_cache: BattleSpeciesTable
static var _cached_path := ""
static var _awakened_profiles: Dictionary = {}


static func table() -> Dictionary:
	var path: String = AssetCatalog.battle_species_file
	if path.is_empty():
		push_error("Battle species table is not configured")
		return {}
	if _table_cache == null or _cached_path != path:
		var loaded := load(path) as BattleSpeciesTable
		if loaded == null:
			push_error("Battle species table could not be loaded: %s" % path)
			return {}
		var gameplay := AssetCatalog.load_gameplay_catalog()
		if gameplay == null:
			push_error("Gameplay catalog is required for battle species profiles")
			return {}
		var combined := BattleSpeciesTable.new()
		var awakened := BattleSpeciesTable.new()
		var error := ""
		for monster: MonsterDefinition in gameplay.monsters:
			if monster.battle_profile.is_empty():
				if loaded.species.has(monster.id):
					combined.species[monster.id] = loaded.species[monster.id]
			else:
				error = profile_configuration_error(monster.id, monster.battle_profile)
				if not error.is_empty():
					push_error(error)
					return {}
				combined.species[monster.id] = monster.battle_profile
			if monster.awakened_data.has("battle_profile"):
				var profile: Variant = monster.awakened_data["battle_profile"]
				if not profile is Dictionary:
					push_error("Invalid awakened battle profile: %s" % monster.id)
					return {}
				error = profile_configuration_error(monster.id, profile)
				if not error.is_empty():
					push_error("Awakened " + error)
					return {}
				awakened.species[monster.id] = profile
		error = combined.skill_configuration_error()
		if not error.is_empty():
			push_error(error)
			return {}
		error = awakened.skill_configuration_error()
		if not error.is_empty():
			push_error("Awakened " + error)
			return {}
		_awakened_profiles = awakened.species
		_table_cache = combined
		_cached_path = path
	return _table_cache.species


static func record(species_id: int, awakened := false) -> Dictionary:
	var records := table()
	if not records.is_empty() and awakened and _awakened_profiles.has(species_id):
		return _awakened_profiles[species_id]
	return records.get(species_id, {})


static func has(species_id: int) -> bool:
	return table().has(species_id)


static func draw_frames(species_id: int, action: int, frame: int, awakened := false) -> Array:
	return draw_animation_frames(species_id, action, awakened).get(str(frame), [])


static func draw_animation_frames(species_id: int, action: int, awakened := false) -> Dictionary:
	var entry := record(species_id, awakened)
	var draw: Dictionary = entry.get("draw_awakened", {}) \
		if awakened and entry.has("draw_awakened") else entry.get("draw", {})
	return draw.get(str(action), {})


func skill_configuration_error() -> String:
	for id: Variant in species:
		var record: Variant = species[id]
		if not record is Dictionary:
			return "Invalid battle species record: %s" % id
		if record.has("skill_target_flags") and \
				(not record["skill_target_flags"] is int or \
				not SKILL_TARGET_FLAGS.has(record["skill_target_flags"])):
			return "Invalid skill target flags: %s" % id
	return ""


static func profile_configuration_error(id: int, profile: Dictionary) -> String:
	if id < 0 or not profile.get("attack") is Array or \
			not profile.get("skill") is Array or not profile.get("status") is int:
		return "Invalid battle profile: %s" % id
	var animation_actions: Variant = profile.get("animation_actions", {})
	if not animation_actions is Dictionary:
		return "Invalid battle animation actions: %s" % id
	for animation_id: Variant in animation_actions:
		if not animation_id is String or not animation_id.is_valid_int() or \
				int(animation_id) < 0 or not animation_actions[animation_id] is int or \
				animation_actions[animation_id] < 0:
			return "Invalid battle animation actions: %s" % id
	for action: String in ["attack", "skill"]:
		var segments: Array = profile[action]
		if segments.is_empty():
			return "Invalid battle profile: %s" % id
		for segment: Variant in segments:
			if not segment is Dictionary or not segment.get("animation") is int or \
					int(segment.animation) < 0 or not segment.get("hits") is Array or \
					not segment.get("clones") is Array or not segment.get("sounds", []) is Array:
				return "Invalid battle profile: %s" % id
			for hit: Variant in segment.hits:
				if not hit is Dictionary or not hit.get("frame") is int or hit.frame < 0 or \
						not hit.get("percent") is int or not hit.get("all") is bool or \
						not hit.get("behind") is bool:
					return "Invalid battle profile: %s" % id
			for clone: Variant in segment.clones:
				if not clone is Dictionary or not clone.get("frame") is int or clone.frame < 0 or \
						not clone.get("animation") is int or clone.animation < 0 or \
						not clone.get("dash") is int or not clone.get("dash_addend") is int or \
						not clone.get("all") is bool:
					return "Invalid battle profile: %s" % id
			for sound: Variant in segment.get("sounds", []):
				if not sound is Dictionary or not sound.get("frame") is int or sound.frame < 0 or \
						not sound.get("id") is int:
					return "Invalid battle profile: %s" % id
	return ""


static func skill_target_flags(species_id: int, awakened := false) -> int:
	return record(species_id, awakened).get("skill_target_flags", DEFAULT_SKILL_TARGET_FLAGS)


## 攻击／技能的播放分段（按顺序）。
static func segments(species_id: int, skill: bool, awakened := false) -> Array:
	return record(species_id, awakened).get("skill" if skill else "attack", [])


## `Battle_Monster_00NN_procSkill` 的返回值：物种技能码（原生 `n0x31`，即 `Param_dmg2SKILL`
## 的 `switch` 键，同时是主动效果的槽号）；0 表示这一技能只结算伤害。
static func status(species_id: int, awakened := false) -> int:
	return int(record(species_id, awakened).get("status", 0))


## 该技能命中在原生传的技能码 `n0x31`（`Param_dmg2SKILL` 的第三个参数）。
## 老数据没有这个键时返回 `SKILL_CODE_UNRECORDED`，不要当成 0（0 是「只结算伤害」）。
static func skill_code(hit: Dictionary) -> int:
	return int(hit.get("skill_code", SKILL_CODE_UNRECORDED))


## `procAction` 通常共用基础映射；特殊物种以战斗配置覆盖原生动画号对应的 ANI 动作。
static func animation_action(species_id: int, animation_id: int, awakened := false) -> int:
	var actions: Dictionary = record(species_id, awakened).get("animation_actions", {})
	var key := str(animation_id)
	return int(actions[key]) if actions.has(key) else AniAction.action_of(animation_id)


## 该物种动作会用到的 ANI 动作号（本体分段与分身动作），供视图预载。
static func clip_actions(species_id: int, awakened := false) -> Array[int]:
	var actions: Array[int] = []
	for skill: bool in [false, true]:
		for segment: Dictionary in segments(species_id, skill, awakened):
			_append(actions, animation_action(species_id, int(segment["animation"]), awakened))
			for clone: Dictionary in segment["clones"]:
				_append(actions, animation_action(species_id, int(clone["animation"]), awakened))
	return actions


static func _append(actions: Array[int], action: int) -> void:
	if action >= 0 and not actions.has(action):
		actions.append(action)
