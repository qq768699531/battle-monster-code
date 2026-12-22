extends GutTest

const Catalog = preload("res://engine/data/monster_content/monster_content_catalog.gd")
const ResourceCatalog = preload("res://engine/data/resource_catalog/resource_catalog.gd")
const MonsterView = preload("res://engine/anim/monster_content_view/monster_content_view.gd")
const LITTLE = preload("res://tests/unit/monster_definition_fixture/little.monster.gd")
const MANIFEST = preload("res://content/monsters/monster_manifest.tres")


func test_converted_species_from_explicit_manifest_load() -> void:
	var catalog := Catalog.new()
	catalog.entries = MANIFEST.entries.duplicate()
	assert_false(catalog.entries.is_empty())
	assert_true(catalog.load_manifest())
	assert_eq(catalog.monsters.size(), MANIFEST.entries.size())


func test_species_scripts_only_initialize_content() -> void:
	# 反射方法表包含基类与生成的属性访问器。这里只检查定义脚本实际声明的方法。
	var declarations := RegEx.create_from_string(r"(?m)^[ \t]*(?:static[ \t]+)?func[ \t]+(\w+)")
	var unexpected: Array[String] = []
	for entry: Resource in MANIFEST.entries:
		if entry is Script:
			var script: Script = entry
			while script != null and script != Catalog.MonsterContent:
				for declaration in declarations.search_all(script.source_code):
					if declaration.get_string(1) != "_init":
						unexpected.append("%s / %s" % [script.resource_path, declaration.get_string(1)])
				script = script.get_base_script()
	assert_eq(unexpected, [])


func test_awakened_battle_profile_is_converted_with_gameplay_data() -> void:
	var monster := preload("res://content/monsters/species/monster_000/monster_000.monster.gd").new()
	var awakened_profile: Dictionary = monster.data.battle_profile.duplicate(true)
	awakened_profile.status = 7
	monster.awakened.data = {"battle_profile": awakened_profile}
	assert_eq(monster.gameplay_configuration_error(), "")
	var definition: MonsterDefinition = monster.gameplay_definition()
	assert_eq(definition.awakened_variant().battle_profile.status, 7)
	assert_ne(definition.battle_profile.status, 7, "觉醒配置不能修改普通形态")
	monster.awakened.data.battle_profile = 7
	assert_string_contains(monster.gameplay_configuration_error(), "battle_profile")


func test_loads_listed_content_and_awakened_form() -> void:
	var assets := ResourceCatalog.new()
	assets.monster_manifest = Catalog.new()
	assets.monster_manifest.entries = [LITTLE]
	var catalog: Resource = assets.load_monster_content_catalog()
	assert_not_null(catalog)
	var monster: Resource = catalog.monsters[42]
	assert_eq(monster.id, 42)
	assert_eq(monster.data["power"], 2)
	assert_eq(monster.awakened["data"]["power"], 4)
	assert_eq(monster.attack_clips, [&"battle_attack", &"attack_second_hit"])
	assert_eq(monster.clone_clips["decoy"], &"clone_decoy")
	assert_eq(monster.hit_events["second"]["percent"], 50)
	var instance: Node = monster.scene.instantiate()
	assert_not_null(instance)
	instance.free()
	var chinese := Translation.new()
	chinese.locale = "zh_CN"
	chinese.add_message("monster/little:name", "小精灵")
	chinese.add_message("monster/little:skill_description", "技能描述")
	var english := Translation.new()
	english.locale = "en"
	english.add_message("monster/little:name", "Little monster")
	english.add_message("monster/little:skill_description", "Skill description")
	TranslationServer.add_translation(chinese)
	TranslationServer.add_translation(english)
	var old_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	assert_eq(monster.text("name"), "小精灵")
	assert_eq(monster.text("skill_description"), "技能描述")
	TranslationServer.set_locale("en_US")
	assert_eq(monster.text("name"), "Little monster")
	assert_eq(monster.text("missing"), "")
	assert_push_error("Monster text key not found: 42 missing")
	monster.text_keys["untranslated"] = "monster/little:untranslated"
	assert_eq(monster.text("untranslated"), "")
	assert_push_error("Monster translation not found: 42 monster/little:untranslated")
	TranslationServer.set_locale(old_locale)
	TranslationServer.remove_translation(chinese)
	TranslationServer.remove_translation(english)
	assets.free()


func test_duplicate_content_id_is_rejected() -> void:
	var catalog := Catalog.new()
	catalog.entries = [LITTLE, LITTLE]
	assert_false(catalog.load_manifest())
	assert_push_error("Duplicate monster id in manifest: 42")


func test_manifest_ignores_unlisted_content_and_rejects_mixed_duplicate_ids() -> void:
	var catalog := Catalog.new()
	var legacy := MonsterDefinition.new()
	legacy.id = -1
	catalog.entries = [legacy]
	assert_false(catalog.load_manifest())
	assert_push_error("Invalid monster id: -1")
	legacy.id = 42
	catalog.entries = [legacy]
	assert_true(catalog.load_manifest())
	assert_eq(catalog.monsters[42], legacy)
	catalog.entries = [legacy, LITTLE]
	assert_false(catalog.load_manifest())
	assert_push_error("Duplicate monster id in manifest: 42")
	assert_eq(catalog.monsters[42], legacy)
	catalog.entries = [LITTLE, legacy]
	assert_false(catalog.load_manifest())
	assert_push_error("Duplicate monster id in manifest: 42")
	assert_eq(catalog.monsters[42], legacy)


func test_monster_scene_plays_distinct_actions() -> void:
	var view := preload("res://tests/unit/monster_definition_fixture/little.tscn").instantiate() as MonsterView
	add_child_autofree(view)
	for action: int in MonsterView.ANIMATIONS.size():
		view.play_action(action)
		assert_eq(view.animation_player.current_animation, String(MonsterView.ANIMATIONS[action]))
		assert_true(view.animation_player.is_playing())
	view.play_clip(&"attack_second_hit")
	assert_eq(view.animation_player.current_animation, "attack_second_hit")
	view.play_clip(&"missing_clip")
	assert_push_error("Monster scene is missing animation: missing_clip")


func test_common_shadow_tracks_the_action_context() -> void:
	var view := preload("res://tests/unit/monster_definition_fixture/little.tscn").instantiate() as MonsterView
	add_child_autofree(view)
	var battle_texture := view.shadow.texture
	view.play_action(MonsterView.Action.FIELD_FOLLOW)
	assert_eq(view.shadow.texture, preload("res://engine/anim/actor_shadow/field_1.tres"))
	view.play_clip(&"field_follow", true)
	assert_eq(view.shadow.texture, preload("res://engine/anim/actor_shadow/field_1.tres"))
	view.play_action(MonsterView.Action.BATTLE_IDLE)
	assert_eq(view.shadow.texture, battle_texture)


func test_monster_scene_requires_awakened_animations_only_when_awakened() -> void:
	var view := preload("res://tests/unit/monster_definition_fixture/little.tscn").instantiate() as MonsterView
	add_child_autofree(view)
	var library := AnimationLibrary.new()
	for index: int in MonsterView.Action.AWAKENED_IDLE:
		library.add_animation(MonsterView.ANIMATIONS[index], Animation.new())
	view.animation_player.remove_animation_library(&"")
	view.animation_player.add_animation_library(&"", library)
	assert_eq(view.animation_configuration_error(false), "")
	assert_eq(view.animation_configuration_error(true), "Monster scene is missing animation: awakened_idle")
	library.remove_animation(&"battle_idle")
	assert_eq(view.animation_configuration_error(false), "Monster scene is missing animation: battle_idle")


func test_defined_actions_and_events_are_validated() -> void:
	var monster := preload("res://tests/unit/monster_definition_fixture/little.monster.gd").new()
	var view := monster.scene.instantiate() as MonsterView
	assert_eq(monster.action_configuration_error(), "")
	assert_eq(view.animation_configuration_error(true, monster.action_clips(), monster.hit_events, monster.clone_clips), "")
	monster.attack_clips.append(&"missing_segment")
	assert_eq(view.animation_configuration_error(true, monster.action_clips(), monster.hit_events, monster.clone_clips),
		"Monster scene is missing animation: missing_segment")
	monster.attack_clips.pop_back()
	monster.hit_events.erase("second")
	assert_eq(view.animation_configuration_error(true, monster.action_clips(), monster.hit_events, monster.clone_clips),
		"Undefined monster animation event: second")
	monster.hit_events["second"] = {"percent": 50, "all": false, "behind": false}
	monster.clone_clips.erase("decoy")
	assert_eq(view.animation_configuration_error(true, monster.action_clips(), monster.hit_events, monster.clone_clips),
		"Undefined monster animation event: decoy")
	monster.follow_clips.erase("up")
	assert_eq(monster.action_configuration_error(), "Monster follow animation is missing: up")
	view.free()


func test_animation_timeline_emits_multiple_hits_and_clone() -> void:
	var view := preload("res://tests/unit/monster_definition_fixture/little.tscn").instantiate() as MonsterView
	add_child_autofree(view)
	var events: Array[String] = []
	view.hit_requested.connect(func(id: StringName) -> void: events.append("hit:" + String(id)))
	view.clone_requested.connect(func(id: StringName) -> void: events.append("clone:" + String(id)))
	view.sound_requested.connect(func(id: int) -> void: events.append("sound:" + str(id)))
	view.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view.animation_player.callback_mode_method = AnimationMixer.ANIMATION_CALLBACK_MODE_METHOD_IMMEDIATE
	view.play_action(MonsterView.Action.BATTLE_ATTACK)
	view.animation_player.advance(0.16)
	assert_eq(events, ["hit:first", "clone:decoy", "sound:131", "hit:second"])


func test_action_sequence_uses_animation_completion_and_can_be_interrupted() -> void:
	var monster := preload("res://tests/unit/monster_definition_fixture/little.monster.gd").new()
	var view := monster.scene.instantiate() as MonsterView
	add_child_autofree(view)
	view.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view.animation_player.callback_mode_method = AnimationMixer.ANIMATION_CALLBACK_MODE_METHOD_IMMEDIATE
	watch_signals(view)
	assert_true(view.play_sequence(monster.attack_clips))
	view.animation_player.advance(0.2)
	assert_eq(view.animation_player.current_animation, "attack_second_hit")
	view.animation_player.advance(0.2)
	assert_signal_emitted(view, "sequence_finished")
	assert_true(view.play_sequence(monster.attack_clips))
	view.play_action(MonsterView.Action.BATTLE_IDLE)
	view.animation_player.advance(0.3)
	assert_eq(view.animation_player.current_animation, "battle_idle")


func test_action_sequence_rejects_missing_or_looping_clips() -> void:
	var view := preload("res://tests/unit/monster_definition_fixture/little.tscn").instantiate() as MonsterView
	add_child_autofree(view)
	var missing: Array[StringName] = [&"missing"]
	assert_false(view.play_sequence(missing))
	assert_push_error("Monster scene is missing animation: missing")
	var looping: Array[StringName] = [&"battle_idle"]
	assert_false(view.play_sequence(looping))
	assert_push_error("Monster action sequence cannot loop: battle_idle")


func test_common_attack_is_selectable_and_uses_the_scene_timeline() -> void:
	var monster := LITTLE.new()
	monster.attack_clips = [&"common_attack/thrust"]
	monster.hit_events["attack"] = {"percent": 100, "all": false, "behind": false}
	var view := monster.scene.instantiate() as MonsterView
	add_child_autofree(view)
	assert_eq(view.animation_configuration_error(true, monster.action_clips(), monster.hit_events, monster.clone_clips), "")
	view.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view.animation_player.callback_mode_method = AnimationMixer.ANIMATION_CALLBACK_MODE_METHOD_IMMEDIATE
	watch_signals(view)
	assert_true(view.play_sequence(monster.attack_clips))
	view.animation_player.advance(0.2)
	assert_eq(view.body.position, Vector2(16, 0))
	assert_signal_emitted_with_parameters(view, "hit_requested", [&"attack"])
	view.play_action(MonsterView.Action.BATTLE_IDLE)
	assert_eq(view.body.position, Vector2.ZERO)
	var jump: Array[StringName] = [&"common_attack/jump"]
	assert_true(view.play_sequence(jump))
	view.animation_player.advance(0.2)
	assert_eq(view.body.position, Vector2(8, -12))
	view.animation_player.advance(0.2)
	assert_eq(view.body.position, Vector2.ZERO)


func test_common_attack_effect_is_reusable_and_interruptible() -> void:
	var view := preload("res://tests/unit/monster_definition_fixture/little.tscn").instantiate() as MonsterView
	add_child_autofree(view)
	view.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var effect: Array[StringName] = [&"common_effect/impact"]
	assert_true(view.play_sequence(effect))
	view.animation_player.advance(0.1)
	assert_true(view.attack_effect.visible)
	assert_eq((view.attack_effect.texture as AtlasTexture).region, Rect2(623, 0, 42, 42))
	view.play_action(MonsterView.Action.BATTLE_IDLE)
	assert_false(view.attack_effect.visible)
	assert_true(view.play_sequence(effect))
	view.animation_player.advance(0.25)
	assert_false(view.attack_effect.visible)
