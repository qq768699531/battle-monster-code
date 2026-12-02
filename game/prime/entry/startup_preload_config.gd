extends RefCounted
## 启动预载的游戏组装：目录顺序决定加载优先级，地图单独节流以降低欢迎页峰值。

const StartupPreload = preload("res://engine/data/startup_preload/startup_preload.gd")


static func create(map_directory: String) -> StartupPreload:
	var scenes := PackedStringArray(["tscn"])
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
			{"root": "res://content/monsters", "extensions": scenes},
		]
	)
