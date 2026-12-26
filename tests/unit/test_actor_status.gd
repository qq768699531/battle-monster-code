extends "res://tests/unit/gut_case.gd"

## 战斗状态图标：石化（槽 6）与中毒（槽 27–29）在 actor 上显隐。

const ActorScene = preload("res://game/battle/combat/actor/actor.tscn")
const PoseScene = preload("res://game/battle/presentation/pose/pose.tscn")


func test_petrify_and_poison_icons_follow_statuses() -> void:
	var actor_like: Control = ActorScene.instantiate()
	add_child_autofree(actor_like)
	var ball := {"direction": 0, "hp": 10, "statuses": {
		6: {"stacks": 1, "remaining": 3},
		27: {"stacks": 1, "remaining": 3},
	}}
	actor_like.present(ball, {})
	assert_eq(_visible_icons(actor_like), 2, "石化与中毒图标都画出来")
	ball["statuses"] = {}
	actor_like.present(ball, {})
	assert_eq(_visible_icons(actor_like), 0, "清掉状态后图标收起")


func _visible_icons(actor_like: Control) -> int:
	var count := 0
	for child: Node in actor_like.status_icons.get_children():
		if child is CanvasItem and child.visible:
			count += 1
	return count

## 睡眠（9–11）、气绝（2–5）、变身（24–26）的图标走 b_effect 的 14／3／34。
func test_sleep_faint_and_transform_have_icons() -> void:
	var actor_like: Control = ActorScene.instantiate()
	add_child_autofree(actor_like)
	var ball := {"direction": 0, "hp": 10, "statuses": {
		10: {"stacks": 1, "remaining": 3},
		2: {"stacks": 1, "remaining": 3},
		24: {"stacks": 1, "remaining": 3},
	}}
	actor_like.present(ball, {})
	assert_eq(_visible_icons(actor_like), 3, "睡眠／气绝／变身各一枚图标")
	assert_eq([int(StatusEffect.ICONS[10]), int(StatusEffect.ICONS[2]), int(StatusEffect.ICONS[24])],
		[14, 3, 34], "图标动作与 Param_dmg2SKILL 的 case 对应")


func test_later_lower_slot_is_drawn_under_existing_poison_without_restarting_it() -> void:
	var actor: Control = ActorScene.instantiate()
	add_child_autofree(actor)
	var ball := {"direction": 0, "hp": 10, "statuses": {27: {"stacks": 1}}}
	actor.present(ball, {})
	var poison: Node2D = actor.status_icons.get_child(0)
	poison.set_manual(true)
	poison.advance(0.16)
	ball.statuses[6] = {"stacks": 1}
	actor.present(ball, {})
	assert_eq([actor.status_icons.get_child(0).playback_state().action, poison.get_index(),
		poison.frame_index()], [7, 1, 3], "按槽号绘制，保留已播帧数")


func test_icon_clock_pauses_during_attacks_and_damage_then_resumes() -> void:
	var actor: Control = ActorScene.instantiate()
	add_child_autofree(actor)
	var ball := {"species": 3, "direction": 0, "hp": 10, "statuses": {27: {"stacks": 1}}}
	var idle := {"action": AniAction.Clip.IDLE}
	actor.present(ball, idle)
	var poison: Node2D = actor.status_icons.get_child(0)
	poison.set_manual(true)
	poison.advance(0.16)
	for pose in [{"action": AniAction.Clip.ATTACK}, {"action": AniAction.Clip.SKILL},
			{"action": AniAction.Clip.DAMAGED}, {"action": AniAction.Clip.IDLE, "content_skill": false}]:
		actor.present(ball, pose)
		assert_false(poison.is_visible_in_tree(), str(pose))
		poison.advance(0.5)
	actor.present(ball, idle)
	assert_eq([poison.is_visible_in_tree(), poison.playback_state().action, poison.frame_index()],
		[true, 10, 3], "恢复后接着播第 4 帧")
	poison.advance(0.55)
	assert_eq([poison.playback_state().action, poison.frame_index()], [11, 0], "入场 14 帧后接循环")


func test_effect_entrances_switch_to_their_native_loop_on_the_next_frame() -> void:
	# b_effect.ani 的代表槽、入场动作、入场帧数、循环帧数。两段交界不多停一帧。
	var actor: Control = ActorScene.instantiate()
	add_child_autofree(actor)
	var ball := {"direction": 0, "hp": 10, "statuses": {}}
	for sample in [[2, 3, 8, 5], [6, 7, 8, 1], [27, 10, 14, 8], [1, 12, 9, 6],
			[9, 14, 8, 8], [33, 17, 21, 8], [8, 19, 16, 5], [12, 21, 32, 4],
			[21, 23, 20, 5], [30, 30, 12, 9], [7, 32, 14, 12], [14, 35, 20, 5]]:
		ball.statuses = {sample[0]: {"stacks": 1}}
		actor.present(ball, {})
		var icon: Node2D = actor.status_icons.get_child(0)
		icon.set_manual(true)
		icon.advance((sample[2] - 0.5) * FramePacing.NATIVE_FRAME_SECONDS)
		assert_eq([icon.playback_state().action, icon.frame_index()], [sample[1], sample[2] - 1])
		icon.advance(FramePacing.NATIVE_FRAME_SECONDS)
		assert_eq([icon.playback_state().action, icon.frame_index()], [sample[1] + 1, 0])
		icon.advance((sample[3] + 0.5) * FramePacing.NATIVE_FRAME_SECONDS)
		assert_eq([icon.visible, icon.frame_index()], [true, 0])


func test_freeze_effect_starts_loops_and_clears() -> void:
	var actor: Control = ActorScene.instantiate()
	add_child_autofree(actor)
	var ball := {"direction": 0, "hp": 10, "statuses": {2: {"stacks": 1, "remaining": 3}}}
	actor.present(ball, {})
	var icon: Node2D = actor.status_icons.get_child(0)
	assert_eq([icon.visible, icon.playback_state().action], [true, 3], "冻结先播放入场动作")
	icon.set_manual(true)
	icon.advance(10.0)
	assert_eq([icon.visible, icon.playback_state().action, icon.playback_state().looped],
		[true, 4, true], "入场结束后循环")
	ball.statuses.clear()
	actor.present(ball, {})
	assert_false(icon.visible, "解除冻结后立即隐藏")


func test_control_icons_hold_effect_pose_until_last_control_clears() -> void:
	var actor: Control = ActorScene.instantiate()
	add_child_autofree(actor)
	var ball := {"species": 3, "direction": 0, "hp": 10, "statuses": {}}
	var idle := {"action": AniAction.Clip.IDLE}
	# Param_activeIsEffAni 命中 3/4、7/8、14/15，Battle_Monster_procAction(13) 取 ANI 2。
	for code in [2, 3, 4, 5, 6, 9, 10, 11]:
		ball.statuses = {code: {"stacks": 1, "remaining": 3}, 27: {"stacks": 1, "remaining": 2}}
		actor.present(ball, idle)
		assert_eq(actor.battle_pose.monster.playback_state().action, 2, "控制槽 %d" % code)
	ball.statuses.erase(11)
	actor.present(ball, idle)
	assert_eq(actor.battle_pose.monster.playback_state().action, AniAction.Clip.IDLE)
	assert_eq(_visible_icons(actor), 1, "恢复待机时仍显示中毒")


func test_freeze_holds_effect_pose_and_only_pauses_the_affected_monster() -> void:
	var actor: Control = ActorScene.instantiate()
	var other: Control = ActorScene.instantiate()
	add_child_autofree(actor)
	add_child_autofree(other)
	var ball := {"species": 3, "direction": 0, "hp": 10, "statuses": {}}
	var other_ball: Dictionary = ball.duplicate(true)
	var pose := {"action": AniAction.Clip.IDLE, "revision": 0}
	actor.battle_pose.monster.set_manual(true)
	other.battle_pose.monster.set_manual(true)
	actor.present(ball, pose)
	other.present(other_ball, pose)
	actor.battle_pose.monster.advance(0.12)
	assert_eq(int(actor.battle_pose.monster.playback_state().action), AniAction.Clip.IDLE)
	ball.statuses = {2: {"stacks": 1, "remaining": 3}}
	actor.present(ball, pose)
	var frozen: Dictionary = actor.battle_pose.monster.playback_state()
	assert_eq(int(frozen.action), AniAction.Clip.CONTROLLED, "冻结切换到控制姿态")
	assert_eq(float(frozen.time), 0.0, "控制姿态从首帧定格")
	for code: int in StatusEffect.FROZEN_CODES:
		ball.statuses = {code: {"stacks": 1, "remaining": 3}}
		actor.present(ball, pose)
		actor.battle_pose.monster.advance(0.2)
		assert_eq(actor.battle_pose.monster.playback_state(), frozen, "每种冻结状态都保持控制帧")
	other.battle_pose.monster.advance(0.1)
	assert_gt(float(other.battle_pose.monster.playback_state().time), 0.0, "其他精灵继续播放")
	var icon: Node2D = actor.status_icons.get_child(0)
	icon.set_manual(true)
	icon.advance(0.1)
	assert_gt(float(icon.playback_state().time), 0.0, "冰晶特效继续播放")
	actor.present(ball, {"action": AniAction.Clip.DAMAGED, "revision": 1})
	actor.present(ball, pose)
	assert_eq(actor.battle_pose.monster.playback_state(), frozen, "受击结束后仍有控制时恢复控制帧")
	ball.statuses.clear()
	actor.present(ball, pose)
	assert_eq(int(actor.battle_pose.monster.playback_state().action), AniAction.Clip.IDLE,
		"解除冻结后恢复正常姿态")
	actor.battle_pose.monster.advance(0.05)
	assert_gt(float(actor.battle_pose.monster.playback_state().time), 0.0,
		"解除冻结后继续播放")
	ball.statuses[2] = {"stacks": 1, "remaining": 3}
	actor.present(ball, pose)
	var damaged := {"action": AniAction.Clip.DAMAGED, "revision": 1}
	actor.present(ball, damaged)
	ball.statuses.clear()
	actor.present(ball, damaged)
	assert_eq(int(actor.battle_pose.monster.playback_state().action), AniAction.Clip.DAMAGED,
		"解除冻结时恢复受击动作")


func test_frozen_actor_death_and_revival_restore_playback() -> void:
	var actor: Control = ActorScene.instantiate()
	add_child_autofree(actor)
	var ball := {"species": 3, "direction": 0, "hp": 10,
		"statuses": {2: {"stacks": 1, "remaining": 3}}}
	var pose := {"action": AniAction.Clip.IDLE, "revision": 0}
	actor.battle_pose.monster.set_manual(true)
	actor.present(ball, pose)
	ball.hp = 0
	ball.statuses.clear()
	ball["presentation_identity"] = "special/battle_grave"
	actor.present(ball, pose)
	actor.battle_pose.monster.advance(0.05)
	assert_eq(actor.battle_pose.monster.playback_state().identity, "special/battle_grave")
	assert_gt(float(actor.battle_pose.monster.playback_state().time), 0.0, "墓碑不继承冻结")
	ball.hp = 10
	ball.erase("presentation_identity")
	actor.present(ball, pose)
	actor.battle_pose.monster.advance(0.05)
	assert_gt(float(actor.battle_pose.monster.playback_state().time), 0.0, "复活后的精灵继续播放")


func test_freeze_renders_control_pose_and_keeps_it_still() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(160, 160)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var actor: Control = ActorScene.instantiate()
	viewport.add_child(actor)
	actor.position = Vector2(80, 110)
	actor.battle_pose.monster.set_manual(true)
	var ball := {"species": 13, "direction": 0, "hp": 10, "statuses": {}}
	var pose := {"action": AniAction.Clip.IDLE, "revision": 0}
	actor.present(ball, pose)
	await get_tree().process_frame
	RenderingServer.force_draw(false)
	var idle: Image = viewport.get_texture().get_image()
	ball.statuses[2] = {"stacks": 1, "remaining": 3}
	actor.present(ball, pose)
	actor.status_icons.visible = false
	await get_tree().process_frame
	RenderingServer.force_draw(false)
	var frozen: Image = viewport.get_texture().get_image()
	assert_gt(idle.get_used_rect().get_area(), 0, "正常姿态有可见像素")
	assert_gt(frozen.get_used_rect().get_area(), 0, "隐藏冰晶后控制帧仍有可见像素")
	assert_ne(frozen.get_data(), idle.get_data(), "冻结时实际显示控制姿态")
	actor.battle_pose.monster.advance(0.2)
	await get_tree().process_frame
	RenderingServer.force_draw(false)
	assert_eq(viewport.get_texture().get_image().get_data(), frozen.get_data(), "控制姿态保持不动")


func test_freeze_effect_renders_and_disappears() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(160, 160)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var actor: Control = ActorScene.instantiate()
	viewport.add_child(actor)
	actor.position = Vector2(80, 80)
	var ball := {"direction": 0, "hp": 10, "statuses": {2: {"stacks": 1, "remaining": 3}}}
	actor.present(ball, {})
	var icon: Node2D = actor.status_icons.get_child(0)
	icon.set_manual(true)
	icon.advance(0.1)
	await get_tree().process_frame
	RenderingServer.force_draw(false)
	var frozen: Image = viewport.get_texture().get_image()
	assert_gt(frozen.get_used_rect().get_area(), 0, "冻结状态产生可见像素")
	ball.statuses.clear()
	actor.present(ball, {})
	await get_tree().process_frame
	RenderingServer.force_draw(false)
	var cleared: Image = viewport.get_texture().get_image()
	assert_eq(cleared.get_used_rect().get_area(), 0, "解除后不再渲染冰晶")

## 原生 `Param_activeDraw` 用对象当前坐标画状态图标（已经含 `procPosition` 的逐帧位移），
## y 轴固定 +20；所以图标要跟 `Pose` 的位移走，不能钉在槽位上。
func test_icons_follow_the_pose_shift() -> void:
	var actor_like: Control = ActorScene.instantiate()
	add_child_autofree(actor_like)
	var ball := {"direction": 0, "hp": 10, "statuses": {33: {"stacks": 1, "remaining": 17}}}
	actor_like.present(ball, {})
	actor_like.motion_offset = Vector2(-5, -14)
	assert_eq(actor_like.status_icons.global_position - actor_like.global_position, Vector2(-5, 20),
		"不重画也跟随横移，图标不随本体跳跃")
	assert_eq(actor_like.battle_pose.global_position - actor_like.global_position, Vector2(-5, -14))
	assert_true(actor_like.status_icons.is_visible_in_tree(), "本体隐藏不影响状态图标")


func test_frog_keeps_its_own_animation_under_control() -> void:
	var actor: Control = ActorScene.instantiate()
	add_child_autofree(actor)
	var ball := {"species": 3, "direction": 0, "hp": 10,
		"statuses": {24: {"stacks": 1}, 2: {"stacks": 1}}}
	var monster: Node2D = actor.battle_pose.monster
	monster.set_manual(true)
	actor.present(ball, {"action": AniAction.Clip.IDLE})
	monster.advance(0.11)
	assert_gt(monster.frame_index(), 0, "Battle_Frog_procAction 始终循环替身的动作 0")
	actor.present(ball, {"action": AniAction.Clip.DAMAGED, "looped": false})
	assert_eq([monster.playback_state().action, monster.playback_state().looped], [0, true])
	ball.statuses.erase(24)
	actor.present(ball, {"action": AniAction.Clip.IDLE})
	assert_eq(monster.playback_state().action, 2, "解除变蛙后仍受冻结控制")


func test_transform_replaces_pose_and_restores_original_species() -> void:
	var pose: Control = PoseScene.instantiate()
	add_child_autofree(pose)
	var ball := {"species": 49, "direction": 0, "statuses": {}}
	for code: int in [24, 25, 26]:
		ball.statuses = {code: {"stacks": 1, "remaining": 3}}
		pose.present(ball, 99, 1.0, true, true)
		assert_eq([pose.monster.playback_state().identity, pose.monster.playback_state().action],
			["special/monster_transform", 0], "变蛙替身缺少请求动作时回待机")
	ball.statuses.clear()
	pose.present(ball, 0, 1.0, true)
	assert_eq([pose.monster.playback_state().identity, int(ball.species)],
		["mon2/m_b_049_1", 49], "解除变形恢复原外观，不修改实际物种")


func test_grave_presentation_does_not_replace_species_id() -> void:
	var pose: Control = PoseScene.instantiate()
	add_child_autofree(pose)
	var ball := {"species": 999, "direction": 0, "statuses": {},
		"presentation_identity": "special/battle_grave"}
	pose.present(ball, 0, 1.0, false)
	assert_eq(pose.monster.playback_state().identity, "special/battle_grave")
	assert_eq(ball.species, 999)


func test_transform_smoke_finishes_once_while_petrify_icon_loops() -> void:
	var actor: Control = ActorScene.instantiate()
	add_child_autofree(actor)
	var ball := {"direction": 0, "hp": 10, "statuses": {
		24: {"stacks": 1, "remaining": 3}, 6: {"stacks": 1, "remaining": 3},
	}}
	actor.present(ball, {})
	var icons: Array[Node] = actor.status_icons.get_children()
	for icon: Node2D in icons:
		icon.set_manual(true)
		icon.advance(10.0)
	actor.present(ball, {})
	assert_eq(_visible_icons(actor), 1, "变形烟雾播完隐藏，不误接技能增益图标或每帧重播")
	for icon: Node2D in icons:
		if icon.visible:
			assert_eq([icon.playback_state().action, icon.playback_state().looped],
				[8, true], "石化入场仍接循环图标")
	ball.statuses[24].stacks = 2
	actor.present(ball, {})
	assert_eq(_visible_icons(actor), 2, "再次施加变形才重播烟雾")
	var smoke: Node2D = icons[1]
	smoke.advance(8.5 * FramePacing.NATIVE_FRAME_SECONDS)
	assert_true(smoke.visible, "再次施加时烟雾仍播满 9 帧")
	smoke.advance(FramePacing.NATIVE_FRAME_SECONDS)
	assert_false(smoke.visible, "第二次烟雾也要自行收起")
