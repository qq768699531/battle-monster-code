extends GutTest

const Catalog = preload("res://engine/data/monster_content/monster_content_catalog.gd")
const MonsterView = preload("res://engine/anim/monster_content_view/monster_content_view.gd")


func test_generated_scenes_load_and_emit_events() -> void:
	var catalog := Catalog.new()
	catalog.entries = [
		load("res://content/monsters/species/monster_000/monster_000.monster.gd"),
		load("res://content/monsters/species/monster_017/monster_017.monster.gd"),
		load("res://content/monsters/species/monster_106/monster_106.monster.gd"),
	]
	assert_true(catalog.load_manifest())
	for monster: Resource in catalog.monsters.values():
		var view: MonsterView = monster.scene.instantiate()
		add_child_autofree(view)
		view.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		view.animation_player.callback_mode_method = AnimationMixer.ANIMATION_CALLBACK_MODE_METHOD_IMMEDIATE
		var hits: Array[String] = []
		var clones: Array[String] = []
		var sounds: Array[int] = []
		view.hit_requested.connect(func(id: StringName) -> void: hits.append(String(id)))
		view.clone_requested.connect(func(id: StringName) -> void: clones.append(String(id)))
		view.sound_requested.connect(func(id: int) -> void: sounds.append(id))
		for sequence: String in ["battle_attack", "battle_skill", "awakened_attack", "awakened_skill"]:
			_assert_sequence(view, monster, sequence, hits, clones, sounds)


func test_track_comparison_detects_changed_values() -> void:
	var original := Animation.new()
	var converted := Animation.new()
	for animation: Animation in [original, converted]:
		var track := animation.add_track(Animation.TYPE_VALUE)
		animation.track_set_path(track, NodePath("Layer0:visible"))
		animation.track_insert_key(track, 0.0, true)
	converted.track_set_path(0, NodePath("Body/B_Layer0:visible"))
	var source := AnimationPlayer.new()
	assert_true(_compare_track(source, original, converted, 0, "B_", true))
	converted.track_set_key_value(0, 0, false)
	assert_false(_compare_track(source, original, converted, 0, "B_", true))
	source.free()


func _assert_sequence(view: MonsterView, monster: Resource, sequence: String,
		hits: Array[String], clones: Array[String], sounds: Array[int]) -> void:
	hits.clear()
	clones.clear()
	sounds.clear()
	var clips: Array[StringName]
	if sequence.begins_with("awakened_"):
		clips = monster.get(sequence + "_clips")
	else:
		clips = monster.get(sequence.trim_prefix("battle_") + "_clips")
	assert_true(view.play_sequence(clips))
	for i: int in 300:
		view.animation_player.advance(0.05)
	for event_id: String in monster.hit_events:
		if event_id.begins_with(sequence + "_"):
			assert_true(hits.has(event_id), event_id)
	for event_id: String in monster.clone_events:
		if event_id.begins_with(sequence + "_"):
			assert_true(clones.has(event_id), event_id)
	var profile_key := "attack"
	if sequence.ends_with("skill"):
		profile_key = "skill"
	var profile: Array = monster.data.battle_profile[profile_key]
	var expected_sounds: Array[int] = []
	for segment: Dictionary in profile:
		for sound: Dictionary in segment.get("sounds", []):
			expected_sounds.append(sound.id)
	assert_eq(sounds, expected_sounds, "%d %s" % [monster.id, sequence])


func test_generated_libraries_preserve_source_tracks() -> void:
	for id: int in [0, 17, 106]:
		var script: Script = load("res://content/monsters/species/monster_%03d/monster_%03d.monster.gd" % [id, id])
		var monster: Resource = script.new()
		var view: MonsterView = monster.scene.instantiate()
		add_child(view)
		var shadow: Sprite2D
		for child: Node in view.get_children():
			if child.name == &"ActorShadow":
				shadow = child
		assert_not_null(shadow)
		view.position = Vector2(30, 40)
		assert_eq(shadow.global_position, view.global_position)
		assert_true(_visible_only(view, "B_"))
		view.play_action(MonsterView.Action.BATTLE_IDLE)
		view.animation_player.advance(0.0)
		assert_true(_visible_only(view, "B_"))
		view.play_action(MonsterView.Action.FIELD_FOLLOW)
		view.animation_player.advance(0.0)
		assert_true(_visible_only(view, "F_"))
		var field := "res://content/monsters/mon1/m_f_%03d/m_f_%03d.tscn" % [id, id]
		var battle := "res://content/monsters/mon2/m_b_%03d_1/m_b_%03d_1.tscn" % [id, id]
		var awakened := "res://content/monsters/mon2/m_b_%03d_2/m_b_%03d_2.tscn" % [id, id]
		_compare_library(view.animation_player, field, "field", "F_")
		_compare_library(view.animation_player, battle, "battle", "B_")
		var awakened_path := battle
		var awakened_prefix := "B_"
		if ResourceLoader.exists(awakened):
			awakened_path = awakened
		if ResourceLoader.exists(awakened):
			awakened_prefix = "A_"
		_compare_library(view.animation_player, awakened_path, "awakened", awakened_prefix)
		view.play_action(MonsterView.Action.AWAKENED_IDLE)
		view.animation_player.advance(0.0)
		var visible_prefix := "B_"
		if ResourceLoader.exists(awakened):
			visible_prefix = "A_"
		assert_true(_visible_only(view, visible_prefix))
		view.free()


func _visible_only(view: Node, prefix: String) -> bool:
	var found := false
	for node: Node in view.body.get_children():
		if node is Sprite2D and node.visible:
			if not node.name.begins_with(prefix):
				return false
			found = true
	return found


func _compare_library(player: AnimationPlayer, path: String, name: String, prefix: String) -> void:
	var original: Node = (load(path) as PackedScene).instantiate()
	var source: AnimationPlayer
	for child: Node in original.get_children():
		if child is AnimationPlayer:
			source = child
			break
	for clip: StringName in source.get_animation_list():
		var old_animation := source.get_animation(clip)
		var converted := player.get_animation(name + "/" + String(clip))
		assert_not_null(converted, "%s %s" % [path, clip])
		if converted == null:
			continue
		var same := is_equal_approx(old_animation.length, converted.length)
		for track: int in old_animation.get_track_count():
			same = _compare_track(source, old_animation, converted, track, prefix, same)
		assert_true(same, "%s %s preserves source tracks" % [path, clip])
		for track: int in converted.get_track_count():
			var target := converted.track_get_path(track)
			if target.get_name(0) == &"ActorShadow":
				assert_eq(target, ^"ActorShadow:animation_frame", "阴影只接收整帧投影，不直接改写节点属性")
				assert_eq(converted.track_get_type(track), Animation.TYPE_VALUE)
				assert_eq(converted.value_track_get_update_mode(track), Animation.UPDATE_DISCRETE)
	original.free()


func _compare_track(source: AnimationPlayer, original: Animation, converted: Animation,
		track: int, prefix: String, same: bool) -> bool:
	var old_path := String(original.track_get_path(track))
	var new_path := old_path
	if old_path.begins_with("Layer"):
		new_path = "Body/" + prefix + old_path
	var new_track := converted.find_track(NodePath(new_path), original.track_get_type(track))
	if new_track < 0:
		return same and _is_shadow_only_layer(source, old_path.get_slice(":", 0))
	same = same and converted.track_get_key_count(new_track) == original.track_get_key_count(track)
	for key: int in original.track_get_key_count(track):
		same = same and is_equal_approx(
			original.track_get_key_time(track, key), converted.track_get_key_time(new_track, key))
		var old_value: Variant = original.track_get_key_value(track, key)
		var new_value: Variant = converted.track_get_key_value(new_track, key)
		same = _compare_track_value(old_value, new_value, same)
	return same


func _compare_track_value(old_value: Variant, new_value: Variant, same: bool) -> bool:
	if old_value is AtlasTexture and old_value.atlas.resource_path.begins_with(
			"res://engine/anim/actor_shadow/"):
		return same and new_value == null
	if old_value is AtlasTexture and old_value.atlas.resource_path == \
			"res://engine/anim/monster_attack_effect/attack_effect.webp":
		return same and new_value is AtlasTexture and new_value.atlas == old_value.atlas \
			and new_value.region == old_value.region
	if old_value is AtlasTexture and new_value is AtlasTexture:
		return same and old_value.region.size == new_value.region.size
	if old_value is ShaderMaterial and new_value is ShaderMaterial:
		return same and old_value.shader.resource_path == new_value.shader.resource_path
	return same and old_value == new_value


func _is_shadow_only_layer(source: AnimationPlayer, layer: String) -> bool:
	var found_shadow := false
	for clip: StringName in source.get_animation_list():
		var animation := source.get_animation(clip)
		var track := animation.find_track(NodePath(layer + ":texture"), Animation.TYPE_VALUE)
		if track < 0:
			continue
		for key: int in animation.track_get_key_count(track):
			var texture: Variant = animation.track_get_key_value(track, key)
			if texture == null:
				continue
			if not texture is AtlasTexture or not texture.atlas.resource_path.begins_with(
					"res://engine/anim/actor_shadow/"):
				return false
			found_shadow = true
	return found_shadow
