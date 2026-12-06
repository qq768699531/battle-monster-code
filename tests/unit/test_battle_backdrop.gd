extends "res://tests/unit/gut_case.gd"

## 战斗背景按当前地图选：世界地图图标 → 两套候选 → 每场随机一套（原生 `BattleCanvas_load:42-59`），
## 再由 `Battle_Map_resLOAD` 装 a／b／c／d 四层（`field.gd.present_backdrop()`）。

const BattleBackdrop = preload("res://game/battle/presentation/battle_backdrop/battle_backdrop.gd")
const FieldScene = preload("res://game/battle/field/field.tscn")
const SkillBannerScene = preload("res://game/battle/presentation/skill_banner/skill_banner.tscn")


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
	assert_gt(field.get_node("BackdropBase/Viewport/Background").get_child_count(), 0, "后景层已装")
	assert_gt(field.get_node("BackdropBase/Viewport/Ground").get_child_count(), 0, "地面层已装")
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
	assert_eq(field.camera, Vector2(2, 49), "设置焦点不再自行推进镜头")
	field.camera_player.advance(0.05)
	assert_eq(field.camera, Vector2(2, 53))
	field.set_focus(Vector2(202.3, 184.7))
	assert_eq(field.camera, Vector2(2, 53), "重复刷新不改变同一动画的进度")
	field.camera_player.advance(0.8)
	assert_eq(field.camera, Vector2(2, 66), "片段结束归到目标像素，不能留下整数尾差")
	for name: String in ["BackdropBase/Viewport/Background", "BackdropBase/Viewport/Ground",
			"BackdropFront/Viewport/Foreground", "Top"]:
		assert_eq((field.get_node(name) as Node2D).position, -field.camera,
			"每层使用相同的整数镜头原点")


func test_camera_retargets_without_rewinding_or_rounding_its_start() -> void:
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	field.set_focus(Vector2(202, 182))
	field.camera_player.advance(0.025)
	assert_eq(field.camera, Vector2(2, 79), "镜头在两个原生关键帧之间已经移动")
	var before: Vector2 = field._camera_position
	field.set_focus(field.load_focus())
	assert_eq(field._camera_position, before, "换焦点不重置旧轨道，也不把连续起点取整")
	field.camera_player.advance(0.025)
	assert_gt(field._camera_position.y, before.y, "从当前点转向新焦点")
	field.reset_camera()
	field.camera_player.advance(1.0)
	assert_eq(field.camera, Vector2(2, 82), "立即定位后旧动画不再改写镜头")


func test_camera_moves_actors_and_transients_without_a_battle_refresh() -> void:
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	field._place_actors([{"hp": 1}, {"hp": 1}, {"hp": 1}])
	var actor_before: Vector2 = field.actor_render_position(0)
	var visuals: Array[Node2D] = [
		field._next_hit(), field.capture_hero,
	]
	var starts: Array[Vector2] = []
	for visual: Node2D in visuals:
		starts.append(visual.position)
	var number: Control = field._next_popup()
	number.present(Vector2(120, 100), 10)
	field.set_focus(Vector2(202, 182))
	field.camera_player.advance(0.025)
	var shift := Vector2(0, 3)
	assert_eq(field.actor_render_position(0), actor_before + shift,
		"行动帧之间精灵与背景同步移动")
	for index in visuals.size():
		assert_eq(visuals[index].position, starts[index] + shift,
			"命中特效和捕获主角不能留在旧镜头")
	assert_eq(number.position, Vector2(120, 100) + shift, "已有伤害数字跟随同一镜头")


func test_tiled_backdrops_render_in_isolated_logical_viewports() -> void:
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	var base: SubViewportContainer = field.get_node("BackdropBase")
	var front: SubViewportContainer = field.get_node("BackdropFront")
	for container: SubViewportContainer in [base, front]:
		var viewport: SubViewport = container.get_child(0)
		assert_eq(viewport.size, Vector2i(400, 240))
		assert_true(viewport.transparent_bg)
		assert_eq(container.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
		assert_eq(container.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_ne(base.get_child(0).world_2d, front.get_child(0).world_2d, "前后景不能共享画布")
	assert_lt(base.get_index(), field.get_node("Actors").get_index())
	assert_gt(front.get_index(), field.get_node("Hits").get_index())
	assert_lt(front.get_index(), field.get_node("Top").get_index())


func test_scaled_tiled_layers_remain_seamless_as_camera_moves() -> void:
	var screen := SubViewport.new()
	screen.size = Vector2i(500, 300)
	screen.transparent_bg = true
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	screen.world_2d = World2D.new()
	add_child(screen)
	var field: Control = FieldScene.instantiate()
	screen.add_child(field)
	field.scale = Vector2(1.25, 1.25)
	field.get_node("Hud").hide()
	for role: String in ["back", "front"]:
		var host: Node2D = field._backdrop_host(role)
		for column in 2:
			var tile := ColorRect.new()
			tile.color = Color.RED if role == "back" else Color(0, 1, 0, 0.5)
			tile.position = Vector2(column * 200, 0 if role == "back" else 160)
			tile.size = Vector2(200, 320 if role == "back" else 160)
			host.add_child(tile)
	for camera_y in [2, 42]:
		field._set_camera(Vector2(2, camera_y))
		for tick in 3:
			await RenderingServer.frame_post_draw
		var image := screen.get_texture().get_image()
		for x in range(246, 250):
			var back := image.get_pixel(x, int((80 - camera_y) * 1.25))
			var front := image.get_pixel(x, int((200 - camera_y) * 1.25))
			assert_gt(back.r, 0.95, "镜头移动时后景拼接处不能露缝")
			assert_almost_eq(front.r, 0.5, 0.03, "前景透明混合应保留后景")
			assert_almost_eq(front.g, 0.5, 0.03, "前景透明混合不能重复乘透明度")
	field.get_node("BackdropBase/Viewport").render_target_update_mode = SubViewport.UPDATE_DISABLED
	field.get_node("BackdropFront/Viewport").render_target_update_mode = SubViewport.UPDATE_DISABLED
	field.queue_free()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	screen.queue_free()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


func test_skill_dim_reaches_each_backdrop_layer() -> void:
	var field: Control = FieldScene.instantiate()
	add_child(field)
	field._dim_backdrop(3)
	var player: AnimationPlayer = field.get_node("DimPlayer")
	player.advance(0.15)
	for role: String in BattleBackdrop.ROLES:
		assert_almost_eq(field._backdrop_host(role).modulate.r, 0.25, 0.001)
	field._dim_backdrop(-1)
	for role: String in BattleBackdrop.ROLES:
		assert_eq(field._backdrop_host(role).modulate, Color.WHITE)
	field.queue_free()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


func test_skill_banner_uses_native_portrait_anchor_and_clip() -> void:
	var screen := SubViewport.new()
	screen.size = Vector2i(400, 240)
	screen.transparent_bg = true
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(screen)
	var banner: Control = SkillBannerScene.instantiate()
	screen.add_child(banner)
	banner.show_skill({"species": 13, "direction": BattleSide.Code.PLAYER}, 5, "")
	assert_eq([banner.portrait.scale, banner.portrait.position],
		[Vector2.ONE, Vector2(253, 19)], "立绘保持原尺寸和原生锚点")
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var with_portrait := screen.get_texture().get_image()
	banner.portrait.visible = false
	await RenderingServer.frame_post_draw
	var without_portrait := screen.get_texture().get_image()
	var inside := 0
	var outside := 0
	for y in range(240):
		for x in range(400):
			if with_portrait.get_pixel(x, y) != without_portrait.get_pixel(x, y):
				if y >= 44 and y < 82:
					inside += 1
				else:
					outside += 1
	assert_true(inside > 0 and outside == 0, "立绘只在黑带的裁剪范围内绘制")
	banner.show_skill({"species": 13, "direction": BattleSide.Code.ENEMY}, 0, "")
	assert_eq([banner.portrait.scale, banner.portrait.position],
		[Vector2.ONE, Vector2(51, 1)], "敌方开场窄带也保留原尺寸和镜像锚点")
	screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
	screen.queue_free()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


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
