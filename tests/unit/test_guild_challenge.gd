extends "res://tests/unit/gut_case.gd"

const CHALLENGE_SCENE := preload("res://game/field/guild/guild_challenge/guild_challenge.tscn")
const Transition = preload("res://engine/ui/window_transition/window_transition.gd")
const GuildBattle := preload("res://game/field/guild/guild_battle/guild_battle.gd")
const FieldRuntime := preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const FIELD_SCENE := preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const Story := preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle := preload("res://game/field/runtime/story_battle/story_battle.gd")
const MessageStack := preload("res://engine/ui/message_stack/message_stack.gd")
const Fixtures := preload("res://tests/unit/gameplay_fixtures.gd")
const Wild := preload("res://game/field/encounters/wild_encounters/wild_encounters.gd")


class FixtureResources extends RefCounted:
	func load_gameplay() -> GameplayData:
		return AssetCatalog.load_gameplay_catalog()


class TransitionField extends FieldRuntime:
	var opened_battle_id := 0

	func _ready() -> void:
		Input.joy_connection_changed.connect(_on_joy_connection_changed)

	func _sync_actors() -> void:
		pass

	func _refresh() -> void:
		pass

	func _capture_battle_transition() -> void:
		if _encounter.get("stage") != "capture":
			return
		_create_encounter_view()
		encounter_view.start(Image.create(400, 240, false, Image.FORMAT_RGBA8), Vector2(200, 120))

	func _create_battle_view(id: int) -> void:
		opened_battle_id = id
		battle_view = Control.new()
		add_child(battle_view)


class ChallengeGateField extends TransitionField:
	var challenge_opened := false

	func _ready() -> void:
		Input.joy_connection_changed.connect(_on_joy_connection_changed)

	func _open_guild_challenge() -> bool:
		challenge_opened = true
		return true


class FakeStack extends Control:
	var messages: Array[String] = []

	func push(_icon: int, text: String) -> void:
		messages.append(text)


func _challenge_field(rank: int, entries: Array, completed: Array = []) -> ChallengeGateField:
	var field: FieldRuntime = FIELD_SCENE.instantiate()
	field.set_script(ChallengeGateField)
	field.set_process(false)
	field.set_physics_process(false)
	field._assets = AssetCatalog
	field._quests = QuestTable.new()
	field._quests.entries.assign(entries)
	field.guild_npc_id = 46
	var progress := Story.initial_progress(0, 2)
	progress["guildCode"] = rank
	progress.quests.completed = completed.duplicate()
	field.story = Story.new(null, progress, StoryBattle)
	add_child_autofree(field)
	return field as ChallengeGateField


func test_challenge_gate_top_rank_stays_in_guild_menu() -> void:
	var previous: Node = MessageStack.active
	var stack := FakeStack.new()
	add_child_autofree(stack)
	MessageStack.active = stack
	var field := _challenge_field(1, [{"id": 0, "npc": 99, "guild_rank": 99}])
	var progress: Dictionary = field.story.progress.duplicate(true)
	field._open_guild_menu()
	var menu: Control = field.guild_menu_view
	await get_tree().create_timer(0.3).timeout
	menu.handle_key("Enter")
	assert_eq([field.guild_menu_view == menu, menu.visible, field.challenge_opened],
		[true, true, false], "最高名次拒绝挑战，保留原菜单且不打开挑战页")
	assert_eq(stack.messages, [AssetCatalog.text_message(Msg.SOURCE, Msg.Id.GUILD_CHALLENGE_TOP)])
	assert_eq(field.story.progress, progress, "拒绝挑战不能改动存档")
	field.story.dispose()
	field.story = null
	MessageStack.active = previous


func test_challenge_opens_after_guild_window_closes() -> void:
	var field := _challenge_field(3, [{"id": 0, "npc": 46, "guild_rank": 2}])
	assert_true(field._open_guild_menu())
	var menu: Control = field.guild_menu_view
	menu.window.advance_transition(1.0)
	menu.handle_key("Enter")
	menu.window.advance_transition(0.075)
	assert_false(field.challenge_opened)
	assert_true(menu.visible, "旧窗口收拢中途仍可见")
	menu.handle_key("Enter")
	menu.window.advance_transition(1.0)
	await get_tree().process_frame
	assert_true(field.challenge_opened)
	field.story.dispose()
	field.story = null


func test_challenge_gate_uses_native_order_and_boundary() -> void:
	var previous: Node = MessageStack.active
	var stack := FakeStack.new()
	add_child_autofree(stack)
	MessageStack.active = stack
	for rank in [1, 2, 3]:
		stack.messages.clear()
		var field := _challenge_field(rank, [{"id": 0, "npc": 46, "guild_rank": 2}])
		field._guild_menu_selected("challenge")
		assert_eq(field.challenge_opened, rank > 2, "任务要求必须严格小于当前名次才允许挑战")
		var expected_messages := []
		if rank <= 2:
			expected_messages = [AssetCatalog.text_message(Msg.SOURCE, Msg.Id.GUILD_CHALLENGE_QUEST)]
		assert_eq(stack.messages, expected_messages,
			"任务阻挡提示优先于最高名次提示")
		field.story.dispose()
		field.story = null
	MessageStack.active = previous


func test_challenge_gate_skips_completed_repeatable_quests_and_other_npcs() -> void:
	var field := _challenge_field(2, [
		{"id": 0, "npc": 99, "guild_rank": 99},
		{"id": 1, "npc": 46, "guild_rank": 2, "repeatable": 1},
		{"id": 2, "npc": 46, "guild_rank": 1},
	], [1])
	field._guild_menu_selected("challenge")
	assert_true(field.challenge_opened, "按当前 NPC 第一条未完成记录判定，不被已完成可重复任务阻挡")
	field.story.dispose()
	field.story = null


func test_rank_notice_distinguishes_promotion() -> void:
	var field := FieldRuntime.new()
	field._assets = AssetCatalog
	assert_eq(field._guild_rank_notice(99, 98),
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.GUILD_RANK_UP))
	assert_eq(field._guild_rank_notice(90, 89),
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.GUILD_GRADE_UP_PREFIX) +
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.GUILD_TITLE_FIRST + 1) +
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.GUILD_GRADE_UP_SUFFIX))
	field.free()


func test_rank_panel_uses_native_fill_color() -> void:
	var state := CHALLENGE_SCENE.get_state()
	var fill_style: StyleBoxFlat
	for node_index in range(state.get_node_count()):
		if state.get_node_name(node_index) != "Fill":
			continue
		for property_index in range(state.get_node_property_count(node_index)):
			if state.get_node_property_name(node_index, property_index) == "theme_override_styles/panel":
				fill_style = state.get_node_property_value(node_index, property_index)
	assert_not_null(fill_style, "排名面板应有填充样式")
	if fill_style != null:
		assert_eq(fill_style.bg_color, Color("#0e1b2f"), "排名面板使用原版深蓝色")


func test_challenge_text_uses_native_vertical_positions() -> void:
	var state := CHALLENGE_SCENE.get_state()
	var positions := {}
	for node_index in range(state.get_node_count()):
		var node_name := str(state.get_node_name(node_index))
		if node_name not in ["Subtitle", "RankCurrent", "RankOpponent", "Up"]:
			continue
		for property_index in range(state.get_node_property_count(node_index)):
			if state.get_node_property_name(node_index, property_index) == "offset_top":
				positions[node_name] = state.get_node_property_value(node_index, property_index)
	assert_eq(positions, {
		"Subtitle": 79.0, "RankCurrent": 107.0, "RankOpponent": 127.0, "Up": 147.0,
	}, "文字顶端与原版窗口 y+27、55、75、95 一致")


func test_native_guild_rosters_cover_every_challenge_rank() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var failures: Array[String] = []
	for rank in range(2, 100):
		var result := GuildBattle.enemy_constructors(catalog, rank)
		if result.is_empty() or not result.ok:
			failures.append(str(rank))
	assert_eq(failures, [], "排名 99–2 均能读取原版对手")
	var first := GuildBattle.enemy_constructors(catalog, 99)
	assert_eq(first.constructors, [
		[66, 2, 1, 0, 100, 0, 0, 0, 7, -1],
		[88, 2, 1, 0, 100, 0, 0, 0, 7, -1],
		[110, 2, 1, 0, 100, 0, 0, 0, 7, -1],
	], "第 99 名使用原版零号组及首条记录的建球参数")
	var last := GuildBattle.enemy_constructors(catalog, 2)
	assert_eq(last.constructors[0], [92, 99, 80, 80, 900, 0, 82, 9, 66, -1],
		"第 2 名使用原版末组的对手参数")
	assert_false(GuildBattle.enemy_constructors(catalog, 1).ok, "没有第一名之后的对手组")


func test_missing_guild_catalog_reports_without_showing_page() -> void:
	var page: Control = CHALLENGE_SCENE.instantiate()
	add_child_autofree(page)
	page.present(AssetCatalog, null, 99)
	assert_push_error("缺少玩法数据，公会战读不出对手阵容。")
	assert_false(page.visible)


func test_rank_99_opens_confirmation() -> void:
	var page: Control = CHALLENGE_SCENE.instantiate()
	add_child_autofree(page)
	page.present(AssetCatalog, AssetCatalog.load_gameplay_catalog(), 99)
	watch_signals(page)
	await get_tree().create_timer(0.3).timeout
	page.handle_key("Enter")
	assert_eq(page.page, page.Page.CONFIRM, "第 99 名可以打开挑战确认框")
	await get_tree().create_timer(0.3).timeout
	page.handle_key("ArrowLeft")
	page.handle_key("Enter")
	assert_signal_emitted(page, "started", "确认挑战后发送对手阵容并开始战斗")


## EFC_mainTouchSTYLE:66–67、332–333 与 Menu_win_Box_DrawKeyInfo:12–20、116–122。
func test_challenge_footer_hits_at_visible_keys() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var page: Control = CHALLENGE_SCENE.instantiate()
	viewport.add_child(page)
	var window: Control = page.get_node("Window")
	page.present(AssetCatalog, AssetCatalog.load_gameplay_catalog(), 99)
	window.advance_transition(1.0)
	assert_true(window.footer_available(Transition.FooterSlot.LEFT))
	assert_true(window.footer_available(Transition.FooterSlot.RIGHT))
	_tap_footer(window, Transition.FooterSlot.LEFT)
	assert_eq(page.page, page.Page.CONFIRM, "点窗口左下 OK 打开确认框")
	var prompt: Control = page.get_node("Confirm")
	prompt.window.advance_transition(1.0)
	_tap_footer(window, Transition.FooterSlot.RIGHT, true)
	prompt.window.advance_transition(1.0)
	assert_eq(page.page, page.Page.MAIN)
	assert_false(page._closing)
	_tap_footer(window, Transition.FooterSlot.RIGHT)
	assert_true(page._closing, "点窗口右下 BACK 关闭挑战页")


func test_challenge_footer_back_cancels_only_the_confirmation() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var page: Control = CHALLENGE_SCENE.instantiate()
	viewport.add_child(page)
	page.present(AssetCatalog, AssetCatalog.load_gameplay_catalog(), 99)
	await get_tree().create_timer(0.3).timeout
	page.handle_key("Enter")
	await get_tree().create_timer(0.3).timeout
	assert_eq(page.page, page.Page.CONFIRM, "挑战确认框已打开")
	_tap_footer(page.get_node("Window"), Transition.FooterSlot.RIGHT)
	assert_false(page._closing, "确认框期间，点击框外不能关闭底层页面")
	await get_tree().create_timer(0.3).timeout
	assert_eq(page.page, page.Page.MAIN, "取消确认后返回挑战页面")
	page.handle_key("Escape")
	assert_true(page._closing, "正常返回仍能关闭页面")


func test_ranked_battle_waits_for_transition() -> void:
	var node := FIELD_SCENE.instantiate()
	node.set_script(TransitionField)
	var field := node as TransitionField
	add_child_autofree(field)
	field._assets = AssetCatalog
	field._resources = FixtureResources.new()
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.progress.monsters = [
		{"nativeArguments": [49, 5, 0, -1, 0], "nickname": 0, "hp": 1, "sp": 1},
		{"nativeArguments": [49, 5, 0, -1, 0], "nickname": 0, "hp": 1, "sp": 1},
		{"nativeArguments": [49, 5, 0, -1, 0], "nickname": 0, "hp": 1, "sp": 1},
	]
	field.story.progress.partyOrder = [0, 1, 2]
	var opponents := GuildBattle.enemy_constructors(AssetCatalog.load_gameplay_catalog(), 99)
	field._start_guild_challenge(opponents.constructors)
	assert_eq(field._encounter.stage, "capture", "公会战先进入战斗准备")
	assert_null(field.battle_view, "准备动画之前不能打开战斗画面")
	await get_tree().create_timer(0.9).timeout
	assert_eq(field.opened_battle_id, -2, "准备动画结束后才打开公会战")
	assert_not_null(field.encounter_view, "战斗画面打开时继续播放淡出")
	await get_tree().create_timer(0.4).timeout
	assert_null(field.encounter_view, "淡出后移除转场层")
	field.story.dispose()
	field.story = null


func test_wild_battle_removes_encountered_actor_after_capture() -> void:
	var node := FIELD_SCENE.instantiate()
	node.set_script(TransitionField)
	var field := node as TransitionField
	add_child_autofree(field)
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"info": {"monster_spawns": [
		{"tile_x": 2, "tile_y": 3}, {"tile_x": 8, "tile_y": 9}]}}
	field.story.encounter_pool = Fixtures.encounter(0, {"pool": [
		{"species": 49, "weight": 1}]}).pool
	field.story.progress.actors = [
		{"id": 0},
		{"id": 1049, "species": 49, "x": 2, "y": 3, "wild": {"spawn_index": 0}},
		{"id": 10024, "wild": {"spawn_index": 1}},
	]
	field._encounter = {"stage": "capture", "actor": 10024}
	field._capture_battle_transition()
	assert_eq(field._encounter.stage, "transition")
	assert_eq(field.story.progress.actors.size(), 2)
	assert_null(field.battle_view)
	field.story.progress.cursor = 1
	field._advance_wild_respawns(20.0)
	assert_eq(field.story.progress.actors.size(), 2, "事件执行期间暂停野怪刷新")
	field.story.progress.cursor = 0
	field._advance_wild_respawns(10.0)
	assert_eq(field.story.progress.actors.size(), 2, "200 帧后仍未刷新")
	field._advance_wild_respawns(0.05)
	assert_eq(field.story.progress.actors.size(), 3, "第 201 帧刷新")
	var spawned: Dictionary = field.story.progress.actors[2]
	assert_eq([spawned.species, spawned.x, spawned.y, spawned.wild.spawn_index],
		[49, 8, 9, 1], "使用遭遇池重新抽取物种并回到原出生槽")
	assert_ne(spawned.id, 1049, "相同物种仍有不同对象 ID")
	Wild.bind(field.story.progress.actors, field.story.map.info.monster_spawns, AssetCatalog)
	assert_eq(spawned.wild.home, Vector2(128, 144), "重生后绑定原出生槽而非数组位置")
	field._advance_wild_respawns(20.0)
	assert_eq(field.story.progress.actors.size(), 3, "刷新后不能重复生成")
	field.story.dispose()
	field.story = null
