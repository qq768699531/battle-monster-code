extends "res://tests/unit/gut_case.gd"

## 战斗系统菜单 (Battle_Clear)：战门一开就要把列表、环境设定与说明页的图元一次建好；
## 环境设定页是组合页（根 Control + 内部 `window`），系统菜单要拿 `$Settings.window` 做窗口操作。

const SysMenuScene = preload("res://game/battle/presentation/sys_menu/sys_menu.tscn")
const BattleScene = preload("res://game/battle/combat/battle.tscn")
const Battle = preload("res://game/battle/combat/battle.gd")


class SettingsInputProbe:
	extends "res://game/battle/presentation/sys_menu/sys_menu.gd"
	var back_requested := false

	func _setup_key(key: String) -> void:
		if key == "Escape":
			back_requested = true
			_close_to(Page.CLEAR, ReturnCode.SETUP)
			return
		super._setup_key(key)


func _tap(position: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		event.global_position = position
		get_tree().root.push_input(event, true)


func test_configure_builds_the_help_page() -> void:
	var assets := get_node("/root/AssetCatalog")
	var menu: Control = SysMenuScene.instantiate()
	add_child_autofree(menu)
	assert_true(menu.configure(assets), "系统菜单建档失败：%s" % str(menu.get("last_error")))
	assert_true(menu.get_node("Settings").visible == false, "建档不把子窗直接翻开")


func test_help_layout_reuses_only_matching_text() -> void:
	const Runtime = preload("res://game/prime/pages/text_page_runtime/text_page_runtime.gd")
	var first: Dictionary = Runtime.layout_page(Runtime.C.METHOD, 0, "标题", "正文")
	assert_true(is_same(first, Runtime.layout_page(Runtime.C.METHOD, 0, "标题", "正文")))
	var changed: Dictionary = Runtime.layout_page(Runtime.C.METHOD, 0, "标题", "新正文")
	assert_eq(changed.lines[0], "新正文")


func test_help_navigation_buttons() -> void:
	var menu: Control = SysMenuScene.instantiate()
	add_child_autofree(menu)
	assert_true(menu.configure(AssetCatalog))
	menu.open(2)
	menu.get_node("List").advance_transition(1.0)
	menu.handle_key("Enter")
	menu.get_node("List").advance_transition(1.0)
	menu.get_node("Method").window.advance_transition(1.0)
	await wait_process_frames(2)
	assert_eq(menu.page, menu.Page.METHOD)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = Vector2(305, 120)
		event.global_position = event.position
		get_tree().root.push_input(event, true)
	assert_eq(menu._help_index, 1, "点击战斗帮助页的角标只翻一页")
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = Vector2(289, 215)
		event.global_position = event.position
		get_tree().root.push_input(event, true)
	menu.get_node("Method").window.advance_transition(1.0)
	assert_eq(menu.page, menu.Page.CLEAR, "点击 BACK 返回战斗菜单")


func test_battle_settings_footer_and_touch_panel_receive_clicks() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemy := Battle.make_ball(catalog, [13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party := Battle.make_ball(catalog, [49, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([enemy, {}, {}], [party, {}, {}], func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	var menu: Control = view.get_node("SysMenu")
	menu.set_script(SettingsInputProbe)
	add_child_autofree(view)
	assert_true(view.start(battle, null, AssetCatalog))
	battle.actor = 3
	view.phase = "command"
	view.press("Escape")
	menu.get_node("List").advance_transition(1.0)
	view.press("ArrowDown")
	view.press("Enter")
	menu.get_node("List").advance_transition(1.0)
	menu.get_node("Settings").window.advance_transition(1.0)
	await wait_process_frames(2)
	assert_eq(menu.page, menu.Page.SETUP)

	_tap(Vector2(50, 222))
	assert_eq(menu.settings_selected, 1, "方向盘可切换设置项")
	var old_value: int = menu.settings.sound_mode
	_tap(Vector2(360, 190))
	await get_tree().process_frame
	assert_ne(menu.settings.sound_mode, old_value, "外侧 OK 可修改设置")
	var settings_view: Control = menu.get_node("Settings")
	var accept: Control = settings_view.get_node("Window/Bounds/FooterLeft")
	old_value = menu.settings.sound_mode
	_tap(accept.get_global_rect().get_center())
	assert_ne(menu.settings.sound_mode, old_value, "窗口内 OK 可修改设置")
	_tap(Vector2(375, 130))
	await get_tree().process_frame
	assert_true(menu.back_requested, "外侧 CLR 可返回")
	settings_view.window.advance_transition(1.0)
	menu.get_node("List").advance_transition(1.0)
	assert_eq(menu.page, menu.Page.CLEAR)
	view.press("Enter")
	menu.get_node("List").advance_transition(1.0)
	settings_view.window.advance_transition(1.0)
	assert_eq(menu.page, menu.Page.SETUP)
	menu.back_requested = false
	menu.settings.cheat = 0
	view.press("ArrowUp")
	view.press("Enter")
	assert_true(view._free_revive_enabled(), "在战斗中开启作弊可立即免费复活")
	view.press("ArrowLeft")
	assert_false(view._free_revive_enabled(), "禁用后本场立即取消免费复活")
	var back: Control = settings_view.get_node("Window/Bounds/FooterRight")
	_tap(back.get_global_rect().get_center())
	assert_true(menu.back_requested, "窗口内 BACK 可返回")
	settings_view.window.advance_transition(1.0)
	assert_eq(menu.page, menu.Page.CLEAR)
