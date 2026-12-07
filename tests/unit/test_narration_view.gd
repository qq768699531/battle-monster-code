extends "res://tests/unit/gut_case.gd"

const NARRATION = preload("res://game/field/dialogue/narration_view/narration_view.tscn")
const FIELD = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")


class TrackingStory extends Story:
	func advance(_delta: float) -> void:
		pass

	func event_step() -> Dictionary:
		return {}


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
	assert_true(field.story_error_dialog.visible, "错误使用公共确认框显示")
	assert_true(field.story_error_dialog.body_text().contains("原叙事字幕无法显示："))
	assert_true(field.story_error_dialog.body_text().contains("返回标题后请读取存档"))
	assert_eq(int(story._pending.id), effect_id, "失败没有放行剧情等待")
	field.advance(1.0)
	assert_eq(int(story._pending.id), effect_id, "失败状态不继续推进")
	var exits := []
	field.title_requested.connect(func() -> void: exits.append(true))
	field.story_error_dialog.window.advance_transition(1.0)
	var cancel := InputEventKey.new()
	cancel.physical_keycode = KEY_ESCAPE
	cancel.pressed = true
	field.handle_key(cancel)
	assert_true(exits.is_empty(), "错误确认框不能用返回键关闭")
	var confirm := InputEventKey.new()
	confirm.physical_keycode = KEY_ENTER
	confirm.pressed = true
	field.handle_key(confirm)
	assert_true(exits.is_empty(), "关窗动画结束前不离开")
	field.story_error_dialog.window.advance_transition(1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(exits.size(), 1, "确认并关窗后返回标题")


func test_story_error_touch_confirmation_returns_to_title() -> void:
	var field: Node = FIELD.instantiate()
	add_child_autofree(field)
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field._stop_story_on_error("测试错误")
	assert_push_error("测试错误")
	var exits := []
	field.title_requested.connect(func() -> void: exits.append(true))
	field.story_error_dialog.window.advance_transition(1.0)
	field._on_touch_key_pressed(TouchCode.Key.OK)
	field.story_error_dialog.window.advance_transition(1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(exits.size(), 1, "触控确认也返回标题")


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


func test_event_objects_update_table_without_rebuilding_current_map() -> void:
	var field: Node = FIELD.instantiate()
	add_child_autofree(field)
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.progress.mapId = 9
	field.story.map = AssetCatalog.load_map(9)
	field._actors.configure(AssetCatalog)
	assert_true(field._actors.set_map_objects(field.story.map.info))
	var original: Node = field._actors._map_object_at(Vector2i(23, 12)).group
	assert_true(field.story._instructions._op_event_objects([8, 1317, 161, 1, 0]))
	assert_true(field.story._instructions._op_event_objects([9, 1317, 161, 0, 0]))
	field._drain_effects()
	assert_false(field._story_error)
	assert_same(field._actors._map_object_at(Vector2i(23, 12)).group, original,
		"事件表更新不重建当前地图物件")
	assert_eq(field._actors.object_action_at(Vector2i(13, 17)), -1, "事件表更新不立即创建物件")
	assert_true(field._actors.set_map_objects(field.story.map.info, field.story.event_map_objects()))
	assert_eq(field._actors.object_action_at(Vector2i(13, 17)), 161, "下次载图读取事件物件表")


func test_replaced_story_move_takes_effect_before_field_motion() -> void:
	var field: Node = FIELD.instantiate()
	add_child_autofree(field)
	var story := TrackingStory.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story = story
	story.map = {"info": {"monster_spawns": [], "npc_bindings": []}}
	var actor: Dictionary = story.progress.actors[0].duplicate(true)
	actor.id = 2
	actor.x = 8.9
	story.progress.actors.append(actor)
	story._instructions._op_move_actor([2, 908, 0])
	field._drain_effects()
	story._instructions._op_move_actor([2, 809, 0])
	field.advance(0.05)
	assert_false(field._story_error)
	assert_true(actor.x < 8.9 and actor.y > 8.0, "新目标先替换旧目标，再推进角色")
	assert_eq(story._motions.size(), 1, "新移动仍在进行")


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
