extends RefCounted

## 「这个物种怎么打」的唯一入口。
##
## 用法：`const BattleActionProfile = preload(".../battle_action_profile.gd")`，不用 `class_name`
## （静态工具类，改文件不需要重新导入工程的全局类缓存）。
##
## 战斗动作配置直接来自 `MonsterDefinition.battle_profile`；觉醒配置来自其
## `awakened_data["battle_profile"]`，没有独立配置时沿用基础形态。
## 逐帧位移（“一帧站在哪”）**不在此配置里**：它已经烤进精灵自己的场景动画
##   （`BattleMotion:position` 轨道，见 `MonsterAnimation.motion_frames`）。
##
## 新增一只精灵时：把场景（原生手写或转换器生成）放好、`core/gameplay` 加一条物种记录；
## 每只物种定义都必须提供完整的 `battle_profile`；缺失或无效时整场战斗不开
## （`battle.support_error()` 的门槛）。
const SKILL_CODE_UNRECORDED := -1
const DEFAULT_SKILL_TARGET_FLAGS := 33
const SKILL_TARGET_FLAGS := [33, 34, 65, 66]

static var _cached_gameplay: GameplayData
static var _cached_monster_count := -1
static var _definitions_by_id: Dictionary = {}


static func _definitions() -> Dictionary:
	var gameplay: GameplayData = AssetCatalog.load_gameplay_catalog()
	if gameplay == null:
		return {}
	if _cached_gameplay != gameplay or _cached_monster_count != gameplay.monsters.size():
		_cached_gameplay = null
		_cached_monster_count = -1
		_definitions_by_id.clear()
		for definition: MonsterDefinition in gameplay.monsters:
			var error := _definition_configuration_error(definition)
			if not error.is_empty():
				push_error(error)
				return {}
			_definitions_by_id[definition.id] = definition
		_cached_gameplay = gameplay
		_cached_monster_count = gameplay.monsters.size()
	return _definitions_by_id


static func _definition_configuration_error(definition: MonsterDefinition) -> String:
	var error := profile_configuration_error(definition.id, definition.battle_profile)
	if not error.is_empty() or not definition.awakened_data.has("battle_profile"):
		return error
	var profile: Variant = definition.awakened_data["battle_profile"]
	if not profile is Dictionary:
		return "Invalid awakened battle profile: %s" % definition.id
	error = profile_configuration_error(definition.id, profile)
	if not error.is_empty():
		return "Awakened " + error
	return ""


static func _record(species_id: int, awakened := false) -> Dictionary:
	var definition := _definitions().get(species_id) as MonsterDefinition
	if definition == null:
		return {}
	if awakened and definition.awakened_data.has("battle_profile"):
		var profile: Variant = definition.awakened_data["battle_profile"]
		if not profile is Dictionary:
			push_error("Invalid awakened battle profile: %s" % species_id)
			return {}
		return profile
	return definition.battle_profile


static func has(species_id: int) -> bool:
	return not _record(species_id).is_empty()


## 该物种攻击／技能的播放分段（按顺序；每段带 `animation`／`hits`／`clones`／`dash`）。
static func segments(species_id: int, skill: bool, awakened := false) -> Array:
	var action := "attack"
	if skill:
		action = "skill"
	return _record(species_id, awakened).get(action, [])


static func draw_animation_frames(species_id: int, action: int, awakened := false) -> Dictionary:
	var profile := _record(species_id, awakened)
	var draw: Dictionary
	if awakened and profile.has("draw_awakened"):
		draw = profile.get("draw_awakened", {})
	else:
		draw = profile.get("draw", {})
	return draw.get(str(action), {})


## `Battle_Monster_00NN_procSkill` 的返回值：技能附带的状态码（0 表示只结算伤害）。
static func status(species_id: int, awakened := false) -> int:
	return int(_record(species_id, awakened).get("status", 0))


static func skill_code(hit: Dictionary) -> int:
	return int(hit.get("skill_code", SKILL_CODE_UNRECORDED))


static func animation_action(species_id: int, animation_id: int, awakened := false) -> int:
	var actions: Dictionary = _record(species_id, awakened).get("animation_actions", {})
	var key := str(animation_id)
	if actions.has(key):
		return int(actions[key])
	return AniAction.action_of(animation_id)


## 该物种会用到的 ANI 动作号（本体分段 + 分身），供开战时预载与登记帧数。
static func clip_actions(species_id: int, awakened := false) -> Array[int]:
	var actions: Array[int] = []
	for skill: bool in [false, true]:
		for segment: Dictionary in segments(species_id, skill, awakened):
			_append(actions, animation_action(species_id, int(segment["animation"]), awakened))
			for clone: Dictionary in segment["clones"]:
				_append(actions, animation_action(species_id, int(clone["animation"]), awakened))
	return actions


## 原生 `Battle_Monster_procTarget`：低位是目标阵营，0x20／0x40 为单体／全体。
static func skill_target_flags(species_id: int, awakened := false) -> int:
	return int(_record(species_id, awakened).get("skill_target_flags", DEFAULT_SKILL_TARGET_FLAGS))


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
	if profile.has("skill_target_flags") and \
			(not profile["skill_target_flags"] is int or \
			not SKILL_TARGET_FLAGS.has(profile["skill_target_flags"])):
		return "Invalid skill target flags: %s" % id
	for action: String in ["attack", "skill"]:
		var action_segments: Array = profile[action]
		if action_segments.is_empty():
			return "Invalid battle profile: %s" % id
		for segment: Variant in action_segments:
			if not _valid_segment(segment):
				return "Invalid battle profile: %s" % id
	return ""


static func _valid_segment(segment: Variant) -> bool:
	if not segment is Dictionary or not segment.get("animation") is int or \
			int(segment.animation) < 0 or not segment.get("hits") is Array or \
			not segment.get("clones") is Array or not segment.get("sounds", []) is Array:
		return false
	for hit: Variant in segment.hits:
		if not hit is Dictionary or not hit.get("frame") is int or hit.frame < 0 or \
				not hit.get("percent") is int or not hit.get("all") is bool or \
				not hit.get("behind") is bool:
			return false
	for clone: Variant in segment.clones:
		if not clone is Dictionary or not clone.get("frame") is int or clone.frame < 0 or \
				not clone.get("animation") is int or clone.animation < 0 or \
				not clone.get("dash") is int or not clone.get("dash_addend") is int or \
				not clone.get("all") is bool:
			return false
	for sound: Variant in segment.get("sounds", []):
		if not sound is Dictionary or not sound.get("frame") is int or sound.frame < 0 or \
				not sound.get("id") is int:
			return false
	return true


static func _append(actions: Array[int], action: int) -> void:
	if action >= 0 and not actions.has(action):
		actions.append(action)
