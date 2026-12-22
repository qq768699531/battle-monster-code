extends "res://tests/unit/gut_case.gd"

const ResourceCatalog = preload("res://engine/data/resource_catalog/resource_catalog.gd")
const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const QuestGoals = preload("res://game/field/quests/quest_rules/quest_goals.gd")
const QuestLog = preload("res://game/field/quests/quest_rules/quest_log.gd")
const FieldQuestDetail = preload("res://game/field/quests/quest_detail/quest_detail.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
const PixelBorder = preload("res://engine/ui/pixel_border/pixel_border.gd")


func _mount_menu() -> Control:
	# 窗口管理器会把遮罩挂在菜单同级，和菜单一起释放。
	var host := Control.new()
	add_child_autofree(host)
	var menu: Control = MenuScene.instantiate()
	host.add_child(menu)
	return menu


func _native_chain() -> QuestTable:
	var table := QuestTable.new()
	for id in [6, 7, 9]:
		table.entries.append({"id": id, "npc": 3 if id == 9 else 2, "repeatable": 0,
			"guild_rank": 0, "event_low": 0, "event_high": 0,
			"prereq_kind": 0, "prereq_quest": 0, "prereq2_kind": 0, "prereq2_quest": 0,
			"goal_kind": 0, "goal_target": 1, "goal_count": 1})
	return table


func test_native_quest_active_precedes_candidate_and_unknown_npc() -> void:
	var table := _native_chain()
	var log := QuestLog.new()
	var context := {"guild_code": 99, "event_id": 0}
	assert_eq(log.offered(table, 2, context), 6)
	assert_true(log.accept(table, 7))
	assert_eq(log.offered(table, 2, context), 7)
	assert_eq(log.offered(table, 4, context), -1)


func test_native_quest_guild_and_event_boundaries() -> void:
	var table := _native_chain()
	var log := QuestLog.new()
	var first: Dictionary = table.entries[0]
	for sample in [[40, 39, 6], [40, 40, 6], [40, 41, -1], [0, 1, 6], [0, 99, 6]]:
		first.guild_rank = sample[0]
		assert_eq(log.offered(table, 2, {"guild_code": sample[1], "event_id": 0}), sample[2])
	first.event_low = 10
	for sample in [[20, 1009, -1], [20, 1010, 6], [20, 1020, 6], [20, 1021, -1],
			[10, 9, -1], [10, 10, 6], [10, 90, 6], [8, 9, -1], [8, 10, 6], [8, 90, 6]]:
		first.event_high = sample[0]
		assert_eq(log.offered(table, 2, {"guild_code": 99, "event_id": sample[1]}), sample[2])


func test_native_quest_second_prerequisite() -> void:
	for kind in [1, 2]:
		var table := _native_chain()
		var log := QuestLog.new()
		var context := {"guild_code": 99, "event_id": 0}
		table.entries[0].prereq2_kind = kind
		table.entries[0].prereq2_quest = 9
		assert_eq(log.offered(table, 2, context), -1)
		assert_true(log.accept(table, 9))
		assert_eq(log.offered(table, 2, context), 6 if kind == 1 else -1)
		assert_true(log.complete(9))
		assert_eq(log.offered(table, 2, context), 6)


## D011。Qst_stdQuest 同时检查两个前置，条件只对各自指向的任务生效。
func test_native_quest_combined_prerequisites() -> void:
	var table := _native_chain()
	table.record(6).merge({"prereq_kind": 1, "prereq_quest": 5,
		"prereq2_kind": 2, "prereq2_quest": 55}, true)
	for id in [5, 55]:
		var record := table.record(9).duplicate()
		record.id = id
		table.entries.append(record)
	var context := {"guild_code": 99, "event_id": 0}
	# 0 未接，1 进行中，2 已完成。任务 9 的完成位不能替代任一前置。
	for first in 3:
		for second in 3:
			var log := QuestLog.new()
			assert_true(log.accept(table, 9))
			assert_true(log.complete(9))
			for pair in [[5, first], [55, second]]:
				if pair[1] > 0:
					assert_true(log.accept(table, pair[0]))
				if pair[1] == 2:
					assert_true(log.complete(pair[0]))
			assert_eq(log.offered(table, 2, context), 6 if first > 0 and second == 2 else -1,
				"前置任务状态 %d、%d" % [first, second])


func test_native_quest_guild_slot_and_completion_bits() -> void:
	var table := _native_chain()
	var log := QuestLog.new()
	assert_true(log.accept(table, 7, 2))
	assert_false(log.accept(table, 9, 2))
	assert_true(log.accept(table, 9, 3))
	assert_eq([log.slot_of(7), log.slot_of(9)], [0, 1])
	for id in [7, 9]:
		assert_true(log.complete(id))
	var loaded := QuestLog.new(log.to_dict().duplicate(true))
	assert_eq([loaded.is_completed(6), loaded.is_completed(7),
		loaded.is_completed(8), loaded.is_completed(9)], [false, true, false, true])


func test_main_quest_title_renders_same_pixels_in_list_and_detail() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var menu: Control = MenuScene.instantiate()
	viewport.add_child(menu)
	var progress := Story.initial_progress(0, 4)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(),
		AssetCatalog.text_message("evt/evtlist.fxt", 0))
	menu.select_tab(MenuModel.Tab.QUEST)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var list_image: Image = viewport.get_texture().get_image()
	menu.press("Enter")
	menu.press("Enter")
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var detail_image: Image = viewport.get_texture().get_image()
	var list_pixels := PackedByteArray()
	var detail_pixels := PackedByteArray()
	var list_ink := 0
	for y in range(54, 60):
		for x in range(98, 172):
			var list_color := list_image.get_pixel(x, y)
			var detail_color := detail_image.get_pixel(x, y)
			var list_is_ink := list_color.g > 0.6 and list_color.g > list_color.r * 1.1
			var detail_is_ink := detail_color.g > 0.6 and detail_color.g > detail_color.r * 1.1
			list_pixels.append(int(list_is_ink))
			detail_pixels.append(int(detail_is_ink))
			if list_is_ink:
				list_ink += 1
	assert_gt(list_ink, 0, "列表标题必须实际绘制")
	assert_true(menu.quest_detail_open, "测试通过菜单实际进入详情")
	assert_eq(list_pixels, detail_pixels, "主线标题像素在列表和详情中保持原尺寸")


func test_quest_windows_reuse_pixel_border_without_changing_navigation() -> void:
	var menu := _mount_menu()
	var progress := Story.initial_progress(0, 4)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(),
		AssetCatalog.text_message("evt/evtlist.fxt", 0))
	menu.select_tab(MenuModel.Tab.QUEST)
	var page: Control = menu._pages.quest
	for panel: Control in page._panels:
		var borders: Array[PixelBorder] = []
		for child: Node in panel.get_children():
			if child is PixelBorder:
				borders.append(child)
		assert_eq(borders.size(), 1, "每个原有列表窗只替换一条描边")
		assert_eq(borders[0].bg_color, Color.TRANSPARENT, "列表窗不新增填充")
		assert_eq(borders[0].mouse_filter, Control.MOUSE_FILTER_IGNORE)
		assert_false(panel is Panel, "不再叠加原生 Panel 样式")
	menu.press("Enter")
	menu.press("Enter")
	assert_true(menu.quest_detail_open, "列表确认仍进入详情")
	for panel: Control in page._panels:
		assert_false(panel.visible, "详情替换列表，不同时显示")
	var outlines: Array[PixelBorder] = []
	for child: Node in menu._pages.quest_detail.find_children("*", "Control", true, false):
		if child is PixelBorder and child.border_color == Color(0.811765, 0.8, 0.8, 1):
			outlines.append(child)
	assert_eq(outlines.size(), 1, "详情只替换原有灰色描边，不改成蓝色")
	assert_eq(outlines[0].bg_color, Color.TRANSPARENT)


func test_main_quest_pages_preserve_goals_and_fit_real_detail_layout() -> void:
	var menu := _mount_menu()
	var progress := Story.initial_progress(0, 4)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var quantified: Array[int] = []
	for id in range(62):
		progress.quest = id
		var payload: String = AssetCatalog.text_message("evt/evtlist.fxt", id)
		var pages := FieldQuestDetail.split_segments(payload)
		menu.bind(menu_fixture_story(progress), catalog, payload, 0)
		menu.select_tab(MenuModel.Tab.QUEST)
		menu.press("Enter")
		menu.press("Enter")
		await get_tree().process_frame
		await get_tree().process_frame
		var detail: Control = menu._pages.quest_detail
		assert_true(menu.quest_detail_open, "通过列表确认进入详情")
		assert_false(detail.npc.visible, "主线没有交付NPC字段，不伪造交付提示")
		assert_eq(detail.quest().description, pages[1], "说明不能被目标替换")
		assert_eq(detail.goal_text.text, FieldQuestDetail.quest_goal(pages[2], 0))
		assert_eq(detail.goal.visible, not pages[2].is_empty(), "没有目标段的不伪造数量")
		assert_lte(detail.description_lines.get_combined_minimum_size().y,
			detail.description_clip.size.y, "主线%d的说明不能裁行" % id)
		if pages[2].is_empty():
			continue
		quantified.append(id)
		assert_eq(detail.goal_caption.text,
			AssetCatalog.text_message(Msg.SOURCE, Msg.Id.QUEST_ITEM_LABEL))
		var line := TextLayout.layout(detail.goal_text.text,
			UI_THEME.default_font, UI_THEME.default_font_size, 0, false)
		assert_lte(float(line.lines[0].width), detail.goal_text.size.x,
			"主线%d的目标不能横向裁字" % id)
	assert_eq(quantified, [2, 11, 13, 17, 20, 21, 22, 31, 33, 36, 37, 38, 40, 45, 48, 49],
		"全部62条原文中只有这16条具有独立数量条件，其余目标留在原说明内")
	var previous_locale := TranslationServer.get_locale()
	var translation := Translation.new()
	translation.locale = "en"
	translation.add_message("evt/evtlist.fxt:2",
		"Fixture title\tFixture description\tFixture goal0/5\t3\t-1")
	translation.add_message("common/msg.fxt:190", "[Fixture condition]")
	TranslationServer.add_translation(translation)
	TranslationServer.set_locale("en")
	progress.quest = 2
	menu.bind(menu_fixture_story(progress), catalog, AssetCatalog.text_message("evt/evtlist.fxt", 2), 2)
	menu.select_tab(MenuModel.Tab.QUEST)
	menu.press("Enter")
	menu.press("Enter")
	assert_eq(menu._pages.quest_detail.goal_text.text, "Fixture goal 2/5",
		"语言切换后从当前翻译重新格式化目标")
	assert_eq(menu._pages.quest_detail.goal_caption.text, "[Fixture condition]")
	TranslationServer.set_locale(previous_locale)
	TranslationServer.remove_translation(translation)


func test_menu_slot_conditions_use_native_monster_material_and_progress_counts() -> void:
	var menu := _mount_menu()
	var progress := Story.initial_progress(0, 4)
	progress.quests = QuestLog.empty_dict()
	var log := QuestLog.new(progress.quests)
	var table: QuestTable = AssetCatalog.load_quest_table()
	var shown: Array[String] = []
	var cases := [[QuestLog.CONTEXT_GUILD, 0], [QuestLog.CONTEXT_GUILD, 1],
		[QuestLog.CONTEXT_NPC, 38], [QuestLog.CONTEXT_NPC, 47], [QuestLog.CONTEXT_NPC, 42]]
	for entry: Array in cases:
		var context: int = entry[0]
		var id: int = entry[1]
		log.accept(table, id, context)
		log.advance(QuestTable.GOAL_PROGRESS, int(table.record(id)["goal_target"]), 2)
		progress.inventory["3004"] = 3
		progress.monsters = [{"nativeArguments": [int(table.record(id)["goal_target"]), 1, 0, -1, 0]}]
		progress.partyOrder = []
		menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), "")
		menu.select_tab(MenuModel.Tab.QUEST)
		menu.press("Enter")
		menu.press("ArrowDown")
		if context == QuestLog.CONTEXT_NPC:
			menu.press("ArrowDown")
		menu.press("Enter")
		await get_tree().process_frame
		await get_tree().process_frame
		var detail: Control = menu._pages.quest_detail
		shown.append(detail.goal_text.text)
		assert_eq(detail.npc_name.text,
			AssetCatalog.text_message("npc", int(table.record(id)["npc"])),
			"公会与支线详情都显示实际交付NPC")
		assert_lte(detail.description_lines.get_combined_minimum_size().y,
			detail.description_clip.size.y, "加入交付NPC后仍能完整显示说明")
		assert_lte(detail.goal_text.get_global_rect().end.y,
			detail.npc.get_global_rect().position.y, "目标与交付NPC不能重叠")
		log.remove(id)
	assert_eq(shown, ["捕捉阿软 1/1", "击退角龙兽 2/5", "捕捉凯兹 1/1",
		"击退地狱骑士 2/5", "获取远古卫士柔软的鼻子 3/5"],
		"同一详情链也曾漏掉公会／支线条件，按原目标类型清点而非固定文案")
	log.accept(table, 0, QuestLog.CONTEXT_GUILD)
	log.complete(0)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), "")
	menu.select_tab(MenuModel.Tab.QUEST)
	menu.press("Enter")
	menu.press("ArrowDown")
	menu.press("Enter")
	assert_false(menu.quest_detail_open, "已完成或清空的槽不残留上一条任务的条件详情")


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
		var menu := _mount_menu()
		menu.bind(story, catalog, AssetCatalog.load_text("evt/evtlist.fxt"))
		assert_true(is_same(menu.story_runtime.progress, story.progress))
		assert_true(menu._pages.quest.discard_quest(0))
		var log: QuestLog = story.quest_log()
		assert_eq([log.is_active(0), log.is_completed(0),
			log.status(table, 46, {"guild_code": 97, "event_id": 2}, story.progress)],
			[false, false, 2], "放弃后 NPC 重新显示可接取，而不是仍在进行中")
		assert_true(log.accept(table, 0, context), "公会与普通任务都能重新接取")
		story.dispose()


func test_quest_abandon_only_removes_selected_slot() -> void:
	var live := Story.initial_progress(0, 2)
	live["quests"] = QuestLog.empty_dict()
	var table: QuestTable = AssetCatalog.load_quest_table()
	var log := QuestLog.new(live.quests)
	log.accept(table, 0)
	log.accept(table, 42)
	assert_true(MenuModel.discard_quest(live, 0).ok)
	var remaining := QuestLog.new(live.quests)
	assert_eq([remaining.active_for(29), remaining.slot_of(42), remaining.completed()],
		[42, QuestLog.SLOT_FIRST_NORMAL, []], "其他任务按原规则压实")


func test_invalid_quest_abandon_keeps_the_task() -> void:
	var live := Story.initial_progress(0, 2)
	live["quests"] = QuestLog.empty_dict()
	QuestLog.new(live.quests).accept(AssetCatalog.load_quest_table(), 0)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var menu := _mount_menu()
	menu.bind(menu_fixture_story(live), catalog, AssetCatalog.load_text("evt/evtlist.fxt"))
	assert_false(menu._pages.quest.discard_quest(42), "未接取的任务不能放弃")
	assert_true(QuestLog.new(live.quests).is_active(0), "业务拒绝不改变其他任务")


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


class DetailAssets extends Node:
	func load_sprite(_id: String) -> AtlasTexture:
		return AtlasTexture.new()

	func text_message(_source: String, _id: int) -> String:
		return "A\tB\tC"


## EFC_mainTouchSTYLE:68–75。公会、支线任务层 0 和层 2 都返回 4131，接受后不因选项减少而丢 OK。
func test_native_quest_footer_in_detail_and_acceptance() -> void:
	const Transition = preload("res://engine/ui/window_transition/window_transition.gd")
	const Scene = preload("res://game/field/quests/quest_detail/quest_detail.tscn")
	var assets := DetailAssets.new()
	add_child_autofree(assets)
	var table := _native_chain()
	table.record(6).merge({"reward_experience": 0, "reward_money": 0, "reward_item": 0})
	for context in [QuestLog.CONTEXT_GUILD, QuestLog.CONTEXT_NPC]:
		var log := QuestLog.new()
		for active in [false, true]:
			var detail: FieldQuestDetail = Scene.instantiate()
			var viewport := SubViewport.new()
			viewport.size = Vector2i(400, 240)
			add_child_autofree(viewport)
			viewport.add_child(detail)
			if active:
				assert_true(log.accept(table, 6, context))
			assert_true(detail.present(assets, table, log, 6, context))
			var window := detail.window
			window.advance_transition(1.0)
			assert_eq(detail._page_count, 1 if active else 2)
			for slot in [Transition.FooterSlot.LEFT, Transition.FooterSlot.RIGHT]:
				assert_true(window.footer_available(slot))
			if not active:
				detail.handle_key("ArrowRight")
				_tap_footer(window, Transition.FooterSlot.LEFT)
				var prompt := detail.get_node("Confirm")
				prompt.window.advance_transition(1.0)
				assert_eq(detail._layer, detail.LAYER_CONFIRM)
				assert_true(window.footer_available(Transition.FooterSlot.LEFT))
				assert_true(window.footer_available(Transition.FooterSlot.RIGHT))
				_tap_footer(window, Transition.FooterSlot.RIGHT)
				assert_true(prompt.window.is_transitioning())
				assert_eq(detail._layer, detail.LAYER_CONFIRM)
				prompt.window.advance_transition(1.0)
				assert_eq(detail._layer, detail.LAYER_DETAIL)
			_tap_footer(window, Transition.FooterSlot.RIGHT)
			window.advance_transition(1.0)
			assert_false(detail.visible)
