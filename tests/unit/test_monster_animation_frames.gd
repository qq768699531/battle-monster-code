extends "res://tests/unit/gut_case.gd"

## 导出包里的 ANI 场景是二进制 `.scn`：动画库按 `AnimationPlayer._get_property_list` 的
## `libraries/<库名>` 逐条存，不是文本 `.tscn` 那份 `libraries` 字典。只认字典那一种时，
## 导出后帧数表为空 → `battle.act()` 报「缺少有效动画帧数」→ 战斗卡在行动相位，
## 表现成「点击攻击／技能没有任何动作、AUTO 也无法继续」（编辑器里正常）。
## 这里把真实 ANI 场景按二进制重存一遍，守住两种存法都读得出同一份帧数表。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const MonsterContentView = preload("res://engine/anim/monster_content_view/monster_content_view.gd")
const AniAction = preload("res://engine/anim/ani_action/ani_action.gd")
const IDENTITY := "mon2/m_b_013_1"
const BINARY_PATH := "res://build/ani_frames_test.scn"
const ScenePaths = preload("res://content/resource_catalog/animation_scene_paths.gd")
const Catalog = preload("res://engine/data/monster_content/monster_content_catalog.gd")


func test_invalid_action_reports_without_clearing_current_animation() -> void:
	var view: MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.tscn").instantiate() as MonsterAnimation
	add_child_autofree(view)
	assert_true(view.present(IDENTITY, 0))
	assert_false(view.present(IDENTITY, 9999))
	assert_push_error("Monster scene has no nonempty action 9999: " + IDENTITY)
	assert_eq(view.playback_state().action, 0)
	assert_gt(view.frame_count(0), 0)


func test_animation_paths_and_awakened_fallback() -> void:
	assert_eq(MonsterAnimation.scene_path("obj/f_emoticon"),
		"res://game/field/actors/f_emoticon/f_emoticon.tscn", "别名映射不变")
	assert_true(ResourceLoader.exists(MonsterAnimation.scene_path("face/fc00")),
		"角色肖像场景可加载")
	assert_eq([MonsterAnimation.battle_identity_for(13, true), MonsterAnimation.battle_identity_for(0, true)],
		["mon2/m_b_013_2", "mon2/m_b_000_2"], "转换场景包含觉醒动画库，缺少原始觉醒资源时复用基础动画")
	assert_eq(MonsterAnimation.frame_counts("mon2/m_b_000_2"),
		MonsterAnimation.frame_counts("mon2/m_b_000_1"), "无原始觉醒动画时保留基础帧数")


func test_frame_counts_survive_the_binary_scene_layout() -> void:
	var text: PackedScene = load(MonsterAnimation.scene_path(IDENTITY))
	assert_not_null(text)
	var expected := MonsterAnimation.meta_frames(text, &"frame_count")
	assert_gt(expected.size(), 0, "文本场景读不出帧数表：用例前提不成立")
	# 自检产物落在被忽略的 `build/` 里；新克隆没有这个目录，先建出来。
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	assert_eq(ResourceSaver.save(text, BINARY_PATH), OK, "重存二进制场景失败")
	var binary: PackedScene = load(BINARY_PATH)
	assert_not_null(binary)
	var counts := MonsterAnimation.meta_frames(binary, &"frame_count")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BINARY_PATH))
	assert_eq(counts, expected, "二进制场景（导出包里的存法）必须读出同一份帧数表")
	assert_true(counts.has(AniAction.Clip.IDLE), "待机动作的帧数要在表里")


func test_converted_scene_selects_the_correct_animation_library() -> void:
	var converted: PackedScene = load("res://content/monsters/species/monster_017/monster_017.tscn")
	for pair: Array in [
		["mon1/m_f_017", "res://content/monsters/mon1/m_f_017/m_f_017.tscn"],
		["mon2/m_b_017_1", "res://content/monsters/mon2/m_b_017_1/m_b_017_1.tscn"],
		["mon2/m_b_017_2", "res://content/monsters/mon2/m_b_017_2/m_b_017_2.tscn"],
	]:
		var original: PackedScene = load(pair[1])
		assert_eq(MonsterAnimation.frame_counts_of(converted, pair[0]),
			MonsterAnimation.frame_counts_of(original), pair[0])
		assert_eq(MonsterAnimation.motion_of(converted, pair[0]),
			MonsterAnimation.motion_of(original), pair[0])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	assert_eq(ResourceSaver.save(converted, BINARY_PATH), OK)
	var binary: PackedScene = load(BINARY_PATH)
	assert_eq(MonsterAnimation.frame_counts_of(binary, "mon2/m_b_017_2"),
		MonsterAnimation.frame_counts_of(converted, "mon2/m_b_017_2"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BINARY_PATH))


func test_manifest_content_supplies_the_monster_scene() -> void:
	var content: Resource = preload("res://content/monsters/species/monster_017/monster_017.monster.gd").new()
	content.id = 321
	var catalog := Catalog.new()
	catalog.monsters[321] = content
	var previous: Variant = AssetCatalog._monster_content_catalog
	AssetCatalog._monster_content_catalog = catalog
	var view := preload("res://engine/anim/monster_animation/monster_animation.tscn").instantiate() as MonsterAnimation
	add_child_autofree(view)
	for identity: String in ["mon1/m_f_321", "mon2/m_b_321_1", "mon2/m_b_321_2"]:
		ScenePaths._scene_paths.erase(identity)
		assert_true(view.present(identity, 0), identity)
		assert_gt(view.frame_count(0), 0)
		assert_gt(view.visible_sprites().size(), 1, identity)
		view.set_grayscale(true)
		ScenePaths._scene_paths.erase(identity)
		MonsterAnimation._scene_libraries.erase(identity)
		MonsterAnimation._clip_names.erase(identity)
		MonsterAnimation._frame_counts.erase(identity)
	view.clear()
	AssetCatalog._monster_content_catalog = previous


func test_unlisted_monster_cannot_load_a_legacy_scene() -> void:
	var catalog := Catalog.new()
	var previous: Variant = AssetCatalog._monster_content_catalog
	AssetCatalog._monster_content_catalog = catalog
	var identity := "mon2/m_b_017_1"
	ScenePaths._scene_paths.erase(identity)
	assert_eq(MonsterAnimation.scene_path(identity), "")
	assert_push_error("Animation scene provider returned an invalid path: " + identity)
	AssetCatalog._monster_content_catalog = previous


func test_semantic_monster_clips_work_for_idle_damage_and_follow() -> void:
	var content: Resource = preload("res://tests/unit/monster_definition_fixture/little.monster.gd").new()
	content.id = 1321
	var source := content.scene.instantiate() as MonsterContentView
	add_child_autofree(source)
	var field_library := AnimationLibrary.new()
	field_library.add_animation(&"walk", source.animation_player.get_animation(&"common_attack/thrust"))
	source.animation_player.add_animation_library(&"field", field_library)
	var scene := PackedScene.new()
	assert_eq(scene.pack(source), OK)
	content.scene = scene
	content.follow_clips["side"] = &"field/walk"
	var catalog := Catalog.new()
	catalog.monsters[1321] = content
	var previous: Variant = AssetCatalog._monster_content_catalog
	AssetCatalog._monster_content_catalog = catalog
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	assert_eq(ResourceSaver.save(content.scene, BINARY_PATH), OK)
	var binary: PackedScene = load(BINARY_PATH)
	assert_eq(MonsterAnimation.frame_counts_of(binary, "mon1/m_f_1321").size(), 3,
		"导出的二进制场景保留语义野外动作")
	content.scene = binary
	var view := preload("res://engine/anim/monster_animation/monster_animation.tscn").instantiate() as MonsterAnimation
	add_child_autofree(view)
	for identity: String in ["mon1/m_f_1321", "mon2/m_b_1321_1", "mon2/m_b_1321_2"]:
		ScenePaths._scene_paths.erase(identity)
		var actions: Array = [0, 1]
		if identity.begins_with("mon1/"):
			actions = [0, 1, 2]
		for action: int in actions:
			assert_true(view.present(identity, action), identity)
			assert_gt(view.frame_count(action), 0)
			assert_gt(view.bounds().size.x, 0.0, "语义片段没有预计算边界时使用当前精灵图层")
		if identity == "mon1/m_f_1321":
			assert_gt(view.frame_count(2), view.frame_count(0), "方向片段支持共享动画库")
		if identity == "mon2/m_b_1321_1":
			var hits: Array[StringName] = []
			var clones: Array[StringName] = []
			var sounds: Array[int] = []
			var finished: Array[bool] = []
			view.hit_requested.connect(func(hit_id: StringName): hits.append(hit_id))
			view.clone_requested.connect(func(clone_id: StringName): clones.append(clone_id))
			view.sound_requested.connect(func(sound_id: int): sounds.append(sound_id))
			view.sequence_finished.connect(func(): finished.append(true))
			view.set_manual(true)
			assert_true(view.play_content_sequence(content.attack_clips))
			view.advance(0.19)
			await get_tree().process_frame
			assert_eq(hits, [&"first", &"second"])
			assert_eq(clones, [&"decoy"])
			assert_eq(sounds, [131])
			view.advance(0.02)
			view.advance(0.21)
			assert_eq(finished, [true], "所有片段播完后只结束一次")
		if identity == "mon2/m_b_1321_2":
			var finished: Array[bool] = []
			view.sequence_finished.connect(func(): finished.append(true))
			view.set_manual(true)
			assert_true(view.play_content_sequence(content.awakened_attack_clips))
			view.advance(0.21)
			assert_eq(finished, [true], "觉醒形态使用独立动作序列")
			assert_false(view.play_content_sequence([&"missing"]))
			assert_push_error("Monster scene is missing animation: missing")
		view.clear()
		ScenePaths._scene_paths.erase(identity)
		MonsterAnimation._scene_libraries.erase(identity)
		MonsterAnimation._clip_names.erase(identity)
		MonsterAnimation._frame_counts.erase(identity)
	AssetCatalog._monster_content_catalog = previous
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BINARY_PATH))


func test_special_scenes_do_not_collide_with_manifest_species() -> void:
	var content: Resource = preload("res://content/monsters/species/monster_017/monster_017.monster.gd").new()
	var catalog := Catalog.new()
	var previous: Variant = AssetCatalog._monster_content_catalog
	AssetCatalog._monster_content_catalog = catalog
	for species: int in [998, 999, 1001]:
		content.id = species
		catalog.monsters[species] = content
		var identity := "mon2/m_b_%03d_1" % species
		var awakened_identity := "mon2/m_b_%03d_2" % species
		ScenePaths._scene_paths.erase(identity)
		ScenePaths._scene_paths.erase(awakened_identity)
		assert_eq(MonsterAnimation.scene_path(identity), content.scene.resource_path)
		assert_eq(MonsterAnimation.battle_identity_for(species, false), identity)
		assert_eq(MonsterAnimation.battle_identity_for(species, true), awakened_identity)
		ScenePaths._scene_paths.erase(identity)
		ScenePaths._scene_paths.erase(awakened_identity)
	assert_eq(MonsterAnimation.scene_path("special/monster_transform"),
		"res://content/monsters/mon2/m_b_998_1/m_b_998_1.tscn")
	assert_eq(MonsterAnimation.scene_path("special/battle_grave"),
		"res://content/monsters/mon2/m_b_999_1/m_b_999_1.tscn")
	AssetCatalog._monster_content_catalog = previous
