extends "res://tests/unit/gut_case.gd"

## 战斗精灵的逐帧位移契约：每个能进战斗的 ANI 场景都带 `BattleMotion:position` 轨道
## （转换器从原生 `Battle_Monster_procPosition` 的帧附加字节烤入），值 `Vector4(x, y, mode, dash)`。
##
## 这条测试是「一帧站在哪」从动作表搬进场景动画后的守门人：
## 新增/重导精灵时若漏了轨道，`battle_action` 只能原地不动（运行时会 push_error）。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const AniAction = preload("res://engine/anim/ani_action/ani_action.gd")
## 原生 `Battle_Monster_procPosition` 的 a4：code 0／1／2 → 160／17／0。
const TARGET_DISTANCES := [0.0, 17.0, 160.0]
const SAMPLES := ["mon2/m_b_000_1", "mon2/m_b_049_1", "mon2/m_b_062_1", "mon2/m_b_086_1"]
const BattleScene = preload("res://game/battle/combat/battle.tscn")
const Battle = preload("res://game/battle/combat/battle.gd")


func test_remote_attack_displays_its_projectile() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for actor in [0, 3]:
		var enemy: Dictionary = Battle.make_ball(catalog,
			[35, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		var party: Dictionary = Battle.make_ball(catalog,
			[35, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
		var battle = Battle.new([enemy, {}, {}], [party, {}, {}],
			func(_limit: int) -> int: return 0)
		var view: Control = BattleScene.instantiate()
		add_child_autofree(view)
		assert_true(view.start(battle, null, AssetCatalog))
		battle.actor = actor
		view._display_balls = battle.presentation_balls()
		view._action.reset_poses(battle.balls)
		view._refresh_display()
		view._run("attack", 3 if actor == 0 else 0)
		view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * 2.0)
		var field: Control = view.get_node("Field")
		var projectile: Control = field.get_node("Effects").get_child(0)
		projectile.monster.set_manual(true)
		assert_true(projectile.is_visible_in_tree(), "炽影第 2 帧创建远程特效")
		assert_eq(projectile.monster.playback_state().action, AniAction.Clip.CLONE_A)
		assert_gt(projectile.monster.visible_sprites().size(), 0, "远程特效应有可见图层")
		for sprite: Sprite2D in projectile.monster.visible_sprites():
			assert_false(sprite.texture.get_image().is_invisible(),
				"特效图层的图集区域不能全透明")
		var fills: Array[Dictionary] = projectile.beam_effect.rectangles()
		assert_gt(fills.size(), 0, "不能只画 ANI 小段贴图，必须补绘原版光柱")
		var bounds: Rect2 = fills[0].rect
		for fill: Dictionary in fills:
			bounds = bounds.merge(fill.rect)
		var screen := Rect2(bounds.position + projectile.position, bounds.size)
		assert_gt(screen.size.x, 100.0, "炽影光柱应延伸至屏幕边缘，而不是十几像素的小段")
		assert_eq(screen.size.y, 3.0, "原版第 0 帧为 3 像素高的色带")
		var strip: Sprite2D = projectile.monster.visible_sprites()[0]
		var strip_bounds: Rect2 = projectile.get_global_transform().affine_inverse() \
			* strip.global_transform * strip.get_rect()
		assert_eq(bounds.position.y, strip_bounds.position.y, "光柱与 ANI 末端色带必须齐平")
		assert_almost_eq(screen.position.x if actor == 3 else screen.end.x,
			0.0 if actor == 3 else field.size.x, 0.001)
		view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS)
		fills = projectile.beam_effect.rectangles()
		bounds = fills[0].rect
		for fill: Dictionary in fills:
			bounds = bounds.merge(fill.rect)
		assert_eq(bounds.size.y, strip_bounds.size.y, "ANI 暂停时，光柱不能由战斗步骤独自换帧")
		for frame in range(1, 4):
			projectile.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * (1.5 if frame == 1 else 1.0))
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			fills = projectile.beam_effect.rectangles()
			bounds = fills[0].rect
			for fill: Dictionary in fills:
				bounds = bounds.merge(fill.rect)
			strip = projectile.monster.visible_sprites()[0]
			strip_bounds = projectile.get_global_transform().affine_inverse() \
				* strip.global_transform * strip.get_rect()
			assert_eq(bounds.position.y, strip_bounds.position.y, "光柱与端点共用 ANI 帧")
			assert_eq(bounds.size.y, strip_bounds.size.y, "光柱粗细不能抢跑或滞后")
		view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * 3.0)
		assert_false(projectile.visible, "分身播放结束后光柱随之消失")


func test_body_animation_can_draw_its_own_beam() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemy: Dictionary = Battle.make_ball(catalog,
		[35, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party: Dictionary = Battle.make_ball(catalog,
		[42, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([enemy, {}, {}], [party, {}, {}],
		func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = 3
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	view._run("skill", 0)
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * 8.0)
	var field: Control = view.get_node("Field")
	var pose = field._actors[3].battle_pose
	pose.monster.set_manual(true)
	pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * 8.5)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var fills: Array[Dictionary] = pose.beam_effect.rectangles()
	assert_gt(fills.size(), 0, "物种 42 的光柱由本体技能第 8 帧发出，不依赖分身")


func test_skill_beams_attach_to_overlapping_endcaps() -> void:
	var profiles := preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd") \
		.draw_animation_frames(42, AniAction.Clip.SKILL)
	for direction in [0, 1]:
		var pose = preload("res://game/battle/presentation/pose/pose.tscn").instantiate()
		add_child_autofree(pose)
		pose.present({"species": 42, "direction": direction, "statuses": {}},
			AniAction.Clip.SKILL, 1.0, false)
		pose.monster.set_manual(true)
		# 三次发射：首次边缘重合，后两次原生光柱覆盖端点贴图。
		for frame in [8, 19, 31, 32]:
			pose.monster.restore_playback({"identity": "mon2/m_b_042_1",
				"action": AniAction.Clip.SKILL, "direction": direction, "looped": false,
				"time": (frame + 0.5) * FramePacing.NATIVE_FRAME_SECONDS})
			pose.present_beams(profiles, Vector2(200, 100), direction == 1, 400, frame)
			var fills: Array[Dictionary] = pose.beam_effect.rectangles()
			assert_false(fills.is_empty(), "噬魂战将第 %d 帧应显示光柱" % frame)
			var bounds: Rect2 = fills[0].rect
			for fill: Dictionary in fills:
				bounds = bounds.merge(fill.rect)
			var cap := Rect2()
			for sprite: Sprite2D in pose.monster.visible_sprites():
				var rect: Rect2 = pose.get_global_transform().affine_inverse() \
					* sprite.global_transform * sprite.get_rect()
				if is_equal_approx(rect.size.y, bounds.size.y):
					cap = rect
			assert_true(cap.has_area(), "实际 ANI 第 %d 帧方向 %d 应包含对应光束端点" \
				% [frame, direction])
			assert_eq(bounds.position.y, cap.position.y,
				"光束不能因端点横向重叠而失去纵向对齐")
			assert_eq(bounds.size.y, cap.size.y, "光束粗细与当前 ANI 帧一致")
			assert_almost_eq(bounds.position.x if direction == 1 else bounds.end.x,
				-200.0 if direction == 1 else 200.0, 0.001,
				"光束应延伸至相应屏幕边缘")


func test_battle_scenes_carry_motion_tracks() -> void:
	for identity in SAMPLES:
		var packed: PackedScene = load(MonsterAnimation.scene_path(identity))
		assert_not_null(packed, identity)
		var motion := MonsterAnimation.motion_of(packed)
		assert_false(motion.is_empty(), "%s 没有 BattleMotion 轨道" % identity)
		for action in [AniAction.Clip.ATTACK, AniAction.Clip.SKILL]:
			var frames: Array = motion.get(action, [])
			assert_gt(frames.size(), 0, "%s 的动作 %d 没有逐帧位移" % [identity, action])
			for frame in frames.size():
				var value: Vector4 = frames[frame]
				assert_true([0.0, 1.0].has(value.z), "%s a%d f%d mode 只能是 0/1"
					% [identity, action, frame])
				if value.z == 1.0:
					assert_true(TARGET_DISTANCES.has(value.x), "%s a%d f%d 的 a4 只可能是 0/17/160"
						% [identity, action, frame])
				assert_true(is_finite(value.w), "%s a%d f%d dash 必须是有限数"
					% [identity, action, frame])


## 导出包里场景是二进制 `.scn`：轨道必须原样活下来（动画库与轨道都在 Animation 资源里）。
## 这里用「重存成二进制再读」代替真导出（导出器的整包打包在部分环境跑不完）。
func test_motion_survives_the_binary_scene_layout() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	const BINARY_PATH := "res://build/motion_roundtrip.scn"
	var identity: String = SAMPLES[1]
	var text: PackedScene = load(MonsterAnimation.scene_path(identity))
	var expected := MonsterAnimation.motion_of(text)
	assert_gt(expected.size(), 0, "文本场景没有轨道：用例前提不成立")
	assert_eq(ResourceSaver.save(text, BINARY_PATH), OK, "重存二进制场景失败")
	var binary: PackedScene = load(BINARY_PATH)
	assert_not_null(binary)
	var counts := MonsterAnimation.motion_of(binary)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BINARY_PATH))
	assert_eq(counts, expected, "二进制场景（导出包里的存法）必须读出同一份轨道")


## 冲刺不进轨道，而是片段元数据：原生按**动作内绝对帧号**累计，重播段（绿海龟技能第二段
## 4 帧 × 4 遍）若逐帧烤进轨道，每遍回卷都会把位移弹回起点（表现为来回滚动）。
func test_dash_lives_in_clip_metadata_not_in_tracks() -> void:
	var identity := "mon2/m_b_000_1"
	var packed: PackedScene = load(MonsterAnimation.scene_path(identity))
	assert_not_null(packed)
	var dashes := MonsterAnimation.dash_of(packed)
	assert_true(dashes.has(AniAction.Clip.CLONE_B),
		"绿海龟技能第二段（动作 6）应该带 metadata/battle_dash")
	assert_eq(dashes[AniAction.Clip.CLONE_B], Vector2i(16, 1), "dash 与 k 要来自分段表")
	# 轨道本身不得再带冲刺：所有值都只有定位（w 恒为 0）。
	var motion := MonsterAnimation.motion_of(packed)
	for action: Variant in motion:
		for value: Variant in motion[action]:
			assert_eq((value as Vector4).w, 0.0, "轨道里的 w 只能是 0（冲刺走元数据）")


## 贴身（mode 1）不是所有动作都有，但至少有物种用它——否则说明烤制规则被改坏了。
func test_some_action_targets_the_victim() -> void:
	var found := false
	for identity in SAMPLES:
		var motion := MonsterAnimation.motion_of(
			load(MonsterAnimation.scene_path(identity)) as PackedScene)
		for action: Variant in motion:
			for value: Variant in motion[action]:
				if (value as Vector4).z == 1.0:
					found = true
					break
			if found:
				break
		if found:
			break
	assert_true(found, "没有任何 mode 1（相对受击者）的帧")
