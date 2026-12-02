extends "res://tests/unit/gut_case.gd"

## 导出包里的 ANI 场景是二进制 `.scn`：动画库按 `AnimationPlayer._get_property_list` 的
## `libraries/<库名>` 逐条存，不是文本 `.tscn` 那份 `libraries` 字典。只认字典那一种时，
## 导出后帧数表为空 → `battle.act()` 报「缺少有效动画帧数」→ 战斗卡在行动相位，
## 表现成「点击攻击／技能没有任何动作、AUTO 也无法继续」（编辑器里正常）。
## 这里把真实 ANI 场景按二进制重存一遍，守住两种存法都读得出同一份帧数表。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const AniAction = preload("res://engine/anim/ani_action/ani_action.gd")
const IDENTITY := "mon2/m_b_013_1"
const BINARY_PATH := "res://build/ani_frames_test.scn"


func test_animation_paths_and_awakened_fallback() -> void:
	assert_eq(MonsterAnimation.scene_path("obj/f_emoticon"),
		"res://game/field/actors/f_emoticon/f_emoticon.tscn", "别名映射不变")
	assert_true(ResourceLoader.exists(MonsterAnimation.scene_path("face/fc00")),
		"角色肖像场景可加载")
	assert_eq([MonsterAnimation.battle_identity(1013), MonsterAnimation.battle_identity(1000)],
		["mon2/m_b_013_2", "mon2/m_b_000_1"], "觉醒场景存在时使用，否则回退基础形态")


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
