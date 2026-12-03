extends "res://tests/unit/gut_case.gd"

const NARRATION = preload("res://game/field/dialogue/narration_view/narration_view.tscn")
const FIELD = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const FieldAction = preload("res://game/field/runtime/field_action/field_action.gd")


class TrackingStory extends Story:
	var advance_count := 0

	func advance(_delta: float) -> void:
		advance_count += 1


func test_failed_narration_stops_story_and_offers_title() -> void:
	var field: Node = FIELD.instantiate()
	add_child_autofree(field)
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	var story: RefCounted = field.story
	var effect_id: int = story._emit("narration", {"records": [], "placement": 1})
	story._events._gate("narration", effect_id)
	field._drain_effects()
	assert_push_error("原叙事字幕无法显示：")
	assert_true(field._story_error)
	assert_eq(int(story._pending.id), effect_id, "失败没有放行剧情等待")
	field.advance(1.0)
	assert_eq(int(story._pending.id), effect_id, "失败状态不继续推进")
	var exits := []
	field.title_requested.connect(func() -> void: exits.append(true))
	field.get_node("StoryError").confirmed.emit()
	assert_eq(exits.size(), 1, "确认错误后返回标题")


func test_failed_starter_page_keeps_story_gate_closed() -> void:
	var field: Node = FIELD.instantiate()
	add_child_autofree(field)
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	var story: RefCounted = field.story
	var effect_id: int = story._emit("mastery-select", {
		"species": [], "stage": Story.MasteryStage.STARTER})
	story._events._gate("mastery", effect_id)
	field._drain_effects()
	assert_push_error("原初始精灵页无法显示：")
	assert_true(field._story_error)
	assert_eq(int(story._pending.id), effect_id)
	field.submit_mastery()
	assert_eq(int(story._pending.id), effect_id, "页面失败后确认不能放行事件")


func test_failed_map_render_stops_following_effects() -> void:
	var field: Node = FIELD.instantiate()
	add_child_autofree(field)
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	var story: RefCounted = field.story
	story._emit("map", {"mapId": 1, "map": {"id": 1}})
	story._emit("music", {"track": 7})
	var music := []
	field.music_requested.connect(func(track: int) -> void: music.append(track))
	field._drain_effects()
	assert_push_error("地图无法显示：")
	assert_true(field._story_error)
	assert_true(music.is_empty(), "加载失败后不执行队列中的后续效果")
	field._refresh()


func test_failed_effect_stops_current_field_frame() -> void:
	var field: Node = FIELD.instantiate()
	add_child_autofree(field)
	var story := TrackingStory.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story = story
	story._emit("map", {"mapId": 1, "map": {"id": 1}})
	field.advance(0.01)
	assert_push_error("地图无法显示：")
	assert_true(field._story_error)
	assert_eq(story.advance_count, 0, "效果失败后同一帧不能继续推进剧情")


func test_failed_movement_completion_stops_story() -> void:
	var field: Node = FIELD.instantiate()
	add_child_autofree(field)
	var story := TrackingStory.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story = story
	story.map = {"info": {"monster_spawns": [], "npc_bindings": []}}
	var actor: Dictionary = story.progress.actors[0].duplicate(true)
	actor.id = 1
	actor.action = FieldAction.Hero.SCRIPT_WALK
	story.progress.actors.append(actor)
	field._motions[123] = {"actor": actor, "destination": {"x": actor.x, "y": actor.y},
		"follow": false}
	field.advance(0.01)
	assert_push_error("角色移动到位后未能完成剧情效果。")
	assert_true(field._story_error)
	assert_eq(story.advance_count, 0, "移动交接失败后同一帧不能推进剧情")


func test_failed_dialogue_completion_offers_title() -> void:
	var field: Node = FIELD.instantiate()
	add_child_autofree(field)
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.dialogue = {"id": 123}
	assert_false(field.cancel_dialogue())
	assert_push_error("原生对话退出未能完成对应剧情门")
	assert_true(field._story_error)


## opcode 4 的叙事字幕（`Evt_scrDRAW`）：版式 3 不盖背景、块心在 `height / 3`；1–3 之外的版式号
## 照常走完时间轴；步长取自 Scene 的 `Rhythm/step` 动画长度（原生 1000 ms 一步）；确定键直接结束
## 整条指令而不是快进到最后一页。
func test_legacy_suite() -> void:
	var narration = NARRATION.instantiate()
	add_child_autofree(narration)
	var lines: Control = narration.get_node("Lines")
	assert_true(narration.present([{"text": "第一行"}], 3), "版式 3 有正文就能显示")
	assert_false(narration.get_node("Back").visible, "版式 3 不填背景（`Evt_stdPAINT1` case 3 返回 0）")
	assert_eq(lines.position, Vector2(0, 75),
		"版式 3 块心在 height/3：单行块高 10，首行 y＝80 − 10/2（`Evt_scrDRAW:30-35`）")
	assert_eq((lines.get_node("Line0") as Label).position, Vector2.ZERO, "行内偏移由 Scene 摆好")

	narration.clear()
	assert_true(narration.present([{"text": "兜底版式"}], 4), "1–3 之外的版式号照常接收")
	narration.advance(6.0)
	assert_true(narration.finished(), "兜底版式照常走完放出／保持／淡出后结束")

	assert_true(narration.present([{"text": "字"}], 1), "版式 1 有正文就能显示")
	assert_eq(lines.position, Vector2(0, 115),
		"版式 1 块心在 height/2：单行首行 y＝120 − 10/2（`Evt_scrDRAW:148-151`）")

	assert_true(narration.present([{"text": "字".repeat(40)}], 1), "折行成两行的页能显示")
	var second: Label = lines.get_node("Line1")
	assert_false(second.visible, "第 1 步只放出第一行")
	narration.advance(0.9)
	assert_false(second.visible, "0.9 秒还停在第 1 步（一步＝`Rhythm/step` 的 1 秒）")
	narration.advance(0.2)
	assert_true(second.visible, "过 1 秒进第 2 步，放出第二行（`Evt_scrDRAW:136-140`）")

	assert_true(narration.present([{"text": "第一页"}, {"text": "第二页"}], 1), "多页字幕能显示")
	narration.advance(1.2)
	assert_false(narration.finished(), "还有下一页时自然推进不结束")
	narration.finish()
	assert_true(narration.finished(), "确定键直接结束整条指令")

	# 步长取自 Scene 里 `Rhythm/step` 的动画长度，不读运行中的位置：动画被停掉
	# （`current_animation_length` 归 0）也不会让推进循环空转——旧实现按
	# `length - position` 算步长，动画播完那一刻算出 0，`advance()` 里 `remaining`
	# 永远减不下去，Godot 进程挂住不退出（实测 3 次）。
	assert_true(narration.present([{"text": "字"}], 1), "重新建立一页")
	narration.get_node("Rhythm").stop()
	narration.advance(3.0)
	assert_false(narration.finished(), "动画停止时 advance 照 Scene 的步长走完三步，不空转也不跳步")


## 宿主（野外）把字幕挂在 `Node2D` 下：父节点不是 `Control` 时，全 rect 锚点量到 0×0，
## 根与 `Back` 会一起缩成 0 像素，版式 1／2 的黑／白底就画不出来（只剩文字叠在地图上）。
## 根在 tscn 里必须按 400×240 摆（与 `Lines` 同一套偏移）。
func test_backdrop_fills_the_screen_under_a_node2d_host() -> void:
	var host := Node2D.new()
	add_child_autofree(host)
	var narration = NARRATION.instantiate()
	host.add_child(narration)
	assert_eq(narration.size, Vector2(400, 240), "根按 400×240 摆，不靠会量到 0 的全 rect 锚点")
	assert_true(narration.present([{"text": "字"}], 1), "版式 1 有正文就能显示")
	var back: ColorRect = narration.get_node("Back")
	assert_eq(back.get_global_rect(), Rect2(Vector2.ZERO, Vector2(400, 240)),
		"黑底盖满整屏（宿主父节点是 Node2D）")
	narration.clear()
