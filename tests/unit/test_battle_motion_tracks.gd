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
const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")
const ScenePaths = preload("res://content/resource_catalog/animation_scene_paths.gd")


func _clone_frame_budget(species: int, awakened: bool) -> int:
	var identity := MonsterAnimation.battle_identity_for(species, awakened)
	var action := BattleActionProfile.animation_action(species,
		AniAction.AnimationId.CLONE_B, awakened)
	var count := int(MonsterAnimation.frame_counts(identity).get(action, 0))
	var native_count := int(MonsterAnimation.segment_frames(identity).get(action, count))
	return maxi(count, native_count)


func _clear_content_test_cache() -> void:
	for identity: String in ["mon2/m_b_049_1", "mon2/m_b_049_2"]:
		ScenePaths._scene_paths.erase(identity)
		MonsterAnimation._scene_libraries.erase(identity)
		MonsterAnimation._non_looping_libraries.erase(identity)
		MonsterAnimation._clip_names.erase(identity)
		MonsterAnimation._frame_counts.erase(identity)
		MonsterAnimation._native_frames.erase(identity)
		MonsterAnimation._motion.erase(identity)
		MonsterAnimation._dash.erase(identity)


func test_charm_auto_attack_faces_teammate_from_target_side() -> void:
	_check_charm_motion(false)


func test_charm_auto_skill_dashes_toward_teammate() -> void:
	_check_charm_motion(true)


func _check_charm_motion(skill: bool) -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for actor: int in [3, 0]:
		var enemy := Battle.make_ball(catalog, [0, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		var party := Battle.make_ball(catalog, [0, 41, -1, 0, 0, 0, 0, 0, -1, -1], 1)
		var battle := Battle.new([enemy, enemy.duplicate(true), {}],
			[party, party.duplicate(true), {}], func(limit: int) -> int: return limit - 1 if skill else 0)
		var view: Control = BattleScene.instantiate()
		view.name = &"CharmBattle"
		add_child_autofree(view)
		assert_true(view.start(battle, null, AssetCatalog))
		battle.actor = actor
		battle.balls[actor].sp = 10
		battle.balls[actor].statuses[StatusEffect.Code.CHARM] = {"remaining": 1, "stacks": 1}
		var choice := battle.auto_action(true)
		assert_eq(choice.action, "skill" if skill else "attack")
		assert_eq(choice.target, actor + 1)
		view._run(choice.action, choice.target)
		var field: Control = $CharmBattle/Field
		var monster: MonsterAnimation = field._actors[actor].battle_pose.monster
		var facing := BattleSide.Code.PLAYER if actor < 3 else BattleSide.Code.ENEMY
		assert_eq(monster.playback_state().direction, facing, "出手时面向同侧目标")
		# 绿海龟普攻第一帧 form 1、code 0，按目标槽偏移 160。
		# Battle_objGetPosition2 取编队槽，不叠加目标受击时的后仰。
		var base: Vector2 = field.slot_position(actor) - field.slot_position(choice.target)
		var delta: Vector2 = base + field.actor_shift(actor)
		assert_eq(delta, Vector2(160 if actor < 3 else -160, 1))
		if skill:
			# 绿海龟第二段第 7 帧，冲刺为 16 × (6 + 1)，距目标还剩 48。
			view._action._apply(22)
			delta = base + field.actor_shift(actor)
			assert_eq(delta, Vector2(48 if actor < 3 else -48, 1))
		view._state_25()
		var home := BattleSide.Code.ENEMY if actor < 3 else BattleSide.Code.PLAYER
		assert_eq(monster.playback_state().direction, home, "开始归位即恢复阵营朝向")
		view.free()


func test_charm_all_target_clones_face_each_teammate() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemy := Battle.make_ball(catalog, [35, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party := Battle.make_ball(catalog, [62, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle := Battle.new([enemy, {}, {}], [party, party.duplicate(true), party.duplicate(true)],
		func(limit: int) -> int: return limit - 1)
	var view: Control = BattleScene.instantiate()
	view.name = &"CharmClones"
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = 3
	battle.balls[3].sp = 10
	battle.balls[3].statuses[StatusEffect.Code.CHARM] = {"remaining": 3, "stacks": 1}
	var choice := battle.auto_action(true)
	assert_eq(choice.action, "skill")
	view._run(choice.action, choice.target)
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * 7.0)
	var effects := $CharmClones/Field/Effects
	assert_eq(view._action.auxiliary.size(), 2)
	for index in range(view._action.auxiliary.size()):
		assert_eq(view._action.auxiliary[index].target, 4 + index)
		assert_eq(effects.get_child(index).monster.playback_state().direction, BattleSide.Code.ENEMY)


func test_content_attack_drives_battle_hits_and_waits_for_clone() -> void:
	var gameplay: GameplayData = AssetCatalog.load_gameplay_catalog()
	var content_catalog = AssetCatalog.load_monster_content_catalog()
	var original: Resource = content_catalog.monsters[49]
	var content = preload("res://tests/unit/monster_definition_fixture/little.monster.gd").new()
	content.id = 49
	content.clone_events["decoy"] = {"all": true}
	content_catalog.monsters[49] = content
	_clear_content_test_cache()
	var enemy: Dictionary = Battle.make_ball(gameplay, [49, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party: Dictionary = Battle.make_ball(gameplay, [0, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var party_two: Dictionary = Battle.make_ball(gameplay, [0, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([enemy, {}, {}], [party, party_two, {}], func(_limit: int) -> int: return 0)
	battle.balls[0].stats[0] = 1000
	for index in [3, 4]:
		battle.balls[index].hp = 10000
		battle.balls[index].max_hp = 10000
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = 0
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	var field: Control = view.get_node("Field")
	var actor: MonsterAnimation = field._actors[0].battle_pose.monster
	actor.set_manual(true)
	var sounds: Array[int] = []
	view.effect_requested.connect(func(sound_id: int): sounds.append(sound_id))
	view._run("attack", 3)
	assert_eq(view.phase, "action")
	assert_eq(int(battle.balls[3].hp), 10000)
	actor.advance(0.06)
	await get_tree().process_frame
	var after_first: int = battle.balls[3].hp
	assert_lt(after_first, 10000, "方法轨命中后才结算")
	actor.advance(0.05)
	await get_tree().process_frame
	var clone: Control = field.get_node("Effects").get_child(0)
	var second_clone: Control = field.get_node("Effects").get_child(1)
	assert_true(clone.visible and second_clone.visible, "全体分身由方法轨创建")
	clone.monster.set_manual(true)
	second_clone.monster.set_manual(true)
	actor.advance(0.06)
	await get_tree().process_frame
	assert_lt(int(battle.balls[3].hp), after_first, "第二个命中不能丢失")
	assert_true(sounds.has(131), "场景音效事件被转发")
	var after_second: int = battle.balls[3].hp
	actor.advance(0.04)
	actor.advance(0.21)
	assert_eq(battle.turns, 0, "分身尚未结束，不能提前结束行动")
	clone.monster.advance(0.11)
	await get_tree().process_frame
	assert_lt(int(battle.balls[3].hp), after_second, "分身自己的方法轨也能结算命中")
	clone.monster.advance(0.10)
	assert_eq(battle.turns, 0, "其他分身未结束时不能推进回合")
	second_clone.monster.advance(0.11)
	await get_tree().process_frame
	assert_lt(int(battle.balls[4].hp), 10000, "每个分身攻击自己的目标")
	second_clone.monster.advance(0.10)
	assert_eq(battle.turns, 1, "本体和分身结束后只推进一次回合")
	view._action.stop()
	content.awakened_skill_clips.assign([&"battle_attack"])
	battle.actor = 0
	battle.balls[0].feel_state = ItemEffect.FeelState.AWAKENED
	battle.balls[0].sp = 10
	view.phase = "command"
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	actor.set_manual(true)
	var hits: Array[StringName] = []
	field.content_hit_requested.connect(func(hit_id: StringName, _target: int): hits.append(hit_id))
	view._run("skill", 3)
	assert_eq(view.phase, "action")
	assert_true(field.get_node("SkillBanner").visible, "语义技能需要显示技能横幅")
	actor.advance(0.11)
	await get_tree().process_frame
	assert_eq(hits, [&"first"], "觉醒技能使用觉醒动作序列")
	var awakened_clone: Control = field.get_node("Effects").get_child(0)
	var awakened_second_clone: Control = field.get_node("Effects").get_child(1)
	awakened_clone.monster.set_manual(true)
	awakened_second_clone.monster.set_manual(true)
	actor.advance(0.10)
	await get_tree().process_frame
	awakened_clone.monster.advance(0.21)
	awakened_second_clone.monster.advance(0.21)
	await get_tree().process_frame
	assert_eq(battle.turns, 2, "觉醒技能与分身结束后推进回合")
	view.queue_free()
	content_catalog.monsters[49] = original
	_clear_content_test_cache()


func test_green_croc_hidden_pose_does_not_render() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var ball: Dictionary = Battle.make_ball(catalog,
		[62, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var screen := SubViewport.new()
	screen.size = Vector2i(240, 160)
	screen.transparent_bg = true
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	screen.world_2d = World2D.new()
	add_child_autofree(screen)
	var pose: Control = preload("res://game/battle/presentation/pose/pose.tscn").instantiate()
	screen.add_child(pose)
	pose.position = Vector2(120, 110)
	pose.monster.set_manual(true)
	pose.present(ball, AniAction.Clip.SKILL, 1.0, false)
	pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * 6.5)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	assert_false(screen.get_texture().get_image().is_invisible(), "隐藏前技能本体有可见像素")
	pose.modulate.a = 0.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	assert_true(screen.get_texture().get_image().is_invisible(), "隐藏后不能留下本体像素")


func test_green_croc_clones_render_away_from_body() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemy: Dictionary = Battle.make_ball(catalog,
		[35, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party: Dictionary = Battle.make_ball(catalog,
		[62, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([enemy, enemy.duplicate(true), enemy.duplicate(true)],
		[party, {}, {}], func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = 3
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	view._run("skill", 0)
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * 7.0)
	var field: Control = view.get_node("Field")
	var actor: Control = field._actors[3]
	for clone: Node in field.get_node("Effects").get_children().slice(0, 3):
		assert_true(clone.visible)
		assert_gt(actor.position.distance_to(clone.position), 20.0,
			"分身应在目标身边而非残留在本体位置")


func test_all_target_clone_timelines_follow_native_duration() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	# 原生 procCurr 的分身起始帧与对应 ANI 动作帧数。
	var cases := [
		[17, 7, 13], [21, 7, 13], [41, 9, 10],
		[62, 6, 12], [85, 8, 10], [87, 13, 18],
	]
	for sample: Array in cases:
		var species: int = sample[0]
		for awakened in [0, 1]:
			var enemy: Dictionary = Battle.make_ball(catalog,
				[35, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
			var party: Dictionary = Battle.make_ball(catalog,
				[species, 41, -1, 0, 0, awakened, 0, 0, -1, -1], 1)
			var battle = Battle.new([enemy, enemy.duplicate(true), enemy.duplicate(true)],
				[party, {}, {}], func(_limit: int) -> int: return 0)
			battle.actor = 3
			var animation_species := int(battle.balls[3].species)
			var identity := MonsterAnimation.battle_identity_for(animation_species, bool(awakened))
			var profile: Array = BattleActionProfile.segments(animation_species, true, bool(awakened))
			assert_true(bool(profile[0].get("hold_until_clones", false)),
				"物种 %d 形态 %d 等待分身" % [animation_species, awakened])
			var counts := {}
			var budgets := {}
			counts[animation_species] = MonsterAnimation.frame_counts(identity)
			budgets[animation_species] = MonsterAnimation.segment_frames(identity)
			var result: Dictionary = battle.act("skill", 0, counts, budgets)
			assert_true(result.ok, "物种 %d: %s" % [animation_species, result.get("error", "")])
			if not result.ok:
				continue
			var steps: Array = result.steps
			var clone_frames := _clone_frame_budget(animation_species, bool(awakened))
			assert_gt(clone_frames, 0, "物种 %d 有有效分身帧数" % animation_species)
			var last: int = sample[1] + clone_frames - 1
			assert_eq(steps.size(), last + 1,
				"物种 %d 等到分身播完（帧数 %d，技能段 %s）" %
				[animation_species, clone_frames, profile])
			assert_eq([int(steps[sample[2]].frame), int(steps[last].frame)],
				[sample[2] - 1, sample[2] - 1], "物种 %d 本体停在末帧" % animation_species)
			assert_false(steps[0].looped, "物种 %d 本体不重复播放" % animation_species)
			assert_false(bool(steps[sample[1] - 1].get("body_hidden", false)))
			assert_true(bool(steps[sample[1]].get("body_hidden", false)))
			assert_true(bool(steps[last].get("body_hidden", false)))
			assert_eq([steps[last].auxiliary.size(), int(steps[last].auxiliary[0].frame)],
				[3, clone_frames - 1], "物种 %d 的三个分身播到末帧" % animation_species)


func test_all_target_clones_hide_visible_body_until_return() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for sample: Array in [[17, 7], [21, 7], [87, 13]]:
		var species: int = sample[0]
		var start: int = sample[1]
		var clone_frames := _clone_frame_budget(species, true)
		assert_gt(clone_frames, 0, "物种 %d 有有效分身帧数" % species)
		var enemy: Dictionary = Battle.make_ball(catalog,
			[35, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		var party: Dictionary = Battle.make_ball(catalog,
			[species, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
		var battle = Battle.new([enemy, enemy.duplicate(true), enemy.duplicate(true)],
			[party, {}, {}], func(_limit: int) -> int: return 0)
		var view: Control = BattleScene.instantiate()
		add_child_autofree(view)
		assert_true(view.start(battle, null, AssetCatalog))
		battle.actor = 3
		view._display_balls = battle.presentation_balls()
		view._action.reset_poses(battle.balls)
		view._refresh_display()
		view._run("skill", 0)
		var pose: Control = view.get_node("Field")._actors[3].battle_pose
		pose.monster.set_manual(true)
		view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * (start - 1))
		pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * (start - 0.5))
		assert_eq(pose.modulate.a, 1.0, "物种 %d 分身出现前显示本体" % species)
		view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS)
		pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS)
		assert_eq(pose.modulate.a, 0.0, "物种 %d 分身出现时隐藏本体" % species)
		assert_eq(view._action.auxiliary.size(), 3)
		view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * (clone_frames - 1))
		pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * (clone_frames - 1))
		assert_eq(pose.modulate.a, 0.0, "物种 %d 分身末帧本体仍隐藏" % species)
		assert_gt(pose.monster.visible_sprites().size(), 0, "本体动画仍播放至有图层的末帧")
		view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS)
		assert_eq(view.phase, "position")
		assert_eq(pose.modulate.a, 1.0, "物种 %d 回位时恢复本体" % species)


func test_all_target_clones_finish_before_body_returns() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemy: Dictionary = Battle.make_ball(catalog,
		[35, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party: Dictionary = Battle.make_ball(catalog,
		[62, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([enemy, enemy.duplicate(true), enemy.duplicate(true)],
		[party, {}, {}], func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = 3
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	view._run("skill", 0)
	var field: Control = view.get_node("Field")
	var pose: Control = field._actors[3].battle_pose
	pose.monster.set_manual(true)
	var identity := MonsterAnimation.battle_identity_for(62, true)
	var skill_action := BattleActionProfile.animation_action(62, AniAction.AnimationId.SKILL, true)
	var skill_frames := int(MonsterAnimation.frame_counts(identity).get(skill_action, 0))
	var clone_frames := _clone_frame_budget(62, true)
	var skill_segment: Dictionary = BattleActionProfile.segments(62, true, true)[0]
	var clone_start := int(skill_segment.clones[0].frame)
	var last_clone_step := clone_start + clone_frames - 1
	var last_hit_step := int(skill_segment.hits[-1].frame)
	assert_gt(skill_frames, 0, "物种 62 有有效技能帧数")
	assert_gt(clone_frames, 0, "物种 62 有有效分身帧数")
	assert_gt(last_hit_step, skill_frames - 1, "最后一击发生在本体末帧后")
	assert_gt(last_clone_step, last_hit_step, "分身最后一帧晚于最后一击")
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * clone_start)
	pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * (clone_start + 0.5))
	assert_gt(pose.monster.visible_sprites().size(), 0, "隐藏时本体动画继续播放")
	assert_eq(pose.modulate.a, 0.0, "分身出现时不显示本体")
	assert_eq(view._action.auxiliary.size(), 3, "每个目标仍有分身")
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS *
		(skill_frames - 1 - clone_start))
	pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * (skill_frames - 1 - clone_start))
	assert_eq(pose.monster.frame_index(), skill_frames - 1, "本体动画抵达技能末帧")
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS *
		(last_hit_step - skill_frames + 1))
	pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * (last_hit_step - skill_frames + 1))
	assert_eq(pose.monster.frame_index(), skill_frames - 1, "隐藏期间本体停在末帧")
	assert_eq(view._action.steps[last_hit_step].hits.size(), 3, "最后一击仍结算所有目标")
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS *
		(last_clone_step - last_hit_step - 1))
	pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * (last_clone_step - last_hit_step - 1))
	assert_eq(view.phase, "action", "分身末帧前不能切换回位")
	assert_eq(view._action.auxiliary[0].frame, clone_frames - 2, "分身播放到倒数第二帧")
	assert_eq(pose.monster.frame_index(), skill_frames - 1, "等待分身结束期间本体保持末帧")
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS)
	pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS)
	assert_eq(view.phase, "action", "最后一帧分身播放完成前仍在行动")
	assert_eq(view._action.auxiliary[0].frame, clone_frames - 1, "分身播放到末帧")
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS)
	assert_eq(view.phase, "position", "分身播完后开始回位")
	assert_eq(pose.modulate.a, 1.0, "回位时恢复本体不透明度")
	assert_gt(pose.monster.visible_sprites().size(), 0, "回位时本体恢复待机")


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
		view._run("attack", _opposing_slot(actor))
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
		var bounds := _beam_bounds(fills)
		var screen := Rect2(bounds.position + projectile.position, bounds.size)
		assert_gt(screen.size.x, 100.0, "炽影光柱应延伸至屏幕边缘，而不是十几像素的小段")
		assert_eq(screen.size.y, 3.0, "原版第 0 帧为 3 像素高的色带")
		var strip: Sprite2D = projectile.monster.visible_sprites()[0]
		var strip_bounds: Rect2 = projectile.get_global_transform().affine_inverse() \
			* strip.global_transform * strip.get_rect()
		assert_eq(bounds.position.y, strip_bounds.position.y, "光柱与 ANI 末端色带必须齐平")
		var edge := screen.end.x
		var screen_edge := field.size.x
		if actor == 3:
			edge = screen.position.x
			screen_edge = 0.0
		assert_almost_eq(edge, screen_edge, 0.001)
		view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS)
		fills = projectile.beam_effect.rectangles()
		bounds = _beam_bounds(fills)
		assert_eq(bounds.size.y, strip_bounds.size.y, "ANI 暂停时，光柱不能由战斗步骤独自换帧")
		for frame in range(1, 4):
			var multiplier := 1.0
			if frame == 1:
				multiplier = 1.5
			projectile.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * multiplier)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			fills = projectile.beam_effect.rectangles()
			bounds = _beam_bounds(fills)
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


func _soul_warrior_skill(awakened: bool, actor: int) -> Control:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var balls: Array = []
	for side in range(2):
		var ball := Battle.make_ball(catalog,
			[42, 41, -1, 0, 0, int(awakened), 0, 0, -1, -1], side)
		ball.hp = 100000
		ball.max_hp = 100000
		balls.append(ball)
	var battle = Battle.new([balls[0], {}, {}], [balls[1], {}, {}],
		func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	view.name = &"LaserBattle"
	add_child_autofree(view)
	view.start(battle, null, AssetCatalog)
	battle.actor = actor
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	var field: Control = $LaserBattle/Field
	for slot: int in [0, 3]:
		field._actors[slot].battle_pose.monster.set_manual(true)
	view._action._timeline.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view._run("skill", _opposing_slot(actor))
	return view


func _opposing_slot(actor: int) -> int:
	if actor == 0:
		return 3
	return 0


func _beam_bounds(fills: Array[Dictionary]) -> Rect2:
	var bounds: Rect2 = fills[0].rect
	for fill: Dictionary in fills:
		bounds = bounds.merge(fill.rect)
	return bounds


func test_tero_skill_displays_all_native_beams() -> void:
	for awakened: bool in [false, true]:
		for actor: int in [0, 3]:
			_assert_tero_skill_beams(awakened, actor)


func _assert_tero_skill_beams(awakened: bool, actor: int) -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var teams: Array = []
	for side in range(2):
		var members: Array = []
		for index in range(3):
			var species := 35
			if index == 0:
				species = 106
			var ball := Battle.make_ball(catalog,
				[species, 41, -1, 0, 0, int(awakened), 0, 0, -1, -1], side)
			ball.hp = 100000
			ball.max_hp = 100000
			members.append(ball)
		teams.append(members)
	var battle = Battle.new(teams[0], teams[1], func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = actor
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	var field: Control = view.get_node("Field")
	var actor_pose: Control = field._actors[actor].battle_pose
	actor_pose.monster.set_manual(true)
	view._action._timeline.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view._run("skill", _opposing_slot(actor))
	var effects: Node = field.get_node("Effects")
	var heights := [3.0, 25.0, 25.0, 25.0, 11.0, 7.0, 3.0]
	for frame in range(15):
		_advance_tero_skill_frame(frame, actor_pose, effects, view._action._timeline)
		var beams := 0
		for index in view._action.auxiliary.size():
			var auxiliary: Dictionary = view._action.auxiliary[index]
			var pose: Control = effects.get_child(index)
			pose.monster.set_manual(true)
			if int(auxiliary.action) != AniAction.Clip.CLONE_B:
				continue
			beams += 1
			pose._refresh_beams()
			var fills: Array[Dictionary] = pose.beam_effect.rectangles()
			assert_false(fills.is_empty(), "三束光柱的每帧都必须绘制")
			if fills.is_empty():
				continue
			var bounds := _beam_bounds(fills)
			assert_almost_eq(bounds.size.y, heights[frame - 7], 0.01, "光柱按原版七帧收束")
			var edge := bounds.end.x + pose.position.x
			var screen_edge := field.size.x
			if actor == 3:
				edge = bounds.position.x + pose.position.x
				screen_edge = 0.0
			assert_almost_eq(edge, screen_edge, 0.01, "光柱按朝向延伸至屏幕边缘")
		if frame >= 7 and frame <= 13:
			assert_eq(beams, 3, "三个目标各有一束光柱")
		else:
			assert_eq(beams, 0, "光柱只在原版的第 7–13 帧显示")
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS + 0.000001)
	assert_eq(view.phase, "position", "15 帧动作结束后回位")


func _advance_tero_skill_frame(
	frame: int, actor_pose: Control, effects: Node, timeline: AnimationMixer
) -> void:
	if frame == 0:
		return
	var frame_seconds := FramePacing.NATIVE_FRAME_SECONDS + 0.000001
	actor_pose.monster.advance(frame_seconds)
	for pose: Control in effects.get_children():
		if pose.visible:
			pose.monster.advance(frame_seconds)
	timeline.advance(frame_seconds)


func test_soul_warrior_third_beam_follows_native_draw_timeline() -> void:
	for awakened: bool in [false, true]:
		for actor: int in [0, 3]:
			_assert_third_beam(awakened, actor)


func _assert_third_beam(awakened: bool, actor: int) -> void:
	var view := _soul_warrior_skill(awakened, actor)
	var field: Control = $LaserBattle/Field
	var pose = field._actors[actor].battle_pose
	var beam_frames: Array[int] = []
	var wave_frames: Array[int] = []
	var cap_frames: Array[int] = []
	var hit_frames: Array[int] = []
	var third_widths: Array[float] = []
	var target := _opposing_slot(actor)
	var hp := int(view.battle.balls[target].hp)
	var wave_name := &"B_Layer015"
	var cap_name := &"B_Layer014"
	if awakened:
		wave_name = &"A_Layer017"
		cap_name = &"A_Layer016"
	for frame in range(41):
		var multiplier := 1.0
		if frame in [0, 35]:
			multiplier = 0.5
		var seconds := FramePacing.NATIVE_FRAME_SECONDS * multiplier
		pose.monster.advance(seconds)
		view._action._timeline.advance(seconds)
		if not pose.beam_effect.rectangles().is_empty():
			beam_frames.append(frame)
			if frame >= 31:
				var bounds := _beam_bounds(pose.beam_effect.rectangles())
				third_widths.append(bounds.size.y)
		if frame >= 31:
			_collect_beam_sprite_frames(pose.monster.visible_sprites(), frame,
				wave_name, cap_name, wave_frames, cap_frames)
		var after := int(view.battle.balls[target].hp)
		if after < hp:
			hit_frames.append(frame)
		hp = after
		if frame == 34:
			pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * 0.5)
			view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * 0.5)
			assert_false(pose.beam_effect.rectangles().is_empty(),
				"35 帧手波结束、觉醒端点缺席时，原生 procDraw 仍绘制满宽光柱")
	assert_eq(beam_frames, [8, 9, 10, 11, 12, 13, 19, 20, 21, 22, 23, 24,
		31, 32, 33, 34, 35, 36, 37, 38], "原生三发光柱完整绘制，39 帧才结束")
	assert_eq(wave_frames, [31, 32, 33, 34], "保留第三发原有手波动画")
	var native_cap_frames := [31, 32, 33, 34, 35, 36, 37, 38]
	if awakened:
		native_cap_frames = [31, 32, 33, 34, 36, 37, 38, 39]
	assert_eq(cap_frames, native_cap_frames, "保留原始 ANI 的端点显隐，不拿手波裁短端点")
	assert_eq(third_widths, [14.0, 50.0, 50.0, 50.0, 50.0, 22.0, 14.0, 6.0],
		"procDraw 第 31–38 帧：起束、满宽维持四帧、原生三帧收尾")
	assert_eq(hit_frames, [9, 20, 32], "视觉调整不能改变三次实际伤害时点")
	view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS)
	assert_eq(view.phase, "position", "完整本体动作结束后仍正常回位")
	assert_true(pose.beam_effect.rectangles().is_empty(), "自然回位后不残留光束")
	view.free()


func _collect_beam_sprite_frames(sprites: Array, frame: int, wave_name: StringName,
		cap_name: StringName, wave_frames: Array[int], cap_frames: Array[int]) -> void:
	for sprite: Sprite2D in sprites:
		if sprite.name == wave_name:
			wave_frames.append(frame)
		if sprite.name == cap_name:
			cap_frames.append(frame)


func test_soul_warrior_native_beam_boundaries() -> void:
	for awakened: bool in [false, true]:
		for actor: int in [0, 3]:
			_assert_native_beam_boundaries(awakened, actor)


func _assert_native_beam_boundaries(awakened: bool, actor: int) -> void:
	var view := _soul_warrior_skill(awakened, actor)
	var pose = $LaserBattle/Field._actors[actor].battle_pose
	# 原生 procDraw 的 31 起束、35 仍满宽、36 开始收尾、39 关闭；每侧采样距边界 0.05 ms。
	var times := [30.999, 31.001, 34.999, 35.001, 35.999, 36.001, 38.999, 39.001]
	var widths := []
	var previous := 0.0
	for frame: float in times:
		var seconds := (frame - previous) * FramePacing.NATIVE_FRAME_SECONDS
		pose.monster.advance(seconds)
		view._action._timeline.advance(seconds)
		var fills: Array[Dictionary] = pose.beam_effect.rectangles()
		var width := 0.0
		if not fills.is_empty():
			width = _beam_bounds(fills).size.y
		widths.append(width)
		previous = frame
	assert_eq(widths, [0.0, 14.0, 50.0, 50.0, 50.0, 22.0, 6.0, 0.0],
		"发射、手波结束、收尾和消失边界不得提前或延后，也不能跟随觉醒端点断开")
	view.free()


func test_soul_warrior_interrupted_skill_clears_beam() -> void:
	for awakened: bool in [false, true]:
		for actor: int in [0, 3]:
			var view := _soul_warrior_skill(awakened, actor)
			var field: Control = $LaserBattle/Field
			var pose = field._actors[actor].battle_pose
			var seconds := FramePacing.NATIVE_FRAME_SECONDS * 32.5
			pose.monster.advance(seconds)
			view._action._timeline.advance(seconds)
			assert_false(pose.beam_effect.rectangles().is_empty(), "第三发发射期间保持可见")
			view._action.stop()
			view._state_25()
			pose.monster.advance(FramePacing.NATIVE_FRAME_SECONDS * 4.0)
			await get_tree().process_frame
			assert_true(pose.beam_effect.rectangles().is_empty(), "中断并切待机后不能重新出现光束")
			assert_eq(pose.monster.playback_state().action, AniAction.Clip.IDLE)
			view.free()


func test_soul_warrior_beam_automatic_playback() -> void:
	var previous_max_fps := Engine.max_fps
	Engine.max_fps = 120
	for awakened: bool in [false, true]:
		for actor: int in [0, 3]:
			await _assert_automatic_beam(awakened, actor)
	Engine.max_fps = previous_max_fps


func _assert_automatic_beam(awakened: bool, actor: int) -> void:
	var view := _soul_warrior_skill(awakened, actor)
	var pose = $LaserBattle/Field._actors[actor].battle_pose
	pose.monster.set_manual(false)
	view._action._timeline.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	var widths := {}
	var discontinuities: Array[int] = []
	var deadline := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < deadline and view.phase == "action":
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var frame: int = pose.monster.frame_index()
		var fills: Array[Dictionary] = pose.beam_effect.rectangles()
		if frame >= 31 and frame <= 38:
			var width := 0.0
			if not fills.is_empty():
				width = _beam_bounds(fills).size.y
			widths[frame] = width
			if width != [14.0, 50.0, 50.0, 50.0, 50.0, 22.0, 14.0, 6.0][frame - 31]:
				discontinuities.append(frame)
	assert_eq(discontinuities, [], "每个实际渲染帧均须连续，不能让后续正确采样覆盖瞬间断束")
	assert_eq(widths.size(), 8, "自动播放应采到第三发连续八帧，不被端点显隐打断")
	for frame in range(31, 39):
		assert_almost_eq(float(widths.get(frame, -1.0)),
			[14.0, 50.0, 50.0, 50.0, 50.0, 22.0, 14.0, 6.0][frame - 31],
			0.01, "自动播放维持原生 procDraw 的帧时序")
	assert_true(pose.beam_effect.rectangles().is_empty(), "自动播放结束后不残留")
	view.free()

func test_beam_endcap_visibility_is_opt_in() -> void:
	var beam = preload("res://engine/anim/beam_effect/beam_effect.gd").new()
	add_child_autofree(beam)
	var profile: Dictionary = BattleActionProfile.draw_animation_frames(42, AniAction.Clip.SKILL)["34"][0] \
		.duplicate(true)
	profile["requires_endcap"] = true
	beam.present([profile], Vector2(200, 100), false, 400)
	assert_true(beam.rectangles().is_empty(), "要求端点的光柱随端点一起隐藏")
	profile.erase("requires_endcap")
	beam.present([profile], Vector2(200, 100), false, 400)
	assert_false(beam.rectangles().is_empty(), "其他纯程序光柱继续允许没有端点")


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
			var bounds := _beam_bounds(fills)
			var cap := _matching_beam_cap(pose, bounds.size.y)
			assert_true(cap.has_area(), "实际 ANI 第 %d 帧方向 %d 应包含对应光束端点" \
				% [frame, direction])
			assert_eq(bounds.position.y, cap.position.y,
				"光束不能因端点横向重叠而失去纵向对齐")
			assert_eq(bounds.size.y, cap.size.y, "光束粗细与当前 ANI 帧一致")
			var edge := bounds.end.x
			var expected_edge := 200.0
			if direction == 1:
				edge = bounds.position.x
				expected_edge = -200.0
			assert_almost_eq(edge, expected_edge, 0.001,
				"光束应延伸至相应屏幕边缘")


func _matching_beam_cap(pose: Control, width: float) -> Rect2:
	var cap := Rect2()
	for sprite: Sprite2D in pose.monster.visible_sprites():
		var rect: Rect2 = pose.get_global_transform().affine_inverse() \
			* sprite.global_transform * sprite.get_rect()
		if is_equal_approx(rect.size.y, width):
			cap = rect
	return cap


func test_battle_scenes_carry_motion_tracks() -> void:
	for identity in SAMPLES:
		var packed: PackedScene = load(MonsterAnimation.scene_path(identity))
		assert_not_null(packed, identity)
		var motion := MonsterAnimation.motion_of(packed)
		assert_false(motion.is_empty(), "%s 没有 BattleMotion 轨道" % identity)
		for action in [AniAction.Clip.ATTACK, AniAction.Clip.SKILL]:
			var frames: Array = motion.get(action, [])
			assert_gt(frames.size(), 0, "%s 的动作 %d 没有逐帧位移" % [identity, action])
			_assert_motion_frames(identity, action, frames)


func _assert_motion_frames(identity: String, action: int, frames: Array) -> void:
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
	assert_true(_some_action_targets_the_victim(), "没有任何 mode 1（相对受击者）的帧")


func _some_action_targets_the_victim() -> bool:
	for identity in SAMPLES:
		var motion := MonsterAnimation.motion_of(
			load(MonsterAnimation.scene_path(identity)) as PackedScene)
		for action: Variant in motion:
			if _motion_targets_victim(motion[action]):
				return true
	return false


func _motion_targets_victim(frames: Array) -> bool:
	for value: Variant in frames:
		if (value as Vector4).z == 1.0:
			return true
	return false
