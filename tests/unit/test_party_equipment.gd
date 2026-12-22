extends "res://tests/unit/gut_case.gd"

## 部件装备页的节点查找不依赖 scene-unique 名字：导出包里 `%Grid` 这类写法会解析不到，
## 页面统一走 `$Window/Bounds/Content/...` 显式路径。

const PageScene = preload("res://game/menu/party/party_equipment/party_equipment.tscn")
const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")


func test_equipment_cancel_reopen_and_confirm() -> void:
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	var progress := MenuFixtureStory.initial_progress(0, 2)
	progress.monsters = [{"species": 1, "level": 2, "brainCurrent": 0,
		"brainLimit": 99, "nickname": 0, "nativeArguments": [1, 5, 0, -1, 0]}]
	progress.partyOrder = [0]
	var catalog := AssetCatalog.load_gameplay_catalog()
	var equipment: Array[ItemDefinition] = []
	progress.inventory = {}
	for entry: ItemDefinition in catalog.items:
		if entry.type == ItemKind.Kind.EQUIPMENT:
			equipment.append(entry)
			progress.inventory[str(entry.id).pad_zeros(10)] = 1
		if equipment.size() == 19:
			break
	var expected: Dictionary = progress.inventory.duplicate()
	menu.bind(menu_fixture_story(progress), catalog, null)
	menu.select_tab(MenuModel.Tab.PARTY)
	menu.open_party_equipment()
	var window := UiWindows.top(UiWindows.Kind.WINDOW)
	window.advance_transition(0.5)
	watch_signals(menu)
	menu.press("ArrowLeft")
	menu.press("Enter")
	assert_true(menu.party_equip_open, "末行空格不能提交")
	menu.press("Escape")
	window.advance_transition(0.5)
	assert_eq(progress.inventory, expected)
	assert_signal_emit_count(menu, "progress_changed", 0)
	menu.open_party_equipment()
	window.advance_transition(0.5)
	menu.press("ArrowUp")
	menu.press("Enter")
	menu.press("Enter")
	window.advance_transition(0.5)
	expected.erase(str(equipment[18].id).pad_zeros(10))
	assert_eq([progress.monsters[0].nativeArguments[3], progress.inventory], [equipment[18].index, expected],
		"重开从首格向上绕回第四行，只扣除所选装备")
	assert_signal_emit_count(menu, "progress_changed", 1)


func test_nodes_resolve_by_explicit_path() -> void:
	var host := Control.new()
	add_child_autofree(host)
	var page: Control = PageScene.instantiate() as Control
	host.add_child(page)
	for node_name: String in ["Grid", "Count", "Money", "Scrollbar", "DetailFrame"]:
		assert_not_null(page.get_node("Window/Bounds/Content/Layout/Body/" + node_name), node_name)
	assert_eq(page.get_node("Window/Bounds/Content/Layout/Body/Grid").get_child_count(), 18, "18 个装备格")