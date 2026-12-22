extends "res://tests/unit/gut_case.gd"

## 图鉴总装的最小覆盖（原先 `test_book_confirm` 用 0.6/0.9 秒的真实等待跑完整开页流程，
## 单项 4 秒且只是等动画播完，已压成这份）：
## - 三个页面都通过自己的 `window` 暴露开合信号，总装在 `_ready` 里收好了页面根；
## - 切页靠「当前页关窗播完」推进（`_pending` → `_page`），
##   不按真实时间等 `WindowTransition`。
## - 野外实际入口保留开窗首帧，并在有界帧数内由播放器自行完成；操作与关闭仍走页面接口。

const BookScene = preload("res://game/menu/book/book.tscn")
const BookRecords = preload("res://game/collection/book_records/book_records.gd")
const BookModel = preload("res://game/menu/book/book_model/book_model.gd")
const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")
const AnimationScenePaths = preload("res://content/resource_catalog/animation_scene_paths.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const MonsterIconAnchor = preload("res://game/monsters/monster_icon_anchor/monster_icon_anchor.gd")
const PAGES := ["BookList", "BookMonster", "BookSkill"]


class MonsterPageProbe extends "res://game/menu/book/book_monster/book_monster.gd":
	var rendered_species: Array[int] = []

	func _icon_anchor(species: int) -> Vector2:
		rendered_species.append(species)
		return super._icon_anchor(species)


func _tap_book_key(page: Control, key: int) -> void:
	var point := Vector2(page.touch.key_rects()[key].get_center())
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 1
		event.pressed = down
		event.position = point
		page.get_viewport().push_input(event, true)
	await get_tree().process_frame


func test_book_touch_uses_external_keys_without_window_actions() -> void:
	for kind in [1, 2]:
		var book: Control = BookScene.instantiate()
		add_child_autofree(book)
		assert_true(book.open(AssetCatalog, AssetCatalog.load_gameplay_catalog(), {},
			{"monsters": [], "skills": [3]}))
		book.presentation_window().stop_transition()
		if kind == 2:
			book.press("ArrowDown")
		book.press("Enter")
		book.presentation_window().advance_transition(0.3)
		var page: Control = book.get_node(PAGES[kind])
		page.window.stop_transition()
		for slot in [page.window.FooterSlot.LEFT, page.window.FooterSlot.RIGHT]:
			assert_false(page.window.footer_available(slot))
		if kind == 1:
			await _tap_book_key(page, TouchCode.Key.OK)
			assert_true(page.grid_mode)
			await _tap_book_key(page, TouchCode.Key.BACK)
			assert_false(page.grid_mode)
		else:
			watch_signals(page)
			for step in 3:
				page.handle_key("ArrowRight")
			await _tap_book_key(page, TouchCode.Key.OK)
			assert_signal_not_emitted(page, "selected")
			var cell: Button = page.get_node("%Grid").cell(3)
			cell.pressed.emit()
			assert_signal_emit_count(page, "selected", 1)
		await _tap_book_key(page, TouchCode.Key.BACK)
		assert_true(page.window.is_transitioning())
		page.window.advance_transition(0.3)
		assert_eq(book.presentation_window(), book.get_node(PAGES[0]).window)
		book.hide()


func test_monster_selection_emits_only_known_species() -> void:
	var page: Control = preload("res://game/menu/book/book_monster/book_monster.tscn").instantiate()
	add_child_autofree(page)
	var selected: Array[int] = []
	page.selected.connect(func(species: int) -> void: selected.append(species))
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	page.present(AssetCatalog, catalog, {"monsters": [25], "skills": []})
	page.window.stop_transition()
	page.grid_mode = true
	page.category = 1
	page.cursor = 3
	page.handle_key("Enter")
	assert_eq(selected, [25], "选中已提供的精灵")
	page.cursor = 22
	page.handle_key("Enter")
	assert_eq(selected, [25], "空格不能选择")


func test_monster_book_lists_registered_high_ids_by_attribute() -> void:
	var catalog := GameplayData.new()
	catalog.monsters.assign(AssetCatalog.load_gameplay_catalog().monsters)
	var extra: MonsterDefinition = catalog.monster(25).duplicate(true)
	extra.id = 100001
	catalog.monsters.append(extra)
	var category := BookModel.category_species(catalog, 1)
	assert_eq(category[3], 25, "原版物种保持原有位置")
	assert_eq(category[22], 100001, "新增物种按定义的属性追加")
	assert_eq(BookModel.step_monster_cursor(23, 1, 25), 24, "新增物种可跨过原有末尾格")
	var page: Control = preload("res://game/menu/book/book_monster/book_monster.tscn").instantiate()
	add_child_autofree(page)
	var selected: Array[int] = []
	page.selected.connect(func(species: int) -> void: selected.append(species))
	var manifest = AssetCatalog.load_monster_content_catalog()
	var content := MonsterContent.new()
	content.id = extra.id
	content.scene = preload("res://content/monsters/species/monster_000/monster_000.tscn")
	manifest.monsters[extra.id] = content
	page.present(AssetCatalog, catalog, {"monsters": [100001], "skills": []})
	page.window.stop_transition()
	page._select_category(1)
	page._select_slot(22)
	assert_eq(page._cursor_species(), 100001, "滚动后仍可显示完整物种号")
	page.handle_key("Enter")
	assert_eq(selected, [100001], "图鉴选择传递完整物种号")
	page.clear()
	manifest.monsters.erase(extra.id)
	AnimationScenePaths._scene_paths.erase("mon2/m_b_100001_1")


func test_skill_selection_emits_only_known_books() -> void:
	var page: Control = preload("res://game/menu/book/book_skill/book_skill.tscn").instantiate()
	add_child_autofree(page)
	var selected: Array[int] = []
	page.selected.connect(func(item_id: int) -> void: selected.append(item_id))
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	page.present(AssetCatalog, catalog, {"monsters": [], "skills": [3]})
	page.window.stop_transition()
	page.cursor = 3
	page.handle_key("Enter")
	assert_eq(selected, [ItemKind.id_of(ItemKind.Kind.SKILL_BOOK, 3)], "选中已提供的技能书")
	page.cursor = BookModel.SKILL_SLOTS
	page.handle_key("Enter")
	assert_eq(selected.size(), 1, "超出技能书范围不能选择")


func test_starter_confirmation_blocks_underlying_back_button() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var page: Control = preload("res://game/menu/book/book_monster/book_monster.tscn").instantiate()
	viewport.add_child(page)
	var closed: Array[bool] = []
	page.back_requested.connect(func() -> void: closed.append(true))
	page.present_starter(AssetCatalog, AssetCatalog.load_gameplay_catalog(), 0, [0, 1])
	page.window.stop_transition()
	page.handle_key("Enter")
	await get_tree().create_timer(0.3).timeout
	assert_eq(page._confirm, page.ConfirmState.OPEN, "精灵选择确认框已打开")
	var point: Vector2 = page.get_node("%BackHit").get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	viewport.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = down
		viewport.push_input(event, true)
	assert_eq(closed, [], "确认框期间，点击框外不能退出精灵选择")
	page.handle_key("Escape")
	await get_tree().create_timer(0.3).timeout
	page.handle_key("Escape")
	assert_eq(closed, [true], "取消确认后仍可返回")


func test_monster_images_follow_the_row_scrolling_window() -> void:
	var assets: Node = $"/root/AssetCatalog"
	var page: Control = preload("res://game/menu/book/book_monster/book_monster.tscn").instantiate()
	page.set_script(MonsterPageProbe)
	add_child_autofree(page)
	page.present(assets, assets.load_gameplay_catalog(), {"monsters": range(22), "skills": []})
	page.window.stop_transition()
	page.grid_mode = true
	var rendered_rows := []
	for key in ["ArrowDown", "ArrowDown", "ArrowDown", "ArrowUp", "ArrowUp", "ArrowUp"]:
		page.rendered_species.clear()
		page.handle_key(key)
		rendered_rows.append(page.rendered_species.duplicate())
	assert_eq(rendered_rows, [range(12), range(6, 18), range(12, 22),
		range(12, 22), range(6, 18), range(12)],
		"精灵图像随窗口逐行移动，上滚保持窗口且末行不画越界物种")
	page.rendered_species.clear()
	page._select_category(1)
	assert_true(page.rendered_species.is_empty(), "切到未获得类别后清除原有精灵图像")


func test_monster_icon_anchor_uses_native_encoding() -> void:
	var monster := MonsterDefinition.new()
	monster.prime_portrait_position = 1532
	assert_eq(MonsterIconAnchor.of(monster), Vector2(15, 32))
	monster.prime_portrait_position = -1532
	assert_eq(MonsterIconAnchor.of(monster), Vector2(-15, 32))
	monster.prime_portrait_position = 0
	assert_eq(MonsterIconAnchor.of(monster), Vector2(12, 31))
	assert_eq(MonsterIconAnchor.of(null), Vector2(12, 31))


func test_record_rules_are_shared_with_book_page() -> void:
	var progress := {}
	assert_true(BookRecords.discover_monster(progress, 4))
	assert_true(BookRecords.discover_monster(progress, 1004), "新旧物种使用同一个编号空间")
	assert_true(BookRecords.discover_item(progress, 4003), "技能书登记")
	assert_eq(BookModel.records(progress), {"monsters": [4, 1004], "skills": [3]},
		"页面模型读取基础层写入的同一份记录")
	assert_false(BookRecords.set_records(progress, {"monsters": [-1], "skills": []}),
		"非法记录整份拒绝")
	assert_eq(BookModel.records(progress), {"monsters": [4, 1004], "skills": [3]},
		"拒绝后原记录不变")


func test_pages_expose_window_transition() -> void:
	var book: Control = BookScene.instantiate()
	add_child_autofree(book)
	await get_tree().process_frame
	var windows: Array = []
	for page_name: String in PAGES:
		var page: Control = book.get_node(page_name)
		windows.append([page.window != null,
			page.window.has_signal("transition_finished")])
	assert_eq(windows, [[true, true], [true, true], [true, true]],
		"三个页面都通过 `window` 暴露开合信号")
	assert_eq(book._pages.size(), PAGES.size(), "总装在 `_ready` 里收好了页面根节点")


func test_field_book_entry_preserves_opening_and_waits_for_closing() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.eventId = 9999
	var story := Story.new(resources, progress, StoryBattle)
	story.initialize(true)
	var field: Node2D = FieldScene.instantiate()
	add_child_autofree(field)
	field.story = story
	field._assets = AssetCatalog
	field._resources = resources
	field._actors.configure(AssetCatalog)
	field._drain_effects()
	assert_true(field.show_book(), "野外图鉴入口应打开目录窗口")
	var book: Control = field.book_view
	var window: Control = book.presentation_window()
	watch_signals(window)
	assert_true(window.is_transitioning())
	assert_eq(window.phase, window.BoxPhase.BAR_FADED)
	book.press("Enter")
	assert_same(book.presentation_window(), window, "开窗期间不能切页")
	var drawn_progress: Array[Vector2] = []
	RenderingServer.frame_pre_draw.connect(func() -> void:
		drawn_progress.append(Vector2(window.phase, window.phase_fraction())), CONNECT_ONE_SHOT)
	for frame in 4:
		await get_tree().process_frame
		if not drawn_progress.is_empty():
			break
	assert_eq(drawn_progress, [Vector2(window.BoxPhase.BAR_FADED, 0.0)],
		"初始化所在帧绘制前不能消耗通用开窗片段")
	Engine.time_scale = 10.0
	for frame in 12:
		await get_tree().process_frame
		if not window.is_transitioning():
			break
	Engine.time_scale = 1.0
	assert_false(window.is_transitioning(), "播放器必须自行恢复并完成开窗")
	assert_eq(window.phase, window.BoxPhase.STABLE)
	assert_signal_emitted_with_parameters(window, "transition_finished", [true])
	book.press("Enter")
	assert_true(window.is_transitioning(), "内容可操作，并先收起目录窗再切页")
	window.advance_transition(0.075)
	assert_same(book.presentation_window(), window, "收窗中途仍显示旧页面")
	assert_lt(window.phase, 0, "旧页面正在收拢")
	book._open(1)
	book.close()
	assert_eq(book._pending, 1, "收窗中的重复输入不能改变目标或退出")
	window.advance_transition(1.0)
	var monster_window: Control = book.presentation_window()
	assert_ne(monster_window, window, "确定键应进入精灵图鉴")
	monster_window.advance_transition(1.0)
	book.close()
	assert_true(field.book_open, "关窗结束前保留图鉴与野外暂停")
	assert_true(monster_window.is_transitioning())
	monster_window.advance_transition(1.0)
	assert_false(field.book_open)
	assert_null(field.book_view)
	assert_no_new_orphans()
	assert_false(book.is_visible_in_tree())
	await get_tree().process_frame
	assert_false(is_instance_valid(book))
	story.dispose()


func test_book_pages_clip_body_but_keep_footer_outside() -> void:
	var book: Control = BookScene.instantiate()
	add_child_autofree(book)
	for index in range(PAGES.size()):
		var page: Control = book.get_node(PAGES[index])
		var window: Control = page.window
		var clip: Control = window.get_node("Bounds/Content")
		var body: Control = window.get_node("Bounds/Content/Layout")
		var content_name: String = ["Option0", "Grid", "Grid"][index]
		assert_not_null(body.get_node_or_null(content_name))
		assert_not_null(window.get_node_or_null("Bounds/FooterRight"))
		page.show()
		window.open_window()
		var player: AnimationPlayer = window.get_node("AnimationPlayer")
		player.advance(0.075)
		assert_almost_eq(clip.get_global_rect().end.y,
			window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
		window.close_window()
		player.advance(0.025)
		assert_almost_eq(clip.get_global_rect().end.y,
			window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
		page.hide()


func test_battle_result_clips_body_but_not_footer() -> void:
	var result: Control = preload("res://game/battle/presentation/result/result.tscn").instantiate()
	add_child_autofree(result)
	var window: Control = result.window
	var clip: Control = window.get_node("Bounds/Content")
	assert_not_null(window.get_node_or_null("Bounds/Content/Layout/Row0"))
	assert_not_null(window.get_node_or_null("Bounds/FooterLeft"))
	result.show()
	window.open_window()
	var player: AnimationPlayer = window.get_node("AnimationPlayer")
	player.advance(0.075)
	assert_almost_eq(clip.get_global_rect().end.y,
		window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
	window.close_window()
	player.advance(0.025)
	assert_almost_eq(clip.get_global_rect().end.y,
		window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)


func test_page_switch_waits_for_the_closing_window() -> void:
	var assets := get_node("/root/AssetCatalog")
	var catalog: Variant = assets.load_gameplay_catalog()
	var book: Control = BookScene.instantiate()
	add_child_autofree(book)
	await get_tree().process_frame
	assert_true(book.open(assets, catalog, Story.initial_progress(0, 2)), "图鉴总装打开目录页")
	assert_eq(book._page, 0, "先停在目录页")
	book.presentation_window().advance_transition(1.0)
	book._open(0)
	assert_eq([book._page, book._pending], [0, 1], "等当前页关窗播完才切页")
	book.presentation_window().advance_transition(1.0)
	assert_eq([book._page, book._pending], [1, -1], "切到怪物图鉴并清掉待切页号")
	assert_true(book.get_node("BookMonster").visible, "怪物图鉴页显示")
	book.presentation_window().advance_transition(1.0)
	book._back_to_list()
	book.presentation_window().advance_transition(1.0)
	assert_eq(book._page, 0, "CLR 回目录页")
	book.presentation_window().advance_transition(1.0)
	book._open(1)
	book.presentation_window().advance_transition(1.0)
	assert_eq([book._page, book.get_node("BookSkill").visible], [2, true], "切到技能书页")
