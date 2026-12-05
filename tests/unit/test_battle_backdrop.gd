extends "res://tests/unit/gut_case.gd"

## 战斗背景按当前地图选：世界地图图标 → 两套候选 → 每场随机一套（原生 `BattleCanvas_load:42-59`），
## 再由 `Battle_Map_resLOAD` 装 a／b／c／d 四层（`field.gd.present_backdrop()`）。

const BattleBackdrop = preload("res://game/battle/presentation/battle_backdrop/battle_backdrop.gd")
const FieldScene = preload("res://game/battle/field/field.tscn")


## 12 字节图标表：图标 0/1/2/3/4/5 各两套；图标 1、2、5 两套相同。
func test_backdrop_id_follows_the_world_map_icon() -> void:
	assert_eq([BattleBackdrop.id_for_icon(0, 0), BattleBackdrop.id_for_icon(0, 1)], [11, 12],
		"图标 0 → 1 组的两套后景")
	assert_eq([BattleBackdrop.id_for_icon(1, 0), BattleBackdrop.id_for_icon(1, 1)], [21, 21],
		"图标 1 → 2 组（21 两选相同）")
	assert_eq([BattleBackdrop.id_for_icon(2, 0), BattleBackdrop.id_for_icon(3, 0),
		BattleBackdrop.id_for_icon(3, 1)], [31, 13, 22], "图标 2 → 城堡、图标 3 → 13／22")
	assert_eq([BattleBackdrop.id_for_icon(4, 0), BattleBackdrop.id_for_icon(4, 1),
		BattleBackdrop.id_for_icon(5, 1)], [41, 42, 51], "图标 4 → 41／42、图标 5 → 51")
	assert_eq([BattleBackdrop.id_for_network(8), BattleBackdrop.id_for_network(9)], [51, 11],
		"联网战斗的九套随机表循环")


## 每个背景号的每一层都要有可加载的场景（生成器产物缺失时在这里就报）。
func test_every_backdrop_layer_scene_loads() -> void:
	var broken: Array[String] = []
	for id: int in BattleBackdrop.SCENES:
		for role: String in BattleBackdrop.layers(id):
			if load(BattleBackdrop.scene_path(id, role)) == null:
				broken.append("%d/%s" % [id, role])
	assert_eq(broken, [] as Array[String], "缺失的战斗背景层场景")


## 装配：地图 0（世界地图图标 0）→ 11／12，后景与地面各装一层场景。
func test_field_mounts_the_backdrop_for_the_map() -> void:
	var field: Control = FieldScene.instantiate()
	field.configure(AssetCatalog)
	assert_eq(BattleBackdrop.icon_for_map(AssetCatalog.load_world_map(), 0), 0,
		"地图 0 的世界地图图标是 0")
	assert_true(field.present_backdrop(0), "装背景成功")
	assert_true(int(field.backdrop_id) in [11, 12], "图标 0 只会选 11／12")
	assert_gt(field.get_node("Background").get_child_count(), 0, "后景层已装")
	assert_gt(field.get_node("Ground").get_child_count(), 0, "地面层已装")
	field.free()


func test_field_mounts_network_backdrop() -> void:
	var field: Control = FieldScene.instantiate()
	field.configure(AssetCatalog)
	assert_true(field.present_network_backdrop())
	assert_true(field.backdrop_id in BattleBackdrop.NETWORK_TABLE)
	field.free()


func test_camera_and_backdrop_layers_share_integer_pixels() -> void:
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	field.set_focus(Vector2(202.7, 167.8), true)
	assert_eq(field.camera, Vector2(2, 49))
	field.set_focus(Vector2(202.3, 184.7))
	assert_eq(field.camera, Vector2(2, 53))
	for name: String in ["Background", "Ground", "Foreground", "Top"]:
		assert_eq((field.get_node(name) as Node2D).position, -field.camera,
			"每层使用相同的整数镜头原点")


## 森林背景的 d 层在原生是 `mode` 7 = LINEAR_DODGE（叶隙光／光柱）：场景里必须挂加色材质，
## 否则那一层的黑底会按普通混合盖成一条黑色斜带。
func test_forest_top_layer_draws_with_linear_dodge() -> void:
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	field.backdrop_id = 11
	field._fill_backdrop()
	var top_scene: Node = field.get_node("Top").get_child(0)
	var sprite: Sprite2D = null
	for child in top_scene.get_children():
		if child is Sprite2D:
			sprite = child
	assert_not_null(sprite, "d 层有精灵")
	assert_true(sprite.material is ShaderMaterial, "d 层挂原生混合材质")
	assert_eq(int(sprite.material.get_shader_parameter("native_mode")), 22, "LINEAR_DODGE 加色")
