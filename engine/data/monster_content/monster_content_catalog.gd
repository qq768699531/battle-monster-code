extends Resource
## 精灵只从内容提供的显式清单加载；清单支持旧物种记录和新精灵脚本。

const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")

@export var entries: Array[Resource] = []
var monsters: Dictionary[int, Resource] = {}


func load_manifest() -> bool:
	var found: Dictionary[int, Resource] = {}
	for entry: Resource in entries:
		if entry is Script:
			if not _load_script(entry, found):
				return false
		elif entry is MonsterDefinition:
			if not _register(entry, found):
				return false
		else:
			push_error("Invalid monster manifest entry")
			return false
	monsters = found
	return true


## 旧记录与脚本定义共用存档物种号。只写临时索引，全表通过后才替换当前目录。
func _register(monster: Resource, found: Dictionary[int, Resource]) -> bool:
	if monster.id < 0:
		push_error("Invalid monster id: %d" % monster.id)
		return false
	if found.has(monster.id):
		push_error("Duplicate monster id in manifest: %d" % monster.id)
		return false
	found[monster.id] = monster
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
	if not monster.text_keys.has("name") or \
			not ResourceLoader.exists(monster.scene_path, "PackedScene"):
		push_error("Monster content requires a name translation key and scene: %s" % script_path)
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
	return _register(monster, found)
