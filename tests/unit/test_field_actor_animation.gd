extends "res://tests/unit/gut_case.gd"

## 野外演员的末帧回调（原生 `ObjLink.callbacks` 的 `next_animation_callback_address`）。
## 只有 2／3／5／6／7／9 号 NPC 注册了专用回调；`Object_procNEXT` 只在结束模式 0
## （CALLBACK_OR_RESTART）时问回调，1（RESTART）重播、2（HOLD_LAST_FRAME）停末帧。
## 剧情动作号是 `100 + p[1]`，所以表里用完整动作号（小丑的 104／113 就是 p[1] = 4／13）。

const FieldActors = preload("res://game/field/runtime/field_actors/field_actors.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")


class Provider extends RefCounted:
	pass


## 表逐条对上反编译（`Field_Npc06_procNext` 的 case 用字符常量：'h'=104、'i'=105、'l'=108、
## 'n'=110、'q'=113、's'=115）。
func test_npc_special_callbacks_match_pseudocode() -> void:
	var expected := {
		2: {105: 106, 110: FieldActors.NEXT_IDLE},
		3: {105: 106, 107: FieldActors.NEXT_IDLE},
		5: {104: 105, 106: 107},
		6: {104: FieldActors.NEXT_IDLE, 105: 106, 108: 109, 110: 111,
			113: FieldActors.NEXT_IDLE, 115: FieldActors.NEXT_REMOVE},
		7: {104: 104, 105: FieldActors.NEXT_HOLD},
		9: {104: FieldActors.NEXT_IDLE, 105: FieldActors.NEXT_IDLE, 106: FieldActors.NEXT_REMOVE},
	}
	for record_id: int in expected:
		for action: int in expected[record_id]:
			assert_eq(FieldActors.npc_next_action(record_id, action), int(expected[record_id][action]),
				"NPC %d 的动作 %d 末帧回调" % [record_id, action])


## 没有专用回调的动作（含所有「下一段」之后的动作）按通用 `Field_Npc_procNext` 重播。
func test_unregistered_actions_fall_back_to_repeat() -> void:
	assert_eq(FieldActors.npc_next_action(6, 106), 0, "106 是 105 的下一段，自身没有回调")
	assert_eq(FieldActors.npc_next_action(6, 111), 0, "111 是 110 的下一段")
	assert_eq(FieldActors.npc_next_action(6, 112), 0, "112 没有专用回调")
	assert_eq(FieldActors.npc_next_action(4, 104), 0, "4 号 NPC 没有专用回调")
	assert_eq(FieldActors.npc_next_action(0, 104), 0, "主角没有 NPC 回调")


## 该不该循环：小丑的 104／113 回待机、105／110 接下一段，都必须「只播一遍」；
## 其余剧情动作（106／111／112）与 RESTART（1）都循环，HOLD（2）停末帧。
func test_one_shot_actions_do_not_repeat() -> void:
	for action: int in [104, 105, 108, 110, 113]:
		var next := FieldActors.npc_next_action(6, action)
		assert_true(not FieldActors.animation_repeats(next, Story.AnimationEndMode.CALLBACK_OR_RESTART),
			"小丑动作 %d 播一遍就交给回调" % action)
	for action: int in [106, 111, 112]:
		assert_true(FieldActors.animation_repeats(
			FieldActors.npc_next_action(6, action), Story.AnimationEndMode.CALLBACK_OR_RESTART),
			"小丑动作 %d 没有回调，按通用规则重播" % action)
	assert_true(FieldActors.animation_repeats(0, Story.AnimationEndMode.RESTART),
		"RESTART 模式不查回调，直接重播")
	assert_true(not FieldActors.animation_repeats(0, Story.AnimationEndMode.HOLD_LAST_FRAME),
		"HOLD_LAST_FRAME 停末帧")



## 演员场景的帧距必须等于原生主循环帧距（50 ms/帧 = 20 fps）：采集命中帧、受击反应都按
## `metadata/frame_index` 判定，帧距一变命中时机就偏。场景由解包仓库的
## `tools\export_monster_animations.py --group actors` 生成。
func test_actor_scenes_use_native_frame_spacing() -> void:
	for path: String in ["res://content/actors/hero/h_f_01/h_f_01.tscn",
			"res://content/actors/npc/n_f_06/n_f_06.tscn",
			"res://game/field/map/map_actor/obj_f_01/obj_f_01.tscn"]:
		var scene: Node = (load(path) as PackedScene).instantiate()
		var player: AnimationPlayer = scene.get_node("AnimationPlayer")
		var count := 0
		var worst := 0.0
		for clip: StringName in player.get_animation_list():
			if not String(clip).begins_with("action_"):
				continue
			count += 1
			worst = maxf(worst, absf(player.get_animation(clip).step - 0.05))
		assert_true(count > 0 and worst < 1e-4,
			"%s 的 %d 个动作片段都是 0.05 秒一帧（最大偏差 %.7f）" % [path, count, worst])
		scene.free()

## 移除回调走 `Object_objRemove`：只删该 id，删不到返回 false（不伪造对象）。
func test_remove_actor_removes_only_that_actor() -> void:
	var story = Story.new(Provider.new(), Story.initial_progress(0), StoryBattle)
	story.progress["actors"].append({"id": 6})
	assert_true(story.remove_actor(6), "6 号在场，可以移除")
	assert_eq(story.progress["actors"].size(), 1, "只少 6 号")
	assert_eq(int(story.progress["actors"][0]["id"]), 0, "主角还在")
	assert_true(not story.remove_actor(6), "已经不在场，空操作")
