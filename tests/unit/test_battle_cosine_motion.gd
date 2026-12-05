extends "res://tests/unit/gut_case.gd"

const ActionScene = preload("res://game/battle/presentation/battle_action/battle_action.tscn")
const FieldScene = preload("res://game/battle/field/field.tscn")
const BattleScene = preload("res://game/battle/combat/battle.tscn")
const Battle = preload("res://game/battle/combat/battle.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const STEP := FramePacing.NATIVE_FRAME_SECONDS
const SPECIES := 998
const ACTION := 1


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
	var monster: Node2D = field._actors[3].get_node("Pose/Monster")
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
		var species: int = scenario[0]
		var actor: int = scenario[2]
		var enemy: Dictionary = Battle.make_ball(catalog,
			[species if actor == 0 else 13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		var party: Dictionary = Battle.make_ball(catalog,
			[species if actor == 3 else 13, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
		var battle = Battle.new([enemy, {}, {}], [party, {}, {}], func(_limit: int) -> int: return 0)
		var view: Control = BattleScene.instantiate()
		add_child_autofree(view)
		assert_true(view.start(battle, null, AssetCatalog))
		battle.actor = actor
		view._display_balls = battle.presentation_balls()
		view._action.reset_poses(battle.balls)
		view._refresh_display()
		view._run(scenario[1], 0 if actor == 3 else 3)
		assert_eq(view.phase, "action")
		var field: Control = view.get_node("Field")
		var monster: Node2D = field._actors[actor].get_node("Pose/Monster")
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
					if repeated_frames_match and monster.frame_index() != int(pose.frame):
						mismatch = "action=%d counter=%d expected=%d actual=%d time=%f" % [
							int(pose.action), int(pose.counter), int(pose.frame),
							monster.frame_index(), monster._player.current_animation_position]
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
			timeline.advance((view._action.RETURN_FRAMES + 1) * STEP)
			assert_almost_eq(field.actor_shift(actor).x, 0.0, 0.001,
				"回槽结束必须清除图层交接位移")
			break
		assert_true(reached_return, "行动应进入回槽")
		assert_true(repeated_frames_match, "跨循环段仍按原生步骤播放：%s" % mismatch)


func test_command_retreat_follows_the_command_animation_clock() -> void:
	var view: Control = BattleScene.instantiate()
	add_child_autofree(view)
	view.phase = "command"
	var player: AnimationPlayer = view.get_node("Actions/Commands/Art/AnimationPlayer")
	player.play(&"action_000_command_idle")
	player.advance(STEP * 0.25)
	var steps: int = view._run_counter()
	var visual: float = view._visual_run_counter(steps)
	assert_almost_eq(visual, (1.0 - cos(PI * 0.25)) / 2.0, 0.01)
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	field._place_actors([{"hp": 1}, {"hp": 1}])
	var poses: Array[Dictionary] = [{}, {}]
	field.present_motion(poses, 0, visual, {}, {}, -1, {})
	assert_almost_eq(field.actor_shift(0).x, -visual, 0.01)
	assert_almost_eq(field.actor_shift(1).x, -5.0 * visual, 0.01)
	assert_eq(view._visual_run_counter(2), 2.0, "重播指令动画时不能倒退")


func test_action_interpolates_on_the_battle_clock_and_keeps_mode_changes_discrete() -> void:
	var identity := MonsterAnimation.battle_identity(SPECIES)
	MonsterAnimation._motion[identity] = {ACTION: [
		Vector4(0, 0, 0, 0), Vector4(40, 0, 0, 0), Vector4(80, 0, 1, 0)]}
	var action: Node = ActionScene.instantiate()
	add_child_autofree(action)
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	var ball := {"species": SPECIES, "direction": 0, "hp": 100}
	var balls := [ball]
	field._place_actors(balls)
	action.reset_poses(balls)
	action.play([
		{"actor": 0, "action": ACTION, "frame": 0, "counter": 0, "hits": [],
			"auxiliary": [{"origin": 0, "target": 0, "action": ACTION, "frame": 0,
				"offset": Vector2(0, 1)}]},
		{"actor": 0, "action": ACTION, "frame": 1, "counter": 1, "hits": [],
			"auxiliary": [{"origin": 0, "target": 0, "action": ACTION, "frame": 1,
				"offset": Vector2(40, 1)}]},
		{"actor": 0, "action": ACTION, "frame": 2, "counter": 2, "hits": [],
			"auxiliary": [{"origin": 0, "target": 0, "action": ACTION, "frame": 2,
				"offset": Vector2(80, 1)}]},
	], balls, balls)
	action._timeline.advance(STEP * 0.25)
	field.present_motion(action.visual_poses(), -1, 0, {}, {}, -1, {})
	assert_almost_eq(field.actor_shift(0).x, 40.0 * (1.0 - cos(PI * 0.25)) / 2.0, 0.01)
	assert_eq(action.poses[0].motion.x, 0.0, "表现插值不能提前改变结算帧")
	var clone: Dictionary = action.visual_auxiliary()[0]
	assert_almost_eq(clone.motion.x, 40.0 * (1.0 - cos(PI * 0.25)) / 2.0, 0.01)
	assert_almost_eq(clone.offset.x, 40.0 * (1.0 - cos(PI * 0.25)) / 2.0, 0.01)
	assert_eq(action.auxiliary[0].offset, Vector2(0, 1), "分身原始位置不能提前改变")
	var clone_node: Control = field.get_node("Effects").get_child(0)
	clone_node.visible = true
	field.present_motion(action.visual_poses(), -1, 0, {}, {}, -1, {}, action.visual_auxiliary())
	assert_almost_eq(clone_node.position.x,
		field.actor_render_position(0).x + clone.offset.x + clone.motion.x, 0.01)
	action.steps[1].auxiliary[0].target = 1
	assert_eq(action.visual_auxiliary()[0].offset, Vector2(0, 1), "换目标时不提前移动分身")
	action.steps[1].auxiliary[0].target = 0
	action._timeline.advance(STEP * 0.25)
	field.present_motion(action.visual_poses(), -1, 0, {}, {}, -1, {})
	assert_almost_eq(field.actor_shift(0).x, 20.0, 0.01)
	action._timeline.advance(STEP * 0.5)
	action._timeline.advance(STEP * 0.5)
	assert_eq(action.visual_poses()[0].motion, Vector4(40, 0, 0, 0),
		"相对目标的定位切换不能提前插值")
	MonsterAnimation._motion.erase(identity)


func test_return_uses_one_cosine_curve_for_the_whole_duration() -> void:
	for start in [Vector2(40, 20), Vector2(-37.5, -13.25)]:
		var action: Node = ActionScene.instantiate()
		add_child_autofree(action)
		action.begin_return({0: start})
		var duration: float = action._timeline.current_animation_length
		assert_almost_eq(duration, action.RETURN_FRAMES * STEP, 0.001, "保持原回槽时长")
		assert_eq(action.visual_shifts()[0], start, "进入回槽时不跳动")
		action._timeline.advance(duration * 0.25)
		var offset: Vector2 = action.visual_shifts()[0]
		var remaining := (1.0 + cos(PI * 0.25)) * 0.5
		assert_almost_eq(offset.x, start.x * remaining, 0.001, "四分之一时程采样整段曲线")
		assert_almost_eq(offset.y, start.y * remaining, 0.001)
		action._timeline.advance(duration * 0.25)
		offset = action.visual_shifts()[0]
		assert_almost_eq(offset.x, start.x * 0.5, 0.001, "半程时位移恰好归还一半")
		assert_almost_eq(offset.y, start.y * 0.5, 0.001)
		assert_true(action._timeline.is_playing(), "不能因偏移变小而提前结束")
		action._timeline.advance(duration * 0.5)
		assert_true(action.visual_shifts().is_empty(), "结束后清除回槽偏移")


func test_repeated_hits_restart_recoil_on_the_hit_frame() -> void:
	var action: Node = ActionScene.instantiate()
	add_child_autofree(action)
	var ball := {"species": SPECIES, "direction": 0, "hp": 100, "max_hp": 100, "speed": 0}
	var balls := [ball]
	var identity := MonsterAnimation.battle_identity(SPECIES)
	MonsterAnimation._motion[identity] = {ACTION: [Vector4.ZERO]}
	action.reset_poses(balls)
	action.play([
		{"actor": 0, "action": ACTION, "frame": 0, "hits": [{"target": 0, "damage": 1}]},
		{"actor": 0, "action": ACTION, "frame": 0, "hits": [{"target": 0, "damage": 1}]},
	], balls, balls)
	action._timeline.advance(STEP * 0.25)
	assert_almost_eq(float(action.visual_recoil()[0]),
		-8.0 + 2.0 * (1.0 - cos(PI * 0.25)) / 2.0, 0.01)
	assert_eq(action.recoil[0], -8)
	action._timeline.advance(STEP * 0.75)
	assert_eq(action.visual_recoil()[0], -8.0, "新命中必须从回弹起点重新开始")
	MonsterAnimation._motion.erase(identity)
