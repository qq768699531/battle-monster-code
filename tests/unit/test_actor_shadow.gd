extends "res://tests/unit/gut_case.gd"

const ActorShadow = preload("res://engine/anim/actor_shadow/actor_shadow.gd")
const SHADOW = preload("res://engine/anim/actor_shadow/actor_shadow.tscn")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const MonsterView = preload("res://engine/anim/monster_content_view/monster_content_view.gd")
const MULTIPLY_SHADER = preload("res://engine/anim/native_blend/native_blend_mul.gdshader")
const MULTIPLY_MODE := 20


func test_shadow_works_as_a_standalone_actor_component() -> void:
	var shadow := SHADOW.instantiate() as ActorShadow
	var battle_texture := shadow.texture
	var material := shadow.material as ShaderMaterial
	assert_not_null(material)
	assert_eq(material.shader, MULTIPLY_SHADER)
	assert_eq(material.get_shader_parameter("native_mode"), MULTIPLY_MODE)
	shadow.field_mode = true
	add_child_autofree(shadow)
	assert_eq(shadow.texture, shadow.field_texture)
	assert_eq(shadow.material, material)
	shadow.set_field_mode(false)
	assert_eq(shadow.texture, battle_texture)
	assert_eq(shadow.material, material)


func test_existing_actors_use_the_shared_shadow() -> void:
	for actor: Array in [
		["res://content/actors/hero/h_f_01/h_f_01.tscn", "hero/h_f_01", true],
		["res://content/actors/hero/h_b_01/h_b_01.tscn", "hero/h_b_01", false],
		["res://content/actors/npc/n_f_02/n_f_02.tscn", "npc/n_f_02", true],
	]:
		var scene: PackedScene = load(actor[0])
		var instance := scene.instantiate()
		add_child_autofree(instance)
		var shadows := instance.get_children().filter(func(child: Node) -> bool:
			return child is ActorShadow)
		assert_eq(shadows.size(), 1, actor[1])
		if shadows.size() == 1:
			assert_eq(shadows[0].field_mode, actor[2], actor[1])
		var view := preload("res://engine/anim/monster_animation/monster_animation.tscn").instantiate() as MonsterAnimation
		add_child_autofree(view)
		assert_true(view.present(actor[1], 0), view.last_error)


func test_migrated_actors_have_valid_animation_tracks() -> void:
	var identities: Array[String] = ["hero/h_f_01", "hero/h_b_01"]
	for id: int in [2, 3, 4, 5, 6, 7, 9, 10, 11, 13, 14, 15, 16, 20, 23, 27, 28,
			30, 32, 36, 37, 46, 47, 48, 49]:
		identities.append("npc/n_f_%02d" % id)
	var view := preload("res://engine/anim/monster_animation/monster_animation.tscn").instantiate() as MonsterAnimation
	add_child_autofree(view)
	view.set_manual(true)
	for identity: String in identities:
		var counts := MonsterAnimation.frame_counts(identity)
		assert_gt(counts.size(), 0, identity)
		for action: int in counts:
			if int(counts[action]) <= 0:
				continue
			assert_true(view.present(identity, action, 0, false), view.last_error)
			for frame: int in int(counts[action]):
				view.seek_frame(frame)


func test_battle_attack_projection_moves_on_the_body_clock_and_resets() -> void:
	var view := preload("res://engine/anim/monster_animation/monster_animation.tscn").instantiate() as MonsterAnimation
	add_child_autofree(view)
	view.position = Vector2(120, 80)
	view.set_manual(true)
	for direction: int in [0, 1]:
		var sign := -1.0
		if direction == 0:
			sign = 1.0
		assert_true(view.present("mon2/m_b_000_1", AniAction.Clip.ATTACK, direction, false))
		var shadow: Sprite2D = view.visible_sprites()[0]
		assert_almost_eq((shadow.global_transform * shadow.get_rect().get_center()).x,
			view.position.x + 37.0 * sign, 0.001)
		view.advance(FramePacing.NATIVE_FRAME_SECONDS)
		assert_almost_eq((shadow.global_transform * shadow.get_rect().get_center()).x,
			view.position.x + 33.0 * sign, 0.001, "ANI 普攻第二帧的地面投影随动作移动")
		assert_true(view.present("mon2/m_b_000_1", AniAction.Clip.IDLE, direction, true))
		assert_almost_eq((shadow.global_transform * shadow.get_rect().get_center()).x,
			view.position.x, 0.001, "待机恢复原槽位投影")


func test_skill_projection_changes_frame_and_respects_shadow_suppression() -> void:
	var view := preload("res://engine/anim/monster_animation/monster_animation.tscn").instantiate() as MonsterAnimation
	add_child_autofree(view)
	view.set_manual(true)
	assert_true(view.present("mon2/m_b_000_1", AniAction.Clip.SKILL, 0, false))
	var shadow: Sprite2D = view.visible_sprites()[0]
	var original_texture: Texture2D = shadow.texture
	view.advance(FramePacing.NATIVE_FRAME_SECONDS * 5.0)
	assert_ne(shadow.texture, original_texture, "技能第五帧后切换原版小投影")
	assert_almost_eq((shadow.global_transform * shadow.get_rect().get_center()).x,
		33.0, 0.001)
	view.set_shadow_visible(false)
	view.advance(FramePacing.NATIVE_FRAME_SECONDS * 5.0)
	assert_false(shadow.visible, "动画继续推进不能覆盖分身的阴影隐藏状态")
	view.set_shadow_visible(true)
	assert_eq(shadow.texture, original_texture, "技能第十帧回到原版大投影")
	assert_almost_eq((shadow.global_transform * shadow.get_rect().get_center()).x,
		56.0, 0.001)
	assert_true(view.present("mon2/m_b_035_1", AniAction.Clip.CLONE_A, 0, false))
	assert_true(view.visible_sprites().all(func(sprite: Sprite2D) -> bool:
		return not sprite is ActorShadow), "无投影的原版动作不能补固定阴影")


func test_native_skill_keeps_its_authored_shadow_near_attack_layer() -> void:
	var view := preload("res://engine/anim/monster_animation/monster_animation.tscn").instantiate() as MonsterAnimation
	add_child_autofree(view)
	view.set_manual(true)
	for direction: int in [0, 1]:
		var sign := -1.0
		if direction == 0:
			sign = 1.0
		assert_true(view.present("mon2/m_b_013_1", AniAction.Clip.SKILL, direction, false))
		var shadow: Sprite2D = view.visible_sprites()[0]
		# 原 ANI 第 11 帧阴影 x=41；第 12 帧阴影 x=-74，攻击图层 x=-71/-76。
		view.advance(FramePacing.NATIVE_FRAME_SECONDS * 11.25)
		assert_almost_eq((shadow.global_transform * shadow.get_rect().get_center()).x,
			-41.0 * sign, 0.001)
		view.advance(FramePacing.NATIVE_FRAME_SECONDS)
		assert_almost_eq((shadow.global_transform * shadow.get_rect().get_center()).x,
			74.0 * sign, 0.001, "原版技能帧保留攻击图层附近的阴影位置")
		view.advance(FramePacing.NATIVE_FRAME_SECONDS)
		assert_almost_eq((shadow.global_transform * shadow.get_rect().get_center()).x,
			82.0 * sign, 0.001)
		assert_true(view.present("mon2/m_b_013_1", AniAction.Clip.IDLE, direction, true))
		assert_almost_eq((shadow.global_transform * shadow.get_rect().get_center()).x,
			0.0, 0.001, "切回待机后使用原版待机投影")


func test_native_multi_projection_frame_clears_when_switching_actions() -> void:
	var view := preload("res://content/monsters/species/monster_065/monster_065.tscn").instantiate() as MonsterView
	add_child_autofree(view)
	view.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view.play_clip(&"battle/action_005_clone_a")
	view.animation_player.advance(FramePacing.NATIVE_FRAME_SECONDS * 2.5)
	var layers: Array[Node] = view.shadow.sprite_layers()
	assert_eq(layers.filter(func(layer: Node) -> bool: return layer.is_visible_in_tree()).size(),
		8, "原版分身帧的八个投影不能合并成固定单影")
	view.play_clip(&"battle/action_007")
	view.animation_player.advance(0.0)
	assert_false(view.shadow.visible, "空帧隐藏整组投影")
	view.play_action(MonsterView.Action.BATTLE_IDLE)
	view.animation_player.advance(0.0)
	assert_eq(layers.filter(func(layer: Node) -> bool: return layer.is_visible_in_tree()).size(),
		1, "切回待机不得残留分身投影")
