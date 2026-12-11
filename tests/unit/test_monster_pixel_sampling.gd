extends "res://tests/unit/gut_case.gd"

const AnimationView = preload("res://engine/anim/monster_animation/monster_animation.tscn")
const FieldLayers = preload("res://game/field/actors/actor_layers/actor_layers.tscn")
const BattlePose = preload("res://game/battle/presentation/pose/pose.tscn")
const BattleField = preload("res://game/battle/field/field.tscn")
const FACTORS := [1.0, 1.25, 1.33, 1.5, 2.0]
const CENTER := Vector2(128, 128)


func test_sampling_scope_in_composed_scenes() -> void:
	var ui := AnimationView.instantiate()
	assert_false(ui.pixel_aligned_sampling, "共享精灵组件默认不改变 UI")
	ui.free()
	for entry: Array in [[FieldLayers, &"Monster"], [BattlePose, &"Monster"],
			[BattleField, &"CaptureHero"]]:
		var state: SceneState = entry[0].get_state()
		var enabled := _sampling_enabled(state, entry[1])
		assert_true(enabled, "组合场景实例根节点必须启用共同采样: %s" % entry[1])


func _sampling_enabled(state: SceneState, target: StringName) -> bool:
	var enabled := false
	for node: int in state.get_node_count():
		if state.get_node_name(node) != target:
			continue
		for property: int in state.get_node_property_count(node):
			if state.get_node_property_name(node, property) == &"pixel_aligned_sampling":
				enabled = state.get_node_property_value(node, property)
	return enabled


func test_field_and_battle_pixels_at_fractional_scales() -> void:
	var cases := ["mon1/m_f_017", "mon2/m_b_017_1"]
	var screens: Array[SubViewport] = []
	for identity: String in cases:
		screens.append(_screen(identity, 1.0, false))
		screens.append(_screen(identity, 1.5, false))
		for factor: float in FACTORS:
			screens.append(_screen(identity, factor, true))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for group: int in cases.size():
		var offset := group * (FACTORS.size() + 2)
		var reference := screens[offset].get_texture().get_image()
		var baseline := screens[offset + 1].get_texture().get_image()
		assert_true(_has_hole(reference, baseline, 1.5), "真实图层应复现原始缩放缝隙: " + cases[group])
		for index: int in FACTORS.size():
			var actual := screens[offset + 2 + index].get_texture().get_image()
			assert_true(_same_pixels(reference, actual, FACTORS[index]),
				"%s × %s 的逻辑像素采样" % [cases[group], FACTORS[index]])


func _screen(identity: String, factor: float, aligned: bool, locked: bool = false,
		offset: Vector2 = Vector2.ZERO) -> SubViewport:
	var screen := SubViewport.new()
	screen.size = Vector2i(256, 256)
	screen.transparent_bg = true
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	screen.world_2d = World2D.new()
	add_child_autofree(screen)
	var actor := AnimationView.instantiate()
	actor.pixel_aligned_sampling = aligned
	screen.add_child(actor)
	actor.position = CENTER + offset
	actor.scale = Vector2.ONE * factor
	actor.set_manual(true)
	actor.set_alpha_locked(locked)
	assert_true(actor.present(identity, AniAction.Clip.IDLE, 0, true), identity)
	return screen


func test_fractional_offsets_preserve_opaque_pixels() -> void:
	var identities: Array[String] = ["mon2/m_b_000_1", "mon2/m_b_017_1",
		"mon2/m_b_049_1", "mon2/m_b_062_1", "mon2/m_b_086_1"]
	var offsets: Array[Vector2] = [Vector2(0.25, 0.25), Vector2(0.6, 0.7)]
	var screens: Array[SubViewport] = []
	for identity: String in identities:
		screens.append(_screen(identity, 1.0, true))
		for offset: Vector2 in offsets:
			screens.append(_screen(identity, 1.25, true, false, offset))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for group: int in identities.size():
		var reference: Image = screens[group * 3].get_texture().get_image()
		for index: int in offsets.size():
			var actual: Image = screens[group * 3 + index + 1].get_texture().get_image()
			assert_eq(_missing_opaque_pixels(reference, actual, offsets[index]), 0,
				"%s offset %s missing opaque pixels" % [identities[group], offsets[index]])


func _missing_opaque_pixels(reference: Image, actual: Image, offset: Vector2) -> int:
	var missing: int = 0
	for y: int in range(50, 180):
		for x: int in range(50, 190):
			var source: Vector2 = (Vector2(x + 0.5, y + 0.5) - CENTER - offset) / 1.25 + CENTER
			if reference.get_pixel(floori(source.x), floori(source.y)).a > 0.9 and \
					actual.get_pixel(x, y).a < 0.1:
				missing += 1
	return missing


func test_canvas_scaling_matches_actor_scaling() -> void:
	var screens: Array[SubViewport] = []
	for factor: float in [1.25, 1.5, 1.33]:
		screens.append(_screen("mon2/m_b_017_1", factor, true))
		var canvas_screen: SubViewport = _screen("mon2/m_b_017_1", 1.0, true)
		canvas_screen.canvas_transform = Transform2D(0.0, Vector2.ONE * factor, 0.0,
			CENTER * (1.0 - factor))
		screens.append(canvas_screen)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for index: int in 3:
		var reference: Image = screens[index * 2].get_texture().get_image()
		var actual: Image = screens[index * 2 + 1].get_texture().get_image()
		assert_true(reference.get_data() == actual.get_data(),
			"canvas 缩放和角色缩放应一致: %d" % index)
	for screen: SubViewport in screens:
		var actor: Node2D = screen.get_child(0)
		actor.modulate.a = 0.5
		assert_true(actor.present("mon2/m_b_017_1", AniAction.Clip.SKILL, 0, true))
		actor.advance(FramePacing.NATIVE_FRAME_SECONDS)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for index: int in 3:
		assert_true(screens[index * 2].get_texture().get_image().get_data() ==
			screens[index * 2 + 1].get_texture().get_image().get_data(),
			"半透明动态帧的 canvas 缩放应一致: %d" % index)


func _source_pixel(position: Vector2i, factor: float) -> Vector2i:
	return Vector2i((Vector2(position) + Vector2(0.5, 0.5) - CENTER) / factor + CENTER)


func _has_hole(reference: Image, actual: Image, factor: float) -> bool:
	for y: int in range(50, 180):
		for x: int in range(50, 190):
			var point := Vector2i(x, y)
			var source := _source_pixel(point, factor)
			if reference.get_pixelv(source).a > 0.9 and actual.get_pixelv(point).a < 0.1 \
					and actual.get_pixel(x, y - 1).a > 0.9 and actual.get_pixel(x, y + 1).a > 0.9:
				return true
	return false


func _same_pixels(reference: Image, actual: Image, factor: float) -> bool:
	var size := roundi(200.0 * factor)
	var expected := reference.get_region(Rect2i(28, 28, 200, 200))
	expected.resize(size, size, Image.INTERPOLATE_NEAREST)
	var offset := (size - 256) / 2
	var region := Rect2i(50, 50, 140, 130)
	expected = expected.get_region(Rect2i(region.position + Vector2i(offset, offset), region.size))
	return expected.get_data() == actual.get_region(region).get_data()


func test_dynamic_skill_and_rotation() -> void:
	var screens: Array[SubViewport] = []
	var actors: Array[Node] = []
	var cases := [
		[1.0, false, 0.0], [1.33, true, 0.0], [1.5, true, 0.0], [2.0, true, 0.0],
		[2.0, false, 0.0], [2.0, false, 0.3], [2.0, true, 0.3],
	]
	for entry: Array in cases:
		var screen := _screen("mon2/m_b_017_1", entry[0], entry[1])
		var actor := screen.get_child(0)
		actor.rotation = entry[2]
		actor.modulate.a = 0.5
		assert_true(actor.present("mon2/m_b_017_1", AniAction.Clip.SKILL, 0, true))
		screens.append(screen)
		actors.append(actor)
	for frame: int in 2:
		if frame > 0:
			for actor: Node in actors:
				actor.advance(FramePacing.NATIVE_FRAME_SECONDS)
		await RenderingServer.frame_post_draw
		var reference := screens[0].get_texture().get_image()
		for index: int in [1, 2, 3]:
			assert_true(_same_pixels(reference, screens[index].get_texture().get_image(), cases[index][0]),
				"技能动态帧的非整数缩放采样")
		assert_true(screens[3].get_texture().get_image().get_data() ==
			screens[4].get_texture().get_image().get_data(), "半透明动态帧保持原混合")
		var before := screens[5].get_texture().get_image()
		var after := screens[6].get_texture().get_image()
		var metrics := before.compute_image_metrics(after, false)
		assert_lte(float(metrics.mean), 0.01, "旋转采样差异只应出现在少量边界像素")


func test_grayscale_and_alpha_lock() -> void:
	var screens: Array[SubViewport] = []
	var actors: Array[Node] = []
	for aligned: bool in [false, true]:
		var screen := _screen("mon2/m_b_017_1", 2.0, aligned, true)
		var actor := screen.get_child(0)
		actor.modulate.a = 0.5
		assert_true(actor.present("mon2/m_b_017_1", AniAction.Clip.SKILL, 0, true))
		screens.append(screen)
		actors.append(actor)
	for grayscale: bool in [true, false]:
		for actor: Node in actors:
			actor.set_grayscale(grayscale)
			actor.advance(FramePacing.NATIVE_FRAME_SECONDS)
		await RenderingServer.frame_post_draw
		assert_true(screens[0].get_texture().get_image().get_data() ==
			screens[1].get_texture().get_image().get_data(), "灰度切换和 alpha 锁定必须保留原混合")


func test_sampling_lifecycle() -> void:
	var connections := RenderingServer.frame_pre_draw.get_connections().size()
	var screen := _screen("mon2/m_b_017_1", 1.5, true)
	var actor := screen.get_child(0)
	await RenderingServer.frame_post_draw
	var material_ref: WeakRef
	for layer: Sprite2D in actor.visible_sprites():
		if layer.material is ShaderMaterial and layer.material.shader.resource_path.ends_with(
				"pixel_sampling_default.gdshader"):
			material_ref = weakref(layer.material)
			break
	assert_not_null(material_ref, "应该创建共享采样材质")
	actor.pixel_aligned_sampling = false
	assert_null(material_ref.get_ref(), "关闭时恢复原材质并释放副本")
	actor.pixel_aligned_sampling = true
	await RenderingServer.frame_post_draw
	for layer: Sprite2D in actor.visible_sprites():
		if layer.material is ShaderMaterial and layer.material.shader.resource_path.ends_with(
				"pixel_sampling_default.gdshader"):
			material_ref = weakref(layer.material)
			break
	assert_not_null(material_ref.get_ref(), "重新开启时恢复采样")
	actor.clear()
	assert_null(material_ref.get_ref(), "清除动画时释放材质副本")
	actor.free()
	assert_eq(RenderingServer.frame_pre_draw.get_connections().size(), connections,
		"销毁时解除渲染回调")
