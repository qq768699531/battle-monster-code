extends "res://tests/unit/gut_case.gd"

const ActionScene = preload("res://game/battle/presentation/battle_action/battle_action.tscn")
const FieldScene = preload("res://game/battle/field/field.tscn")
const BattleScene = preload("res://game/battle/combat/battle.tscn")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const STEP := FramePacing.NATIVE_FRAME_SECONDS
const SPECIES := 998
const ACTION := 1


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


func test_return_interpolates_without_changing_return_steps() -> void:
	var action: Node = ActionScene.instantiate()
	add_child_autofree(action)
	action.begin_return({0: Vector2(40, 20)})
	action._timeline.advance(STEP * 0.25)
	var offset: Vector2 = action.visual_shifts()[0]
	assert_almost_eq(offset.x, 40.0 - 20.0 * (1.0 - cos(PI * 0.25)) / 2.0, 0.01)
	assert_eq(action.shifts[0], Vector2(40, 20), "回槽结算保持逐帧减半")
	action._timeline.advance(STEP * 0.75)
	assert_eq(action.shifts[0], Vector2(20, 10))
	assert_eq(action.visual_shifts()[0], Vector2(20, 10), "关键帧到达预定位置")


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
