extends RefCounted
## 将动画 identity 映射到本游戏的场景目录；播放器只消费映射结果。
## 结果按 identity 缓存，目录或提供者配置修改后需重启项目。

static var _scene_paths: Dictionary = {}
const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")

const SCENE_ALIASES := {
	"obj/f_emoticon": "res://game/field/actors/f_emoticon/f_emoticon.tscn",
	"special/monster_transform": "res://content/monsters/mon2/m_b_998_1/m_b_998_1.tscn",
	"special/battle_grave": "res://content/monsters/mon2/m_b_999_1/m_b_999_1.tscn",
}


static func scene_path(identity: String) -> String:
	if _scene_paths.has(identity):
		return _scene_paths[identity]
	if SCENE_ALIASES.has(identity):
		_scene_paths[identity] = SCENE_ALIASES[identity]
		return _scene_paths[identity]
	var scope := identity.get_slice("/", 0)
	var name := identity.get_file()
	if scope in ["mon1", "mon2"]:
		var number := name.get_slice("_", 2)
		if number.is_valid_int():
			var catalog: Variant = AssetCatalog.load_monster_content_catalog()
			if catalog == null:
				return ""
			var monster: Resource = catalog.monsters.get(number.to_int())
			if monster is MonsterContent:
				var packed: PackedScene = monster.scene
				if packed == null:
					return ""
				_scene_paths[identity] = packed.resource_path
				return _scene_paths[identity]
			if monster is MonsterDefinition:
				var monster_path := "res://content/monsters/" + identity + "/" + name + ".tscn"
				_scene_paths[identity] = monster_path
				return monster_path
		return ""
	var dir := ""
	match scope:
		"hero":
			dir = "res://content/actors/hero/" + name + "/"
		"npc":
			dir = "res://content/actors/npc/" + name + "/"
		"face":
			dir = "res://content/actors/portrait/" + name + "/"
		"obj":
			if name.begins_with("obj_f_"):
				dir = "res://game/field/map/map_actor/" + name + "/"
			elif name.begins_with("b_"):
				dir = "res://content/monsters/" + name + "/"
			else:
				dir = "res://game/prime/title/" + name + "/"
		_:
			dir = "res://game/prime/title/" + name + "/"
	var path := dir + name + ".tscn"
	_scene_paths[identity] = path
	return path
