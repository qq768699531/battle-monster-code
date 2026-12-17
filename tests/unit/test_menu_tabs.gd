extends "res://tests/unit/gut_case.gd"

## 菜单顶部页签是 `menu_tab.tscn` 的 6 个实例，显示哪一格由组件里的 `Tab` 枚举决定
## （枚举顺序＝原生图集格序：状态、道具、队伍、任务、网络、选项）。

const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const SaveScene = preload("res://game/field/runtime/save_view/save_view.tscn")


func test_tabs_are_instances_with_enum() -> void:
	var view: Control = MenuScene.instantiate()
	view.story_runtime = menu_fixture_story(MenuFixtureStory.initial_progress(0, 2))
	add_child_autofree(view)
	await get_tree().process_frame
	var tabs: Array = []
	for index in range(6):
		var tab: MenuTab = view.get_node("Tab%d" % index) as MenuTab
		tabs.append(int(tab.tab))
	assert_eq(tabs, [0, 1, 2, 3, 5, 4], "六个页签各用枚举指向自己的图集格（网络在选项前）")
	var first: MenuTab = view.get_node("Tab0") as MenuTab
	assert_true(first.get_node("Breath").is_playing(), "页签组件自带亮度呼吸动画")


func test_option_save_uses_the_field_page_and_returns_to_options() -> void:
	Engine.time_scale = 100.0
	var view: Control = MenuScene.instantiate()
	view.story_runtime = menu_fixture_story(MenuFixtureStory.initial_progress(0, 2))
	add_child_autofree(view)
	view.select_tab(MenuModel.Tab.OPTIONS)
	view.press("Enter")
	view.save_requested.connect(func(_progress: Dictionary) -> void:
		view.finish_save(OK)
		assert_eq(view.option_save_view.substate(), 2, "写盘后先收拢存档窗")
		assert_false(view.option_save_view.press("Enter"), "切换期间不能确认")
	)
	watch_signals(view)
	view.press("Enter")
	var page: Control = view.option_save_view
	assert_eq(page.scene_file_path, SaveScene.resource_path, "两处保存实例化同一场景")
	assert_signal_emit_count(view, "save_requested", 0, "开窗完成前不得写盘")
	view.select_tab(MenuModel.Tab.STATUS)
	assert_eq(view.selected_tab, MenuModel.Tab.OPTIONS, "保存期间不能切换页签")
	for _frame in range(12):
		if page.substate() == 3:
			break
		await get_tree().process_frame
	assert_eq(page.result_text(),
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.FIELD_SAVE_DONE))
	assert_signal_emit_count(view, "save_requested", 1, "每次保存只写一次")
	for _frame in range(12):
		if not page.visible:
			break
		view.press("Enter")
		await get_tree().process_frame
	assert_false(page.visible, "结果确认后关闭保存页")
	assert_eq(view.selected_tab, MenuModel.Tab.OPTIONS, "关闭后回到原选项页")


func test_shared_save_page_reports_the_actual_write_failure() -> void:
	Engine.time_scale = 100.0
	var page: Control = SaveScene.instantiate()
	add_child_autofree(page)
	page.save_requested.connect(func() -> void:
		page.finish_save(ERR_CANT_CREATE)
		assert_eq(page.substate(), 2, "写盘失败也先收拢存档窗")
	)
	page.open(AssetCatalog.text_messages(Msg.SOURCE))
	assert_false(page.press("Enter"), "存档中不能提前确认")
	for _frame in range(12):
		if page.substate() == 3:
			break
		await get_tree().process_frame
	assert_eq(page.substate(), 3, "失败也必须进入可确认的结果页")
	assert_eq(page.result_text(), "保存失败：%s；原存档保留。" % error_string(ERR_CANT_CREATE),
		"不能把写盘失败当作成功或仅显示准入拒绝")
	for _frame in range(12):
		if not page.visible:
			break
		page.press("Escape")
		await get_tree().process_frame
	assert_false(page.visible, "失败提示同样能确认关闭")
