extends "res://tests/unit/gut_case.gd"

const ResourceCatalog = preload("res://engine/data/resource_catalog/resource_catalog.gd")
const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const MenuProgressChange = preload("res://game/menu/screen/menu_progress_change/menu_progress_change.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const QuestGoals = preload("res://game/field/quests/quest_rules/quest_goals.gd")
const QuestLog = preload("res://game/field/quests/quest_rules/quest_log.gd")


func test_bag_counts_use_full_species_ids() -> void:
	var progress := {
		"monsters": [{"nativeArguments": [1, 1, 0, -1, 0]},
			{"nativeArguments": [1001, 1, 0, -1, 0]},
			{"nativeArguments": [1001, 1, 0, -1, 0]}],
		"partyOrder": [2],
	}
	assert_eq(QuestGoals.bag_monster_count(progress, 1), 1)
	assert_eq(QuestGoals.bag_monster_count(progress, 1001), 1)


func test_monster_quest_accepts_full_species_id() -> void:
	var quest := QuestLog.empty_dict()
	quest.slots[1] = {"marker": QuestLog.CONTEXT_NPC, "npc": 1, "quest": 1,
		"goal_kind": QuestTable.GOAL_MONSTER, "goal_target": 100001, "goal_count": 1,
		"progress": 0}
	assert_true(QuestLog.validate(quest))
	quest.slots[1].goal_kind = QuestTable.GOAL_MATERIAL
	assert_false(QuestLog.validate(quest))


class FixtureQuestSetProvider:
	extends RefCounted

	static func load_table() -> QuestTable:
		var table := QuestTable.new()
		table.entries.append({"id": 123})
		return table

	static func build_text(prefix: String) -> TextTables:
		var table := TextTables.new()
		table.payloads = {"qst/custom": {"format": "qst", "prefix": prefix}}
		return table


func test_menu_quest_abandon_commits_live_state_and_allows_npc_reaccept() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var table: QuestTable = AssetCatalog.load_quest_table()
	for context in [QuestLog.CONTEXT_GUILD, QuestLog.CONTEXT_NPC]:
		var story := Story.new(null, Story.initial_progress(0, 2), StoryBattle)
		story.progress["guildCode"] = 97
		story.quest_log().accept(table, 0, context)
		var menu: Control = MenuScene.instantiate()
		add_child_autofree(menu)
		menu.bind(story.progress.duplicate(true), catalog, AssetCatalog.load_text("evt/evtlist.fxt"))
		menu.progress_changed.connect(func(proposed: Dictionary) -> void:
			var candidate: Variant = MenuProgressChange.new(story.progress, catalog).evaluate(
				proposed, menu.take_progress_operation())
			assert_not_null(candidate, "放弃操作必须通过活状态重放")
			story.progress = candidate
		)
		assert_true(menu._pages.quest.discard_quest(0))
		var log: QuestLog = story.quest_log()
		assert_eq([log.is_active(0), log.is_completed(0),
			log.status(table, 46, {"guild_code": 97, "event_id": 2}, story.progress)],
			[false, false, 2], "放弃后 NPC 重新显示可接取，而不是仍在进行中")
		assert_true(log.accept(table, 0, context), "公会与普通任务都能重新接取")
		story.dispose()


func test_quest_abandon_replay_only_removes_selected_slot() -> void:
	var live := Story.initial_progress(0, 2)
	live["quests"] = QuestLog.empty_dict()
	var table: QuestTable = AssetCatalog.load_quest_table()
	var log := QuestLog.new(live.quests)
	log.accept(table, 0)
	log.accept(table, 42)
	var before: Dictionary = live.duplicate(true)
	var operation := {"kind": "quest-discard", "quest_id": 0}
	var proposed: Dictionary = MenuModel.replay_operation(live, null, operation).progress
	var change := MenuProgressChange.new(live, null)
	assert_eq(change.evaluate(proposed, operation), proposed, "放弃可通过菜单对账")
	var remaining := QuestLog.new(proposed.quests)
	assert_eq([live, remaining.active_for(29), remaining.slot_of(42), remaining.completed()],
		[before, 42, QuestLog.SLOT_FIRST_NORMAL, []],
		"不修改活副本或完成记录，其他任务按原规则压实")
	proposed.quests.completed.append(0)
	assert_null(change.evaluate(proposed, operation), "放弃不能夹带任务完成或奖励变更")


func test_rejected_quest_abandon_keeps_the_task() -> void:
	var live := Story.initial_progress(0, 2)
	live["quests"] = QuestLog.empty_dict()
	QuestLog.new(live.quests).accept(AssetCatalog.load_quest_table(), 0)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	menu.bind(live.duplicate(true), catalog, AssetCatalog.load_text("evt/evtlist.fxt"))
	menu.progress_changed.connect(func(_proposed: Dictionary) -> void:
		menu.take_progress_operation()
		menu.bind(live.duplicate(true), catalog, AssetCatalog.load_text("evt/evtlist.fxt"))
		menu.reject_progress_change()
	)
	assert_false(menu._pages.quest.discard_quest(0), "宿主拒绝时不能报告放弃成功")
	assert_true(QuestLog.new(menu.story_progress.quests).is_active(0), "拒绝后菜单恢复原任务")
	assert_true(QuestLog.new(live.quests).is_active(0), "拒绝后活状态仍持有原任务")


func test_legacy_suite() -> void:
	var table := AssetCatalog.load_quest_table() as QuestTable
	assert_not_null(table, "资源目录提供任务表资源")
	if table == null:
		return
	assert_eq(table.size(), 55, "任务内容完整合并")
	# 任务 43（NPC 30）的两个前置都是「必须已完成」，分别指向任务 39／40（`Qst_stdCHECK` 的
	# `v11[6] == 2` 分支），另要求累计进度 5。
	var record := table.record(43)
	assert_eq([record.get("prereq_kind"), record.get("prereq_quest"),
		record.get("prereq2_kind"), record.get("prereq2_quest"), record.get("goal_count")],
		[2, 39, 2, 40, 5], "任务 43 的前置与目标数量")
	# 越界返回空表，并按外部边界集中校验的要求报错。
	var missing := table.record(9999)
	assert_push_error("不在表内")
	assert_eq(missing, {}, "越界任务号返回空表")


func test_status_counts_current_bag_for_collection_quests() -> void:
	var table: QuestTable = AssetCatalog.load_quest_table()
	var log := QuestLog.new()
	assert_true(log.accept(table, 0))
	assert_true(log.accept(table, 42))
	var progress := {"monsters": [{"nativeArguments": [89, 1, 0, -1, 0]}],
		"partyOrder": [], "inventory": {"3004": 5}}
	assert_eq([log.status(table, 46, {}, progress), log.status(table, 29, {}, progress)],
		[4, 4], "精灵和素材达标时可交任务")
	progress.partyOrder = [0]
	progress.inventory["3004"] = 4
	assert_eq([log.status(table, 46, {}, progress), log.status(table, 29, {}, progress)],
		[3, 3], "上阵精灵不计入背包，材料不足时仍未达标")


func test_quest_content_text_sources() -> void:
	var quest_list: Variant = AssetCatalog.load_text("qst/qstlist.fxt")
	var event_list: Variant = AssetCatalog.load_text("evt/evtlist.fxt")
	var quest_dialogue: Variant = AssetCatalog.load_text("qst/qst0038.cht")
	var event_dialogue: Variant = AssetCatalog.load_text("evt/evt0000.cht")
	assert_true(quest_list is Dictionary and event_list is Dictionary and
		quest_dialogue is Dictionary and event_dialogue is Dictionary, "任务及事件文本来源可加载")
	if not (quest_list is Dictionary and event_list is Dictionary and
		quest_dialogue is Dictionary and event_dialogue is Dictionary):
		return
	assert_eq([quest_list.records.size(), int(quest_list.records[54].index),
		event_list.records.size(), int(event_list.records[61].index)],
		[55, 54, 62, 61], "任务及事件文本按编号完整合并")
	assert_true(not quest_dialogue.groups.is_empty() and not event_dialogue.groups.is_empty(),
		"任务对话与事件旁白仍可读取")


func test_quest_set_provider_can_be_replaced() -> void:
	var catalog := ResourceCatalog.new()
	catalog.quest_set_provider = FixtureQuestSetProvider
	catalog.generated_text_prefixes = ["qst"]
	catalog.text_adapter = AssetCatalog.text_adapter
	var table := catalog.load_quest_table() as QuestTable
	assert_not_null(table, "资源目录接受通用 Resource 任务表")
	assert_eq(table.size(), 1, "资源目录使用注入的任务表提供者")
	assert_eq(catalog.load_text("qst/custom"), {"format": "qst", "prefix": "qst"},
		"同一内容提供者继续提供任务文本切片")
	catalog.free()


func test_missing_quest_table_provider_is_reported() -> void:
	var catalog := ResourceCatalog.new()
	assert_null(catalog.load_quest_table(), "缺少提供者时不返回伪造任务表")
	assert_push_error("Quest set provider must implement load_table()")
	catalog.free()
