extends "res://tests/unit/gut_case.gd"

## 装备页使用公共物品网格，点击只切换选择，确认由菜单提交。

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
	var page: Control = menu._pages.party_equipment
	page._body.cell(2).pressed.emit()
	assert_eq(page._selected, 2)
	page._body.cell(2).pressed.emit()
	assert_true(menu.party_equip_open)
	assert_eq(progress.inventory, expected)
	page._body.cell(0).pressed.emit()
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


func test_equipment_grid_provides_three_rows() -> void:
	var host := Control.new()
	add_child_autofree(host)
	var page: Control = PageScene.instantiate() as Control
	host.add_child(page)
	assert_true(page.window.content_follows_window)
	assert_eq([page._body.grid.columns, page._body.grid.rows], [6, 3])
	assert_true(page.window.is_ancestor_of(page._body.cell(17)))
