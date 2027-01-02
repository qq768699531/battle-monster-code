extends "res://tests/unit/gut_case.gd"

const ActionScene = preload("res://game/battle/presentation/battle_action/battle_action.tscn")
const ActorScene = preload("res://game/battle/combat/actor/actor.tscn")
const FieldScene = preload("res://game/battle/field/field.tscn")
const BattleScene = preload("res://game/battle/combat/battle.tscn")
const ActionsScene = preload("res://game/battle/combat/actions/actions.tscn")
const Battle = preload("res://game/battle/combat/battle.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const STEP := FramePacing.NATIVE_FRAME_SECONDS
const SPECIES := 0
const ACTION := 1


## 墓碑在行动结束时才显现，不能在命中时或清理特效时提前切换。
func test_action_end_reveals_the_grave() -> void:
	var action: Node = ActionScene.instantiate()
	add_child_autofree(action)
	action.graves[2] = true
	assert_true(action.graves.has(2), "前提：命中帧先把 2 号标成延后换墓碑")
	action.finish()
	assert_false(action.graves.has(2), "行动播完必须立刻换墓碑，不能拖到下一手")


func test_grave_stays_deferred_until_the_action_ends() -> void:
	var action: Node = ActionScene.instantiate()
	add_child_autofree(action)
	action.graves[2] = true
	action.clear_effects()
	assert_true(action.graves.has(2), "行动没播完就不能提前换墓碑")


func test_status_hit_changes_icons_without_a_false_damage_reaction() -> void:
	var action: Node = ActionScene.instantiate()
	var actor: Control = ActorScene.instantiate()
	add_child_autofree(action)
	add_child_autofree(actor)
	var display := [{"species": 3, "hp": 50, "max_hp": 100, "speed": 10, "direction": 1,
		"statuses": {}}, {"direction": 0}]
	action.reset_poses(display)
	action.begin_content(display, display, 1, true)
	var hits: Array[Dictionary] = [{"target": 0, "damage": 0, "status": 6, "critical": false,
		"statuses": {6: {"stacks": 1}}}]
	action.apply_content_hits(hits, [])
	actor.present(display[0], action.poses[0])
	assert_eq([actor.battle_pose.monster.playback_state().action,
		actor.status_icons.get_child(0).is_visible_in_tree(), action.popups.size()], [2, true, 0])
	hits = [{"target": 0, "damage": 0, "status": 35, "critical": false, "statuses": {}}]
	action.apply_content_hits(hits, [])
	actor.present(display[0], action.poses[0])
	assert_eq(actor.battle_pose.monster.playback_state().action, AniAction.Clip.IDLE,
		"解除石化时直接回到待机")


func test_cleanse_effect_plays_below_existing_icons_for_seventeen_frames() -> void:
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	var ball := Battle.make_ball(AssetCatalog.load_gameplay_catalog(),
		[3, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	ball.statuses[12] = {"stacks": 1, "remaining": 1}
	var poses: Array[Dictionary] = [{"action": AniAction.Clip.IDLE}]
	var clones: Array[Dictionary] = []
	field.present([ball], poses, clones, -1, "action", 0, 0, [], [], 0.0, {}, {}, {}, -1, {},
		[{"slot": 0, "action": 29, "status_slot": true}])
	var actor: Control = field.scene_motion_targets([ball])[0]
	var effect: Node2D = actor.status_icons.get_child(0)
	effect.set_manual(true)
	assert_eq(effect.playback_state().action, 29, "槽 0 先画，再画保留的增益")
	effect.advance(16.5 * STEP)
	assert_true(effect.visible)
	effect.advance(STEP)
	assert_false(effect.visible)


func test_cleanse_and_slow_emit_one_shot_effects_even_at_zero_speed() -> void:
	var action: Node = ActionScene.instantiate()
	add_child_autofree(action)
	var display := [{"hp": 50, "max_hp": 100, "speed": 0, "direction": 0}, {"direction": 1}]
	action.reset_poses(display)
	action.begin_content(display, display, 1, true)
	for sample in [[35, 29], [38, 16], [39, 16], [40, 16]]:
		var hits: Array[Dictionary] = [{"target": 0, "damage": 0, "status": sample[0],
			"speed_loss": 0, "statuses": {}}]
		action.apply_content_hits(hits, [])
		assert_eq(action.flashes, [{"slot": 0, "action": sample[1], "status_slot": true}])
		action.clear_effects()


func test_healing_hit_updates_display_without_damage_pose() -> void:
	var action: Node = ActionScene.instantiate()
	add_child_autofree(action)
	var display := [{"hp": 50, "max_hp": 100, "speed": 10, "direction": 1}]
	action.reset_poses(display)
	action.play([{"actor": 0, "action": 0, "frame": 0,
		"hits": [{"target": 0, "damage": -20, "critical": false}]}], display, [{}])
	assert_eq(int(display[0].hp), 70)
	assert_eq(int(action.popups[0].damage), -20)
	assert_eq(int(action.poses[0].action), 0, "治疗不播放受击姿态")


func test_attack_stays_on_battle_clock_until_return() -> void:
	var old_fps := Engine.max_fps
	Engine.max_fps = 60
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemy: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party: Dictionary = Battle.make_ball(catalog, [35, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([enemy, {}, {}], [party, {}, {}], func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = 3
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	view._run("attack", 0)
	var field: Control = view.get_node("Field")
	var monster: Node2D = field._actors[3].battle_pose.monster
	var largest_gap := 0.0
	var last_frame := 0
	var rewound := false
	var reached_return := false
	for tick in 100:
		await get_tree().process_frame
		if view.phase == "position":
			reached_return = true
			break
		if view.phase == "action":
			largest_gap = maxf(largest_gap, absf(monster._player.current_animation_position \
				- view._action._timeline.current_animation_position))
			var frame: int = monster.frame_index()
			rewound = rewound or frame < last_frame
			last_frame = frame
	Engine.max_fps = old_fps
	assert_true(reached_return, "普攻应进入回槽")
	assert_lt(largest_gap, 0.001, "精灵动画和行动时间轴应同步推进")
	assert_false(rewound, "普攻结束前不应回卷到首帧")


func test_attack_and_skill_keep_visible_anchor_when_returning_to_idle() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for scenario in [[13, "attack", 3], [13, "skill", 3], [49, "skill", 3],
			[13, "attack", 0], [13, "skill", 0],
			[35, "attack", 3], [35, "skill", 3], [35, "attack", 0], [35, "skill", 0],
			[0, "skill", 3], [0, "skill", 0]]:
		_assert_visible_anchor_scenario(catalog, scenario)


func _assert_visible_anchor_scenario(catalog: GameplayData, scenario: Array) -> void:
	var species: int = scenario[0]
	var actor: int = scenario[2]
	var enemy_species := 13
	var party_species := 13
	var target := 3
	if actor == 0:
		enemy_species = species
	else:
		party_species = species
		target = 0
	var enemy: Dictionary = Battle.make_ball(catalog,
		[enemy_species, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party: Dictionary = Battle.make_ball(catalog,
		[party_species, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([enemy, {}, {}], [party, {}, {}], func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = actor
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	view._run(scenario[1], target)
	assert_eq(view.phase, "action")
	var field: Control = view.get_node("Field")
	var monster: Node2D = field._actors[actor].battle_pose.monster
	monster.set_manual(true)
	var timeline: AnimationPlayer = view._action._timeline
	var reached_return := false
	var repeated_frames_match := true
	var mismatch := ""
	for tick in (view._action.steps.size() + 1) * 2:
		view._process(STEP * 0.5)
		var shadow: Sprite2D = monster.visible_sprites()[0]
		var previous_anchor := shadow.global_transform * shadow.get_rect().get_center()
		monster._player.advance(STEP * 0.5)
		timeline.advance(STEP * 0.5)
		if view.phase != "position":
			var pose: Dictionary = view._action.poses[actor]
			# 在半帧处采样，避开动画长度的 float32 边界舍入。
			if species == 0 and tick % 2 == 0 and int(pose.get("counter", 0)) >= \
					monster.frame_count(int(pose.action)):
				mismatch = _frame_mismatch(monster, pose, repeated_frames_match, mismatch)
				repeated_frames_match = repeated_frames_match \
					and monster.frame_index() == int(pose.frame)
			continue
		reached_return = true
		shadow = monster.visible_sprites()[0]
		var anchor := shadow.global_transform * shadow.get_rect().get_center()
		assert_almost_eq(anchor.x, previous_anchor.x, 0.001,
			"切回待机时阴影锚点不能横向跳动：%s" % str(scenario))
		var start: Vector2 = field.actor_shift(actor)
		timeline.advance(STEP * 0.5)
		view._process(STEP * 0.5)
		assert_lt(absf(field.actor_shift(actor).x), absf(start.x), "待机后继续平滑回槽")
		timeline.advance(timeline.get_animation(&"return").length + STEP)
		assert_almost_eq(field.actor_shift(actor).x, 0.0, 0.001,
			"回槽结束必须清除图层交接位移")
		assert_ne(view.phase, "position", "回槽结束后进入下一状态")
		break
	assert_true(reached_return, "行动应进入回槽")
	assert_true(repeated_frames_match, "跨循环段仍按原生步骤播放：%s" % mismatch)


func _frame_mismatch(monster: Node2D, pose: Dictionary, matches: bool, previous: String) -> String:
	if matches and monster.frame_index() != int(pose.frame):
		return "action=%d counter=%d expected=%d actual=%d time=%f" % [
			int(pose.action), int(pose.counter), int(pose.frame),
			monster.frame_index(), monster._player.current_animation_position]
	return previous


func test_command_retreat_is_driven_by_scene_animation() -> void:
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	var balls := [{}, {}, {}, {"hp": 1}, {"hp": 1}, {}]
	field._place_actors(balls)
	var targets: Dictionary = field.scene_motion_targets(balls, 3)
	field.set_scene_motion_targets(targets)
	var actions: Control = ActionsScene.instantiate()
	add_child_autofree(actions)
	actions.bind_retreat(targets, 3)
	var player: AnimationPlayer = actions.fade_player
	player.advance(STEP * 0.5)
	assert_almost_eq(field.actor_shift(3).x, 0.5, 0.001)
	assert_almost_eq(field.actor_shift(4).x, 2.5, 0.001)
	player.advance(STEP * 0.6)
	var poses: Array[Dictionary] = [{}, {}, {}, {}, {}, {}]
	field.present_motion(poses, 3, 5.0, {}, {}, -1, {})
	assert_almost_eq(field.actor_shift(3).x, 1.1, 0.001, "场景轨道直接控制行动者")
	assert_almost_eq(field.actor_shift(4).x, 5.5, 0.001, "同伴按场景轨道后退")
	assert_eq(field.actor_shift(0).x, 0.0, "敌方不参与")
	player.pause()
	await get_tree().process_frame
	assert_almost_eq(field.actor_shift(4).x, 5.5, 0.001, "暂停同一个播放器即暂停平移")
	player.play()
	player.advance(STEP * 5)
	assert_eq(field.actor_shift(3).x, 5.0)
	assert_eq(field.actor_shift(4).x, 25.0)
	actions.bind_retreat(targets, 4)
	player.advance(STEP * 1.1)
	var stopped: Vector2 = field.actor_shift(4)
	actions.clear()
	assert_false(player.is_playing(), "中断指令窗时停止场景动画")
	assert_eq(field.actor_shift(4), stopped, "中断时保留当前位置")


func test_controlled_companion_stays_in_place_during_command_retreat() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemy := Battle.make_ball(catalog, [13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party := Battle.make_ball(catalog, [35, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var ally := Battle.make_ball(catalog, [13, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle := Battle.new([enemy, {}, {}], [party, ally, {}], func(limit: int) -> int: return limit - 1)
	battle.actor = 3
	battle.balls[4].statuses[6] = {"remaining": 3, "stacks": 1}
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	var field: Control
	for child: Node in view.get_children():
		if child.scene_file_path == FieldScene.resource_path:
			field = child
		if child.scene_file_path == ActionsScene.resource_path:
			child.fade_player.advance(STEP * 5)
	assert_eq([field.actor_shift(3).x, field.actor_shift(4).x], [5.0, 0.0],
		"Battle_Character_mRun 不移动处于控制姿态的队友")


func test_enemy_turn_retreats_left_without_turning_or_moving_party() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemy: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party: Dictionary = Battle.make_ball(catalog, [35, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([enemy, {}, enemy.duplicate(true)], [party, {}, {}], func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = 2
	view._turn_steps = 0
	view._next()
	var player: AnimationPlayer = view.get_node("Actions").fade_player
	var field: Control = view.get_node("Field")
	player.advance(STEP * 0.5)
	view._process(0.0)
	assert_almost_eq(field.actor_shift(0).x, -2.5, 0.001)
	assert_almost_eq(field.actor_shift(2).x, -0.5, 0.001)
	assert_eq(field.actor_shift(3).x, 0.0)
	assert_eq(view._display_balls[2].direction, 0)
	assert_eq(view._display_balls[3].direction, 1)
	player.advance(STEP * 4.5)
	assert_almost_eq(field.actor_shift(0).x, -25.0, 0.001)
	assert_almost_eq(field.actor_shift(2).x, -5.0, 0.001)


func test_party_turn_binds_retreat_without_field_overwriting_it() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemy: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party: Dictionary = Battle.make_ball(catalog, [35, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var ally: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([enemy, {}, {}], [party, ally, {}], func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = 3
	view._turn_steps = 0
	view._next()
	var actions: Control = view.get_node("Actions")
	var field: Control = view.get_node("Field")
	var wheel: AnimationPlayer = actions.get_node("Commands/Art/AnimationPlayer")
	wheel.advance(STEP * 2.1)
	actions.fade_player.advance(STEP * 2.1)
	view._process(0.0)
	assert_almost_eq(field.actor_shift(3).x, 2.1, 0.001)
	assert_almost_eq(field.actor_shift(4).x, 10.5, 0.001, "画面刷新不能覆盖场景动画")
	assert_eq(field.actor_shift(0).x, 0.0, "敌方不参与友方后退")
	view._clear_buttons()
	assert_false(actions.fade_player.is_playing(), "关闭指令窗中断后退")
	view._process(0.0)
	assert_almost_eq(field.actor_shift(3).x, 2.1, 0.001, "中断后保留行动者实际位置")
	assert_almost_eq(field.actor_shift(4).x, 10.5, 0.001, "中断后保留同伴实际位置")


func test_return_stop_preserves_positions_before_attack_and_skill() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var old_fps := Engine.max_fps
	Engine.max_fps = 60
	for kind in ["attack", "skill"]:
		for interrupted in [false, true]:
			var enemies: Array = []
			var party: Array = []
			for species in [13, 35, 49]:
				enemies.append(Battle.make_ball(catalog,
					[species, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0))
				party.append(Battle.make_ball(catalog,
					[species, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1))
			var battle = Battle.new(enemies, party, func(_limit: int) -> int: return 0)
			var view: Control = BattleScene.instantiate()
			add_child_autofree(view)
			assert_true(view.start(battle, null, AssetCatalog))
			battle.actor = 3
			view._turn_steps = 0.0
			view._next()
			var field: Control = view.get_node("Field")
			var targets: Dictionary = field.scene_motion_targets(battle.presentation_balls())
			for index in 6:
				var target: Control = targets[index]
				target.motion_offset = Vector2((index + 1) * 17.0, (index + 1) * 4.0)
			view._state_25()
			if interrupted:
				view._action._timeline.advance(STEP * 2.0)
				var before_stop := _actor_shifts(field)
				view._action.stop()
				_assert_stopped_shifts(field, before_stop)
				field.set_scene_motion_targets({})
			else:
				view._action._timeline.advance(STEP * 11.0 + 0.001)
			battle.actor = 3
			view._clear_buttons()
			view._turn_steps = 5.0
			view.phase = "command"
			view._run(kind, 0)
			assert_eq(view.phase, "action", "%s 应进入行动" % kind)
			var first_frame := _actor_shifts(field)
			view._process(0.0)
			for index in 6:
				assert_almost_eq(field.actor_shift(index).x, first_frame[index].x, 0.001,
					"%s 中断=%s 槽%d 的行动首帧不能被旧归位轨道覆盖" % [kind, interrupted, index])
				assert_almost_eq(field.actor_shift(index).y, first_frame[index].y, 0.001,
					"%s 中断=%s 槽%d 的行动首帧纵向位置不能闪回" % [kind, interrupted, index])
			assert_lt(field.actor_shift(3).x, 0.0, "行动者应按动作接近目标")
			assert_almost_eq(field.actor_shift(4).x, 25.0, 0.001, "未行动的友方保持退让位置")
			assert_almost_eq(field.actor_shift(1).x, 0.0, 0.001, "未受击的敌方保持原位")
			await _assert_rendered_shifts(view, field, kind, interrupted)
			view.queue_free()
	Engine.max_fps = old_fps


func _actor_shifts(field: Control) -> Array[Vector2]:
	var shifts: Array[Vector2] = []
	for index in 6:
		shifts.append(field.actor_shift(index))
	return shifts


func _assert_stopped_shifts(field: Control, before_stop: Array[Vector2]) -> void:
	for index in 6:
		assert_eq(field.actor_shift(index), before_stop[index], "中断回槽不能重放旧片段首帧")


func _assert_rendered_shifts(view: Control, field: Control, kind: String, interrupted: bool) -> void:
	var mismatch := ""
	for sample in 4:
		await RenderingServer.frame_post_draw
		var rendered := _actor_shifts(field)
		view._process(0.0)
		for index in 6:
			if not field.actor_shift(index).is_equal_approx(rendered[index]):
				mismatch = "%s 中断=%s 采样%d 槽%d" % [kind, interrupted, sample, index]
	assert_eq(mismatch, "", "渲染位置必须与当前动作一致")


func test_action_motion_keeps_native_frames() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for kind in ["skill", "attack"]:
		var enemy: Dictionary = Battle.make_ball(catalog, [35, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		var party: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
		var battle = Battle.new([enemy, {}, {}], [party, {}, {}], func(_limit: int) -> int: return 0)
		var view: Control = BattleScene.instantiate()
		add_child_autofree(view)
		assert_true(view.start(battle, null, AssetCatalog))
		battle.actor = 0
		view._display_balls = battle.presentation_balls()
		view._action.reset_poses(battle.balls)
		view._refresh_display()
		var identity := MonsterAnimation.battle_identity_for(int(battle.balls[0].species),
			Battle.is_awakened(battle.balls[0]))
		var original: Dictionary = MonsterAnimation.motion_frames(identity)
		var clip := int(AniAction.Clip.ATTACK)
		if kind == "skill":
			clip = int(AniAction.Clip.SKILL)
		MonsterAnimation._motion[identity] = {clip: [Vector4.ZERO, Vector4(40, 0, 0, 0)]}
		view._run(kind, 3)
		assert_eq(view.phase, "action")
		var field: Control = view.get_node("Field")
		var effect: Control = field.get_node("Effects").get_child(0)
		effect.visible = true
		view._action.auxiliary.assign([{"origin": 0, "target": 3, "action": clip,
			"frame": 0, "motion": Vector4.ZERO, "offset": Vector2.ZERO}])
		view._action.steps[1]["auxiliary"] = [{"origin": 0, "target": 3, "action": clip,
			"frame": 1, "offset": Vector2(40, 0)}]
		view._action._timeline.advance(STEP * 0.25)
		view._process(0.0)
		assert_almost_eq(field.actor_shift(0).x, 0.0, 0.01, kind + " 本体帧间不移动")
		assert_almost_eq(effect.position.x - field.actor_render_position(0).x,
			0.0, 0.01, kind + " 附属对象帧间不移动")
		view._action._timeline.advance(STEP * 0.75)
		view._process(0.0)
		assert_almost_eq(field.actor_shift(0).x, 40.0, 0.01, kind + " 下一原生帧")
		MonsterAnimation._motion[identity] = original


func test_return_continuously_halves_each_native_frame() -> void:
	for start in [Vector2(40, 20), Vector2(-37.5, -13.25)]:
		var action: Node = ActionScene.instantiate()
		add_child_autofree(action)
		var target: Control = ActorScene.instantiate()
		add_child_autofree(target)
		action.begin_return({0: start}, {0: target})
		var duration: float = action._timeline.current_animation_length
		assert_almost_eq(duration, 11 * STEP, 0.001, "保持原回槽时长")
		assert_eq(target.motion_offset, start, "进入回槽时不跳动")
		action._timeline.advance(STEP * 0.5)
		var offset: Vector2 = target.motion_offset
		assert_eq(target.status_icons.global_position - target.global_position, Vector2(offset.x, 20))
		assert_almost_eq(offset.x, start.x * 0.75, 0.001, "半帧连续衰减")
		assert_almost_eq(offset.y, start.y * 0.75, 0.001)
		action._timeline.pause()
		await get_tree().process_frame
		await get_tree().process_frame
		assert_eq(target.motion_offset, offset, "暂停播放器时没有另一套时钟推进位移")
		action._timeline.play(&"return")
		action._timeline.advance(STEP * 1.5)
		offset = target.motion_offset
		assert_almost_eq(offset.x, start.x * 0.25, 0.001, "两帧后剩余四分之一")
		assert_almost_eq(offset.y, start.y * 0.25, 0.001)
		action._timeline.advance(duration - STEP * 2.5)
		assert_true(action._timeline.is_playing(), "不能因偏移变小而提前结束")
		action._timeline.advance(STEP * 0.5)
		assert_eq(target.motion_offset, Vector2.ZERO, "结束后回到原点")


func test_repeated_hits_restart_recoil_on_the_hit_frame() -> void:
	var action: Node = ActionScene.instantiate()
	add_child_autofree(action)
	var ball := {"species": SPECIES, "direction": 0, "hp": 100, "max_hp": 100, "speed": 0}
	var balls := [ball]
	var identity := MonsterAnimation.battle_identity_for(SPECIES, false)
	MonsterAnimation._motion[identity] = {ACTION: [Vector4.ZERO]}
	action.reset_poses(balls)
	action.play([
		{"actor": 0, "action": ACTION, "frame": 0, "hits": [{"target": 0, "damage": 1}]},
		{"actor": 0, "action": ACTION, "frame": 0, "hits": [{"target": 0, "damage": 1}]},
	], balls, balls)
	action._timeline.advance(STEP * 0.25)
	assert_eq(action.recoil[0], -8, "受击帧间不插值")
	action._timeline.advance(STEP * 0.75)
	assert_eq(action.recoil[0], -8, "新命中必须从回弹起点重新开始")
	MonsterAnimation._motion.erase(identity)
