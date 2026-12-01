extends "res://tests/unit/gut_case.gd"

## 战斗精灵的逐帧位移契约：每个能进战斗的 ANI 场景都带 `BattleMotion:position` 轨道
## （转换器从原生 `Battle_Monster_procPosition` 的帧附加字节烤入），值 `Vector4(x, y, mode, dash)`。
##
## 这条测试是「一帧站在哪」从动作表搬进场景动画后的守门人：
## 新增/重导精灵时若漏了轨道，`battle_action` 只能原地不动（运行时会 push_error）。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const AniAction = preload("res://engine/anim/ani_action/ani_action.gd")
## 原生 `Battle_Monster_procPosition` 的 a4：code 0／1／2 → 160／17／0。
const TARGET_DISTANCES := [0.0, 17.0, 160.0]
const SAMPLES := ["mon2/m_b_000_1", "mon2/m_b_049_1", "mon2/m_b_062_1", "mon2/m_b_086_1"]


func test_battle_scenes_carry_motion_tracks() -> void:
	for identity in SAMPLES:
		var packed: PackedScene = load(MonsterAnimation.scene_path(identity))
		assert_not_null(packed, identity)
		var motion := MonsterAnimation.motion_of(packed)
		assert_false(motion.is_empty(), "%s 没有 BattleMotion 轨道" % identity)
		for action in [AniAction.Clip.ATTACK, AniAction.Clip.SKILL]:
			var frames: Array = motion.get(action, [])
			assert_gt(frames.size(), 0, "%s 的动作 %d 没有逐帧位移" % [identity, action])
			for frame in frames.size():
				var value: Vector4 = frames[frame]
				assert_true([0.0, 1.0].has(value.z), "%s a%d f%d mode 只能是 0/1"
					% [identity, action, frame])
				if value.z == 1.0:
					assert_true(TARGET_DISTANCES.has(value.x), "%s a%d f%d 的 a4 只可能是 0/17/160"
						% [identity, action, frame])
				assert_true(is_finite(value.w), "%s a%d f%d dash 必须是有限数"
					% [identity, action, frame])


## 导出包里场景是二进制 `.scn`：轨道必须原样活下来（动画库与轨道都在 Animation 资源里）。
## 这里用「重存成二进制再读」代替真导出（导出器的整包打包在部分环境跑不完）。
func test_motion_survives_the_binary_scene_layout() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	const BINARY_PATH := "res://build/motion_roundtrip.scn"
	var identity: String = SAMPLES[1]
	var text: PackedScene = load(MonsterAnimation.scene_path(identity))
	var expected := MonsterAnimation.motion_of(text)
	assert_gt(expected.size(), 0, "文本场景没有轨道：用例前提不成立")
	assert_eq(ResourceSaver.save(text, BINARY_PATH), OK, "重存二进制场景失败")
	var binary: PackedScene = load(BINARY_PATH)
	assert_not_null(binary)
	var counts := MonsterAnimation.motion_of(binary)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BINARY_PATH))
	assert_eq(counts, expected, "二进制场景（导出包里的存法）必须读出同一份轨道")


## 冲刺不进轨道，而是片段元数据：原生按**动作内绝对帧号**累计，重播段（绿海龟技能第二段
## 4 帧 × 4 遍）若逐帧烤进轨道，每遍回卷都会把位移弹回起点（表现为来回滚动）。
func test_dash_lives_in_clip_metadata_not_in_tracks() -> void:
	var identity := "mon2/m_b_000_1"
	var packed: PackedScene = load(MonsterAnimation.scene_path(identity))
	assert_not_null(packed)
	var dashes := MonsterAnimation.dash_of(packed)
	assert_true(dashes.has(AniAction.Clip.CLONE_B),
		"绿海龟技能第二段（动作 6）应该带 metadata/battle_dash")
	assert_eq(dashes[AniAction.Clip.CLONE_B], Vector2i(16, 1), "dash 与 k 要来自分段表")
	# 轨道本身不得再带冲刺：所有值都只有定位（w 恒为 0）。
	var motion := MonsterAnimation.motion_of(packed)
	for action: Variant in motion:
		for value: Variant in motion[action]:
			assert_eq((value as Vector4).w, 0.0, "轨道里的 w 只能是 0（冲刺走元数据）")


## 贴身（mode 1）不是所有动作都有，但至少有物种用它——否则说明烤制规则被改坏了。
func test_some_action_targets_the_victim() -> void:
	var found := false
	for identity in SAMPLES:
		var motion := MonsterAnimation.motion_of(
			load(MonsterAnimation.scene_path(identity)) as PackedScene)
		for action: Variant in motion:
			for value: Variant in motion[action]:
				if (value as Vector4).z == 1.0:
					found = true
					break
			if found:
				break
		if found:
			break
	assert_true(found, "没有任何 mode 1（相对受击者）的帧")
