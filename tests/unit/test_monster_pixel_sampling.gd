extends "res://tests/unit/gut_case.gd"

const AnimationView = preload("res://engine/anim/monster_animation/monster_animation.tscn")
const FieldLayers = preload("res://game/field/actors/actor_layers/actor_layers.tscn")
const BattlePose = preload("res://game/battle/presentation/pose/pose.tscn")
const BattleField = preload("res://game/battle/field/field.tscn")
const BLEND_SHADERS: Array[Shader] = [
	preload("res://engine/anim/native_blend/native_blend_mix.gdshader"),
	preload("res://engine/anim/native_blend/native_blend_add.gdshader"),
	preload("res://engine/anim/native_blend/native_blend_mul.gdshader"),
]
const BLEND_MODES: Array[int] = [14, 22, 20]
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


func test_pixel_coverage_at_subpixel_boundaries() -> void:
	var reference_screen: SubViewport = _screen("mon2/m_b_017_1", 1.0, false)
	var screens: Array[SubViewport] = []
	var factors: Array[float] = [1.01, 1.25, 1.33, 1.5, 1.75]
	var offsets: Array[float] = [-0.004, -0.0002, -0.000061, 0.000061, 0.0002, 0.004, 0.25, 0.6]
	for factor: float in factors:
		for offset: float in offsets:
			screens.append(_screen("mon2/m_b_017_1", factor, true, false, Vector2(offset, offset)))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var reference: Image = reference_screen.get_texture().get_image()
	for factor_index: int in factors.size():
		for offset_index: int in offsets.size():
			var screen: SubViewport = screens[factor_index * offsets.size() + offset_index]
			var actor: Node2D = screen.get_child(0)
			var errors: int = _pixel_mismatches(reference, screen.get_texture().get_image(),
				actor.scale.x, actor.position)
			assert_eq(errors, 0, "factor=%s position=%s" % [factors[factor_index], actor.position])


func _pixel_mismatches(reference: Image, actual: Image, factor: float, position: Vector2) -> int:
	var errors: int = 0
	for y: int in range(50, 180):
		for x: int in range(50, 190):
			var source_x: int = floori((float(x) + 0.5 - float(position.x)) / factor + CENTER.x)
			var source_y: int = floori((float(y) + 0.5 - float(position.y)) / factor + CENTER.y)
			if reference.get_pixel(source_x, source_y) != actual.get_pixel(x, y):
				errors += 1
	return errors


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


func test_native_blends_and_atlas_flips() -> void:
	var screens: Array[SubViewport] = []
	for index: int in BLEND_SHADERS.size():
		screens.append(_blended_screen(index, 1.0, false, 0.0))
		for offset: float in [0.000061, 0.0002, 0.004]:
			screens.append(_blended_screen(index, 1.25, true, offset))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for index: int in BLEND_SHADERS.size():
		var reference: Image = screens[index * 4].get_texture().get_image()
		for offset_index: int in range(1, 4):
			var screen: SubViewport = screens[index * 4 + offset_index]
			var actor: Node2D = screen.get_child(0)
			assert_eq(_pixel_mismatches(reference, screen.get_texture().get_image(), 1.25, actor.position),
				0, "原生混合和图集翻转必须保持一致: %d %d" % [index, offset_index])


func test_expanded_coverage_preserves_native_blend_backgrounds() -> void:
	var screens: Array[SubViewport] = []
	for index: int in BLEND_SHADERS.size():
		screens.append(_blended_screen(index, 1.0, false, 0.0))
		screens.append(_blended_screen(index, 1.0, true, 0.0))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for index: int in BLEND_SHADERS.size():
		var reference: Image = screens[index * 2].get_texture().get_image()
		var actual: Image = screens[index * 2 + 1].get_texture().get_image()
		assert_eq(actual.get_data(), reference.get_data(),
			"透明覆盖不得改变原生混合模式 %d 的背景或像素" % BLEND_MODES[index])


func _blended_screen(index: int, factor: float, aligned: bool, offset: float) -> SubViewport:
	var screen: SubViewport = _screen("mon2/m_b_017_1", factor, aligned, false, Vector2(offset, offset))
	var actor: Node2D = screen.get_child(0)
	actor.set_shadow_visible(false)
	var background: ColorRect = ColorRect.new()
	background.size = Vector2(256, 256)
	background.color = Color(0.3, 0.5, 0.7, 1.0)
	background.z_index = -1
	screen.add_child(background)
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = BLEND_SHADERS[index]
	material.set_shader_parameter("native_mode", BLEND_MODES[index])
	material.set_shader_parameter("native_alpha", 8)
	for layer: Sprite2D in actor.visible_sprites():
		layer.material = material
		layer.flip_h = true
		layer.flip_v = true
	return screen


func test_centered_layers_and_offsets() -> void:
	var screens: Array[SubViewport] = []
	for aligned: bool in [false, true]:
		var screen: SubViewport = _screen("mon2/m_b_017_1", 1.0, aligned)
		var actor: Node2D = screen.get_child(0)
		actor.set_shadow_visible(false)
		for layer: Sprite2D in actor.visible_sprites():
			layer.centered = true
			layer.offset = Vector2(0.25, 0.25)
		screens.append(screen)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var reference: Image = screens[0].get_texture().get_image()
	var actual: Image = screens[1].get_texture().get_image()
	assert_true(reference.get_data() == actual.get_data(), "部件的中心与偏移不能改变纹素选择")


func test_expanded_geometry_respects_atlas_region() -> void:
	var image: Image = Image.create(7, 7, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	for y: int in 3:
		for x: int in 3:
			image.set_pixel(x + 2, y + 2, Color8(20 + x * 40, 30 + y * 40, 160, 255))
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.atlas = ImageTexture.create_from_image(image)
	atlas.region = Rect2(2, 2, 3, 3)
	var padded_atlas: AtlasTexture = atlas.duplicate() as AtlasTexture
	padded_atlas.margin = Rect2(1, 1, 2, 2)
	var nested_atlas: AtlasTexture = AtlasTexture.new()
	nested_atlas.atlas = padded_atlas
	nested_atlas.region = Rect2(0, 0, 5, 5)
	nested_atlas.margin = Rect2(1, 0, 3, 2)
	var screens: Array[SubViewport] = [
		_atlas_screen(atlas, 1.25, 0.0002, false, 0.0, 0.0, Vector2i.ZERO),
		_atlas_screen(atlas, 1.0, 0.0, true, 0.0, 0.0, Vector2i.ZERO),
		_atlas_screen(atlas, 1.5, -0.000061, true, 0.0, 0.0, Vector2i.ZERO),
		_atlas_screen(atlas, 1.33, 0.0002, true, 0.4, 0.27, Vector2i(1, 0)),
		_atlas_screen(atlas, 1.5, -0.000061, false, -0.3, -0.2, Vector2i(0, 1)),
		_atlas_screen(padded_atlas, 1.25, 0.0002, true, 0.0, 0.0, Vector2i.ZERO),
		_atlas_screen(padded_atlas, 1.33, 0.0002, false, 0.4, 0.27, Vector2i(1, 0)),
		_atlas_screen(nested_atlas, 1.5, 0.0002, false, 0.3, -0.2, Vector2i(1, 1)),
		_atlas_screen(atlas, 0.5, 0.0002, false, 0.3, 0.0, Vector2i.ZERO),
	]
	var mirrored: SubViewport = _atlas_screen(atlas, 1.0, -0.0002, true, 0.3, 0.27, Vector2i(1, 0))
	var mirrored_actor: Node2D = mirrored.get_child(0)
	mirrored_actor.scale = Vector2(-1.25, 0.8)
	screens.append(mirrored)
	var partial: SubViewport = _atlas_screen(padded_atlas, 1.25, 0.004, false, 0.0, 0.0, Vector2i(1, 0))
	var partial_actor: Node2D = partial.get_child(0)
	for layer: Sprite2D in partial_actor.visible_sprites():
		if layer.texture == padded_atlas:
			layer.region_enabled = true
			layer.region_rect = Rect2(0, 0, 4, 4)
			layer.hframes = 2
			layer.vframes = 2
			layer.frame_coords = Vector2i(1, 1)
	screens.append(partial)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for screen: SubViewport in screens:
		_check_atlas_pixels(screen, image)


func _atlas_screen(atlas: AtlasTexture, factor: float, offset: float, centered: bool,
		layer_rotation: float, actor_rotation: float, flips: Vector2i) -> SubViewport:
	var screen: SubViewport = _screen("mon2/m_b_017_1", factor, true, false, Vector2(offset, offset))
	var actor: Node2D = screen.get_child(0)
	actor.set_shadow_visible(false)
	var target: Sprite2D
	for layer: Sprite2D in actor.visible_sprites():
		if not layer.is_visible_in_tree():
			continue
		if target == null and layer.texture != null:
			target = layer
		else:
			layer.hide()
	assert_not_null(target)
	target.texture = atlas
	target.position = Vector2.ZERO
	if layer_rotation != 0.0:
		target.position = Vector2(0.35, -0.27)
	target.centered = centered
	target.rotation = layer_rotation
	target.flip_h = flips.x != 0
	target.flip_v = flips.y != 0
	actor.rotation = actor_rotation
	return screen


func _check_atlas_pixels(screen: SubViewport, image: Image) -> void:
	var actor: Node2D = screen.get_child(0)
	var target: Sprite2D
	for layer: Sprite2D in actor.visible_sprites():
		if layer.is_visible_in_tree() and layer.texture != null:
			target = layer
	var actual: Image = screen.get_texture().get_image()
	var screen_to_actor: Transform2D = actor.global_transform.affine_inverse()
	var actor_to_layer: Transform2D = actor._layer_transform(target).affine_inverse()
	var mismatches: int = 0
	for y: int in range(120, 136):
		for x: int in range(120, 136):
			var actor_point: Vector2 = screen_to_actor * Vector2(float(x) + 0.5, float(y) + 0.5)
			var logical: Vector2 = actor_point.floor() + Vector2(0.5, 0.5)
			var expected: Color = _atlas_pixel(image, target, actor_to_layer * logical)
			if actual.get_pixel(x, y) != expected:
				mismatches += 1
	assert_eq(mismatches, 0, "图集裁剪和纹素选择")


func _atlas_pixel(image: Image, target: Sprite2D, local: Vector2) -> Color:
	var bounds: Rect2 = target.get_rect()
	if not bounds.has_point(local):
		return Color(0.0, 0.0, 0.0, 0.0)
	var source: Vector2i = Vector2i((local - bounds.position).floor())
	if target.flip_h:
		source.x = int(bounds.size.x) - 1 - source.x
	if target.flip_v:
		source.y = int(bounds.size.y) - 1 - source.y
	source += target.frame_coords * Vector2i(bounds.size)
	if target.region_enabled:
		source += Vector2i(target.region_rect.position)
	var texture: Texture2D = target.texture
	while texture is AtlasTexture:
		var atlas: AtlasTexture = texture as AtlasTexture
		source += Vector2i(atlas.region.position - atlas.margin.position)
		if not atlas.region.has_point(Vector2(source) + Vector2(0.5, 0.5)):
			return Color(0.0, 0.0, 0.0, 0.0)
		texture = atlas.atlas
	return image.get_pixelv(source)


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
