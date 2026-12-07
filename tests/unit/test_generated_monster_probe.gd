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
			hits.clear()
			clones.clear()
			sounds.clear()
			var clips: Array[StringName] = monster.get(sequence + "_clips") \
				if sequence.begins_with("awakened_") else monster.get(sequence.trim_prefix("battle_") + "_clips")
			assert_true(view.play_sequence(clips))
			for i: int in 300:
				view.animation_player.advance(0.05)
			for event_id: String in monster.hit_events:
				if event_id.begins_with(sequence + "_"):
					assert_true(hits.has(event_id), event_id)
			for event_id: String in monster.clone_events:
				if event_id.begins_with(sequence + "_"):
					assert_true(clones.has(event_id), event_id)
			var profile: Array = monster.data.battle_profile["skill" if sequence.ends_with("skill") else "attack"]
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
		_compare_library(view.animation_player, awakened if ResourceLoader.exists(awakened) else battle,
			"awakened", "A_" if ResourceLoader.exists(awakened) else "B_")
		view.play_action(MonsterView.Action.AWAKENED_IDLE)
		view.animation_player.advance(0.0)
		assert_true(_visible_only(view, "A_" if ResourceLoader.exists(awakened) else "B_"))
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
			var old_path := String(old_animation.track_get_path(track))
			var new_path := "Body/" + prefix + old_path if old_path.begins_with("Layer") else old_path
			var new_track := converted.find_track(NodePath(new_path), old_animation.track_get_type(track))
			if new_track < 0:
				same = same and _is_shadow_only_layer(source, old_path.get_slice(":", 0))
				continue
			same = same and converted.track_get_key_count(new_track) == old_animation.track_get_key_count(track)
			for key: int in old_animation.track_get_key_count(track):
				same = same and is_equal_approx(
					old_animation.track_get_key_time(track, key), converted.track_get_key_time(new_track, key))
				var old_value: Variant = old_animation.track_get_key_value(track, key)
				var new_value: Variant = converted.track_get_key_value(new_track, key)
				if old_value is AtlasTexture and old_value.atlas.resource_path.begins_with(
						"res://engine/anim/actor_shadow/"):
					same = same and new_value == null
				elif old_value is AtlasTexture and old_value.atlas.resource_path == \
						"res://engine/anim/monster_attack_effect/attack_effect.webp":
					same = same and new_value is AtlasTexture and new_value.atlas == old_value.atlas \
						and new_value.region == old_value.region
				elif old_value is AtlasTexture and new_value is AtlasTexture:
					same = same and old_value.region.size == new_value.region.size
				elif old_value is ShaderMaterial and new_value is ShaderMaterial:
					same = same and old_value.shader.resource_path == new_value.shader.resource_path
				else:
					same = same and old_value == new_value
		assert_true(same, "%s %s preserves source tracks" % [path, clip])
		for track: int in converted.get_track_count():
			assert_false(String(converted.track_get_path(track)).begins_with("ActorShadow:"))
	original.free()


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
