extends RefCounted
## 启动预载的游戏组装：目录顺序决定加载优先级，地图单独节流以降低欢迎页峰值。

const StartupPreload = preload("res://engine/data/startup_preload/startup_preload.gd")
const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")
const MonsterContentCatalog = preload("res://engine/data/monster_content/monster_content_catalog.gd")


static func create(map_directory: String, monsters: MonsterContentCatalog) -> StartupPreload:
	if monsters == null:
		push_error("Monster manifest is required for startup preload")
		return null
	var scenes := PackedStringArray(["tscn"])
	var monster_scenes := PackedStringArray()
	for monster: Resource in monsters.monsters.values():
		if monster is MonsterContent:
			monster_scenes.append(monster.scene.resource_path)
		else:
			for identity: String in [
				"mon1/m_f_%03d" % monster.id,
				"mon2/m_b_%03d_1" % monster.id,
			]:
				monster_scenes.append(AssetCatalog.animation_scene_path(identity))
			var awakened_path: String = AssetCatalog.animation_scene_path("mon2/m_b_%03d_2" % monster.id)
			if ResourceLoader.exists(awakened_path):
				monster_scenes.append(awakened_path)
	for identity: String in ["special/monster_transform", "special/battle_grave"]:
		monster_scenes.append(AssetCatalog.animation_scene_path(identity))
	monster_scenes.sort()
	return StartupPreload.new(
		[
			{"root": "res://engine", "extensions": scenes},
			{"root": "res://game/prime", "extensions": scenes},
			{"root": "res://content/audio/ogg", "extensions": PackedStringArray(["ogg"])},
			{"root": "res://game/battle", "extensions": scenes},
			{"root": "res://game/menu", "extensions": scenes},
			{"root": "res://game/field", "extensions": scenes},
		],
		[{"root": map_directory, "extensions": PackedStringArray(["tscn", "tres"])}],
		[
			{"root": "res://content/actors", "extensions": scenes},
			{"root": "res://content/monsters/b_effect", "extensions": scenes},
			{"root": "res://content/monsters/b_icon", "extensions": scenes},
			{"root": "res://content/monsters/b_icon2", "extensions": scenes},
			{"paths": monster_scenes},
		]
	)
