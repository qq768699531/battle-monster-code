extends "res://tests/unit/gut_case.gd"

const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const QuestDetail = preload("res://game/field/quests/quest_detail/quest_detail.gd")


class FixtureField extends FieldRuntime:
	var reopened_at := -1

	func _ready() -> void:
		pass

	func _reopen_guild_menu(position: int) -> void:
		reopened_at = position
		_free_guild_pages()


class FakeStack extends Control:
	var messages: Array[String] = []

	func push(_icon: int, text: String) -> void:
		messages.append(text)


class QuestIconActors extends Node2D:
	var refresh_count := 0

	func refresh_emotions() -> void:
		refresh_count += 1


class QuestIconField extends FixtureField:
	var queried: Array[int] = []

	func _quest_icon_code(npc_id: int, _step: Dictionary) -> int:
		queried.append(npc_id)
		if npc_id == 10:
			return 4
		return -1


func test_detail_uses_active_quest_state_and_segments() -> void:
	var story := Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	story.progress["guildCode"] = 97
	var table: QuestTable = AssetCatalog.load_quest_table()
	var detail: QuestDetail = load("res://game/field/quests/quest_detail/quest_detail.tscn").instantiate()
	add_child_autofree(detail)
	assert_true(detail.present(AssetCatalog, table, story.quest_log(), 0, QuestLog.CONTEXT_GUILD))
	assert_eq(detail._page_count, detail.PAGE_COUNT_WITH_ACTION)
	assert_eq(detail.segment(-1), "")
	assert_eq(detail.segment(0), detail.segments[0])
	assert_true(story.quest_log().accept(table, 0, QuestLog.CONTEXT_GUILD))
	assert_true(detail.present(AssetCatalog, table, story.quest_log(), 0, QuestLog.CONTEXT_GUILD))
	assert_eq(detail._page_count, detail.PAGE_COUNT_MAP_ONLY)
	story.dispose()


func test_quest_icons_only_query_present_actors() -> void:
	var field := QuestIconField.new()
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story._step_index_idle = true
	field.story.map = {"info": {"npc_bindings": [
		{"record_index": 10}, {"record_index": 99}, {"record_index": 11},
	]}}
	field.story.progress.actors.append_array([
		{"id": 10, "quest_status": 0}, {"id": 11, "quest_status": 5},
	])
	var actors := QuestIconActors.new()
	field._actors = actors

	field._sync_quest_icons()

	assert_eq(field.queried, [10, 11], "不计算不在场 NPC 的任务状态")
	assert_eq([field.story.progress.actors[1].quest_status,
		field.story.progress.actors[2].quest_status, actors.refresh_count], [4, 5, 1],
		"在场 NPC 正常更新，未知任务状态保持不变")
	field.story.dispose()
	actors.free()
	field.free()


func test_quest_confirmation_blocks_underlying_back_button() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var field := FixtureField.new()
	viewport.add_child(field)
	field._assets = AssetCatalog
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.progress["guildCode"] = 97
	field.guild_npc_id = 46
	assert_true(field._open_guild_quest())
	var detail := field.guild_quest_view as QuestDetail
	detail.window.stop_transition()
	detail._on_page_pressed(detail.PAGE_ACTION)
	detail._on_page_pressed(detail.PAGE_ACTION)
	await get_tree().create_timer(0.3).timeout
	assert_eq(detail._layer, detail.LAYER_CONFIRM, "任务确认框已打开")
	var point: Vector2 = detail.get_node("%BackHit").get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	viewport.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = down
		viewport.push_input(event, true)
	assert_false(detail._closing, "确认框期间，点击框外不能关闭任务详情")
	detail.handle_key("Escape")
	await get_tree().create_timer(0.3).timeout
	detail.handle_key("Escape")
	assert_true(detail._closing, "取消确认后仍可返回")
	field._free_guild_pages()
	field.story.dispose()
	field.story = null


func test_guild_quest_rank_notice_uses_pending_quest_requirement() -> void:
	var previous: Control = MessageStack.active
	var stack := FakeStack.new()
	add_child_autofree(stack)
	MessageStack.active = stack
	var field := FixtureField.new()
	add_child_autofree(field)
	field._assets = AssetCatalog
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.guild_npc_id = 46

	assert_true(field._open_guild_quest())
	assert_eq(stack.messages, [AssetCatalog.text_message(Msg.SOURCE, Msg.Id.GUILD_QUEST_RANK) % 97],
		"第 99 名应显示任务要求的第 97 名，而不是格式占位符")
	assert_eq(field.reopened_at, 1)

	field.story.progress["guildCode"] = 97
	assert_true(field._open_guild_quest())
	assert_not_null(field.guild_quest_view, "达到第 97 名可打开任务")
	assert_eq(stack.messages.size(), 1, "达到要求时不再显示拒绝提示")
	var detail := field.guild_quest_view as QuestDetail
	assert_true(detail.guild_quest_type.visible, "公会任务显示公会类型图标")
	assert_false(detail.side_quest_type.visible)
	assert_eq((detail.guild_quest_type.texture as AtlasTexture).region, Rect2(68, 0, 74, 6))
	assert_true(detail.present(AssetCatalog, field._quest_table_resource(), field.story.quest_log(),
		detail.quest_id, QuestLog.CONTEXT_NPC))
	assert_false(detail.guild_quest_type.visible)
	assert_true(detail.side_quest_type.visible, "支线任务显示支线类型图标")
	assert_eq((detail.side_quest_type.texture as AtlasTexture).region, Rect2(142, 0, 60, 6))
	field._free_guild_pages()

	field.guild_npc_id = -1
	field.story.progress["guildCode"] = 99
	assert_true(field._open_guild_quest())
	assert_eq(stack.messages.back(), AssetCatalog.text_message(Msg.SOURCE, Msg.Id.GUILD_QUEST_NONE))
	field.story.progress["guildCode"] = 1
	assert_true(field._open_guild_quest())
	assert_eq(stack.messages.back(), AssetCatalog.text_message(Msg.SOURCE, Msg.Id.GUILD_QUEST_TOP))
	field.story.dispose()
	field.story = null
	MessageStack.active = previous


func test_guild_quest_world_map_opens_and_returns_with_current_progress() -> void:
	var field := FixtureField.new()
	add_child_autofree(field)
	field._assets = AssetCatalog
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.progress["guildCode"] = 97
	field.story.progress["mapId"] = 10
	field.story.progress["warpEnabled"] = {"10": true}
	field.story.progress["warpPassed"] = {"10": true}
	field.guild_npc_id = 46

	assert_true(field._open_guild_quest())
	var detail := field.guild_quest_view as QuestDetail
	detail.window.stop_transition()
	detail._on_page_pressed(detail.PAGE_MAP)
	assert_true(detail._world_map.visible, "点击世界地图后显示地图")
	assert_false(detail.body.visible, "地图打开时隐藏任务正文")
	assert_eq(detail._world_map._canvas._map_id, 10, "地图使用角色当前位置")
	assert_eq(detail._world_map._canvas._enabled, {"10": true})
	assert_eq(detail._world_map._canvas._passed, {"10": true})
	detail.handle_key("Escape")
	assert_false(detail._world_map.visible, "返回后关闭世界地图")
	assert_true(detail.body.visible, "返回后恢复任务正文")
	field._free_guild_pages()
	field.story.dispose()
	field.story = null
