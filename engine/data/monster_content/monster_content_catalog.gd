extends Resource
## 精灵只从内容提供的显式清单加载；清单支持旧物种记录和新精灵脚本。

const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")
const MonsterContentView = preload("res://engine/anim/monster_content_view/monster_content_view.gd")

@export var entries: Array[Resource] = []
var monsters: Dictionary[int, Resource] = {}


func load_manifest() -> bool:
	var found: Dictionary[int, Resource] = {}
	for entry: Resource in entries:
		if entry is Script:
			if not _load_script(entry, found):
				return false
		elif entry is MonsterDefinition:
			if entry.id < 0:
				push_error("Invalid monster id: %d" % entry.id)
				return false
			if found.has(entry.id):
				push_error("Duplicate monster id in manifest: %d" % entry.id)
				return false
			found[entry.id] = entry
		else:
			push_error("Invalid monster manifest entry")
			return false
	monsters = found
	return true


func _load_script(script: Script, found: Dictionary[int, Resource]) -> bool:
	var script_path := script.resource_path
	if not script.can_instantiate():
		push_error("Monster content script could not be loaded: %s" % script_path)
		return false
	var monster: Variant = script.new()
	if not monster is MonsterContent:
		push_error("Monster content script has the wrong type: %s" % script_path)
		return false
	if monster.id < 0 or not monster.text_keys.has("name") or monster.scene == null:
		push_error("Monster content requires an id, name translation key and scene: %s" % script_path)
		return false
	if found.has(monster.id):
		push_error("Duplicate monster id in manifest: %d" % monster.id)
		return false
	for key: String in monster.text_keys:
		if key.is_empty() or monster.text_keys[key].is_empty():
			push_error("Invalid monster text key: %s" % monster.id)
			return false
	if monster.awakened.has("data") and not monster.awakened.data is Dictionary:
		push_error("Invalid monster awakened data: %s" % monster.id)
		return false
	var action_error: String = monster.action_configuration_error()
	if not action_error.is_empty():
		push_error("%s: %s" % [monster.id, action_error])
		return false
	var instance: Node = monster.scene.instantiate()
	if instance == null:
		push_error("Monster scene could not be instantiated: %s" % monster.id)
		return false
	if not instance is MonsterContentView:
		instance.free()
		push_error("Monster scene requires MonsterContentView: %s" % monster.id)
		return false
	var animation_error: String = instance.animation_configuration_error(
		not monster.awakened.is_empty(), monster.action_clips(), monster.hit_events, monster.clone_clips)
	instance.free()
	if not animation_error.is_empty():
		push_error("%s: %s" % [monster.id, animation_error])
		return false
	found[monster.id] = monster
	return true
