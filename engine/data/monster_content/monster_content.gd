extends Resource
## 独立内容定义：觉醒形态属于同一精灵，不关联其他物种。

const MonsterContentView = preload("res://engine/anim/monster_content_view/monster_content_view.gd")

@export var id: int = -1
@export var text_keys: Dictionary[String, String] = {}
@export var translations: Array[Translation] = []
@export_file("*.tscn") var scene_path: String
var scene: PackedScene:
	get:
		if scene == null:
			accept_scene(ResourceLoader.load(scene_path, "PackedScene") as PackedScene)
		return scene
	set(value):
		scene = value
		if value != null:
			scene_path = value.resource_path
@export var data: Dictionary = {}
@export var awakened: Dictionary = {}
@export var attack_clips: Array[StringName] = [&"battle_attack"]
@export var skill_clips: Array[StringName] = [&"battle_skill"]
@export var awakened_attack_clips: Array[StringName] = [&"awakened_attack"]
@export var awakened_skill_clips: Array[StringName] = [&"awakened_skill"]
@export var follow_clips: Dictionary[String, StringName] = {
	"down": &"field_follow", "up": &"field_follow", "side": &"field_follow",
}
@export var clone_clips: Dictionary[String, StringName] = {}
@export var clone_events: Dictionary[String, Dictionary] = {}
@export var hit_events: Dictionary[String, Dictionary] = {}

const GAMEPLAY_FIELDS := [
	"kind", "attribute_group", "attribute_entry", "ability_inputs", "attribute_inputs",
	"prime_portrait_position", "portrait_offset", "idle_frames", "battle_profile",
]


## 欢迎页直接交付线程结果，独立打开的场景也走同一套校验。
func accept_scene(packed: PackedScene) -> bool:
	if packed == null:
		push_error("Monster scene could not be loaded: %s" % scene_path)
		return false
	var instance := packed.instantiate()
	if instance == null:
		push_error("Monster scene could not be instantiated: %s" % id)
		return false
	if not instance is MonsterContentView:
		instance.free()
		push_error("Monster scene requires MonsterContentView: %s" % id)
		return false
	var error: String = instance.animation_configuration_error(
		not awakened.is_empty(), action_clips(), hit_events, clone_clips)
	instance.free()
	if not error.is_empty():
		push_error("%s: %s" % [id, error])
		return false
	scene = packed
	return true


func gameplay_configuration_error() -> String:
	var error := _gameplay_data_error(data)
	if not error.is_empty():
		return error
	if awakened.has("data"):
		var changes: Dictionary = awakened["data"]
		var variant := data.duplicate(true)
		variant.merge(changes, true)
		error = _gameplay_data_error(variant)
		if not error.is_empty():
			return "Awakened %s" % error
	for key: String in text_keys:
		var parts := text_keys[key].split(":", true, 1)
		if parts.size() != 2 or parts[0].is_empty() or parts[1].is_empty():
			return "Invalid monster translation key: %s" % key
	return ""


func _gameplay_data_error(values: Dictionary) -> String:
	for key: String in values:
		if not GAMEPLAY_FIELDS.has(key):
			return "Unknown monster gameplay field: %s" % key
	for key: String in ["attribute_group", "ability_inputs", "attribute_inputs",
			"prime_portrait_position", "idle_frames", "battle_profile"]:
		if not values.has(key):
			return "Missing monster gameplay field: %s" % key
	for key: String in ["kind", "attribute_group", "attribute_entry",
			"prime_portrait_position", "idle_frames"]:
		if values.has(key) and not values[key] is int:
			return "Invalid monster gameplay field: %s" % key
	if values.attribute_group < 1 or values.attribute_group > 6 or values.idle_frames <= 0:
		return "Invalid monster gameplay attributes"
	for key: String in ["ability_inputs", "attribute_inputs"]:
		if not values[key] is Array or values[key].size() != 6:
			return "Invalid monster gameplay field: %s" % key
		for value: Variant in values[key]:
			if not value is int:
				return "Invalid monster gameplay field: %s" % key
	if not values.battle_profile is Dictionary:
		return "Invalid monster gameplay field: battle_profile"
	if values.has("portrait_offset"):
		if not values.portrait_offset is Array:
			return "Invalid monster gameplay field: portrait_offset"
		for value: Variant in values.portrait_offset:
			if not value is Vector2:
				return "Invalid monster gameplay field: portrait_offset"
	return ""


func gameplay_definition() -> MonsterDefinition:
	var result := MonsterDefinition.new()
	result.id = id
	for key: String in GAMEPLAY_FIELDS:
		if data.has(key):
			if key == "ability_inputs" or key == "attribute_inputs":
				var values: Array[int] = []
				values.assign(data[key])
				result.set(key, values)
			elif key == "portrait_offset":
				var offsets: Array[Vector2] = []
				offsets.assign(data[key])
				result.portrait_offset = offsets
			else:
				result.set(key, data[key])
	result.name_record = text_keys["name"].get_slice(":", 1)
	result.content_text_keys = text_keys.duplicate()
	result.awakened_data = awakened.get("data", {}).duplicate(true)
	return result


func action_configuration_error() -> String:
	var sequences: Array[Array] = [attack_clips, skill_clips]
	if not awakened.is_empty():
		sequences.append(awakened_attack_clips)
		sequences.append(awakened_skill_clips)
	for sequence: Array in sequences:
		if sequence.is_empty() or sequence.has(&""):
			return "Monster action sequence must contain nonempty clips"
	for direction: String in ["down", "up", "side"]:
		if not follow_clips.has(direction) or follow_clips[direction] == &"":
			return "Monster follow animation is missing: %s" % direction
	for clone_id: String in clone_clips:
		if clone_id.is_empty() or clone_clips[clone_id] == &"":
			return "Invalid monster clone animation"
	for clone_id: String in clone_events:
		if not clone_clips.has(clone_id):
			return "Undefined monster clone event: %s" % clone_id
		for key: String in ["all", "skip_first", "target_relative"]:
			if clone_events[clone_id].has(key) and not clone_events[clone_id][key] is bool:
				return "Invalid monster clone event: %s" % clone_id
	for hit_id: String in hit_events:
		var hit: Dictionary = hit_events[hit_id]
		if hit_id.is_empty() or not hit.get("percent") is int or \
				not hit.get("all") is bool or not hit.get("behind") is bool:
			return "Invalid monster hit event: %s" % hit_id
		for key: String in ["skill_code", "sound"]:
			if hit.has(key) and not hit[key] is int:
				return "Invalid monster hit event: %s" % hit_id
		if hit.has("miss_sound") and not hit.miss_sound is bool:
			return "Invalid monster hit event: %s" % hit_id
	return ""


func action_clips() -> Array[StringName]:
	var clips: Array[StringName] = []
	clips.append_array(attack_clips)
	clips.append_array(skill_clips)
	if not awakened.is_empty():
		clips.append_array(awakened_attack_clips)
		clips.append_array(awakened_skill_clips)
	for direction: String in ["down", "up", "side"]:
		clips.append(follow_clips[direction])
	for clone_id: String in clone_clips:
		clips.append(clone_clips[clone_id])
	return clips


func text(key: String) -> String:
	if not text_keys.has(key):
		push_error("Monster text key not found: %s %s" % [id, key])
		return ""
	var translation_key := text_keys[key]
	var translated := TranslationServer.translate(translation_key)
	if translated == translation_key:
		push_error("Monster translation not found: %s %s" % [id, translation_key])
		return ""
	return translated
