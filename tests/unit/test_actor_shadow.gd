extends "res://tests/unit/gut_case.gd"

const ActorShadow = preload("res://engine/anim/actor_shadow/actor_shadow.gd")
const SHADOW = preload("res://engine/anim/actor_shadow/actor_shadow.tscn")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")


func test_shadow_works_as_a_standalone_actor_component() -> void:
	var shadow := SHADOW.instantiate() as ActorShadow
	var battle_texture := shadow.texture
	shadow.field_mode = true
	add_child_autofree(shadow)
	assert_eq(shadow.texture, shadow.field_texture)
	shadow.set_field_mode(false)
	assert_eq(shadow.texture, battle_texture)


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
