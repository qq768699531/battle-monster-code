extends "res://tests/unit/gut_case.gd"

## 原生手写精灵的战斗契约：
## - 动画用 `AnimationPlayer`＋分层 `Sprite2D`，片段名 `action_NNN_…`，**20 fps**；
## - 片段 `length` 写成「帧数 × 0.05」（最后一帧之后留满一格），不必加任何元数据；
## - 「一帧站在哪」写成 `BattleMotion` 节点的 `position` 轨道（值 = 相对自己编队槽的屏幕偏移）。
## 这里用一份在内存里搭出来的最小场景守住这三条：帧数按长度推、走位按帧离散采样。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const AniAction = preload("res://engine/anim/ani_action/ani_action.gd")
const BINARY_PATH := "res://build/native_sprite_contract.tscn"
const FRAMES := 8
const STEP := FramePacing.NATIVE_FRAME_SECONDS


func _make_scene() -> PackedScene:
	var scene := Node2D.new()
	scene.name = "NativeMonster"
	var sprite := Sprite2D.new()
	sprite.name = "Body"
	scene.add_child(sprite)
	sprite.owner = scene
	var motion := Node2D.new()
	motion.name = "BattleMotion"
	scene.add_child(motion)
	motion.owner = scene
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	scene.add_child(player)
	player.owner = scene
	var library := AnimationLibrary.new()
	var clip := Animation.new()
	clip.resource_name = "attack"
	clip.length = FRAMES * STEP
	var track := clip.add_track(Animation.TYPE_VALUE)
	clip.track_set_path(track, NodePath("BattleMotion:position"))
	# 每帧往目标方向走 10 px，最后一帧再退回 0（离散保持，帧号即键位）。
	for frame in FRAMES:
		var x := 0.0
		if frame != FRAMES - 1:
			x = float(frame) * 10.0
		clip.track_insert_key(track, frame * STEP, Vector2(x, 0.0))
	clip.track_set_interpolation_type(track, Animation.INTERPOLATION_NEAREST)
	library.add_animation(StringName("action_%03d_attack" % AniAction.Clip.ATTACK), clip)
	player.add_animation_library(&"", library)
	var packed := PackedScene.new()
	packed.pack(scene)
	scene.free()
	return packed


func test_native_clip_frames_come_from_length() -> void:
	var packed := _make_scene()
	var counts := MonsterAnimation.frame_counts_of(packed)
	assert_eq(counts.get(AniAction.Clip.ATTACK, 0), FRAMES,
		"没有元数据时帧数要按 length / 0.05 推出来")


func test_native_motion_track_is_sampled_per_frame() -> void:
	var packed := _make_scene()
	var motion: Dictionary = MonsterAnimation.motion_of(packed)
	assert_true(motion.has(AniAction.Clip.ATTACK), "认不出 BattleMotion 轨道")
	var frames: Array = motion[AniAction.Clip.ATTACK]
	assert_eq(frames.size(), FRAMES, "走位要按帧采样")
	assert_eq(frames[0], Vector4(0, 0, 0, 0))
	assert_eq(frames[3], Vector4(30, 0, 0, 0), "第 3 帧走到 +30")
	assert_eq(frames[FRAMES - 1], Vector4(0, 0, 0, 0), "最后一帧收回槽位")


func test_ani_scene_keeps_its_metadata_path() -> void:
	# 老 ANI 场景：帧数仍取元数据（重导后与 `length / 0.05` 一致），且重导后也带 `BattleMotion` 走位。
	var path := MonsterAnimation.scene_path("mon2/m_b_013_1")
	var packed: PackedScene = load(path)
	assert_true(MonsterAnimation.frame_counts_of(packed).has(AniAction.Clip.IDLE),
		"老场景的待机帧数要还在")
	assert_true(MonsterAnimation.motion_of(packed).has(AniAction.Clip.ATTACK),
		"重导后的老场景应当带 BattleMotion 走位")


func test_native_scene_survives_saving_as_tscn() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	assert_eq(ResourceSaver.save(_make_scene(), BINARY_PATH), OK)
	var saved: PackedScene = load(BINARY_PATH)
	assert_not_null(saved)
	var counts := MonsterAnimation.frame_counts_of(saved)
	var motion := MonsterAnimation.motion_of(saved)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BINARY_PATH))
	assert_eq(counts.get(AniAction.Clip.ATTACK, 0), FRAMES, "存盘后帧数要一样")
	assert_eq((motion.get(AniAction.Clip.ATTACK, []) as Array).size(), FRAMES, "存盘后走位要一样")
