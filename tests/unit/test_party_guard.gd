extends "res://tests/unit/gut_case.gd"

const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Msg = preload("res://engine/ui/msg/msg.gd")

func test_monster_panels_share_rarity_frames() -> void:
	var scenes: Array[PackedScene] = [
		preload("res://game/menu/status/status_monster/status_monster.tscn"),
		preload("res://game/menu/party/party_monster.tscn"),
		preload("res://game/menu/party/party_detail/party_detail_monster.tscn"),
	]
	var regions := [Rect2(0, 0, 53, 10), Rect2(53, 0, 69, 10), Rect2(122, 0, 37, 10),
		Rect2(159, 0, 56, 10), Rect2(215, 0, 53, 10), Rect2(268, 0, 29, 10)]
	for scene in scenes:
		var panel: Node = scene.instantiate()
		autofree(panel)
		assert_eq(panel.rarity_frames.size(), regions.size())
		for index in range(panel.rarity_frames.size()):
			var frame: AtlasTexture = panel.rarity_frames[index]
			assert_eq(frame.region, regions[index])
			assert_eq(frame.atlas.resource_path, "res://engine/ui/window_frame/window_frame_004.webp")


func _menu(party: Array) -> Control:
	var progress := {"inventory": {}, "monsters": [], "partyOrder": party,
		"monsterCapacity": 20, "itemCapacity": [72, 72, 72, 72, 72, 72],
		"parameter": {"moneyBalance": 0, "level": 1, "development": {}},
		"quests": {"slots": []}, "warpEnabled": {}}
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.open(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	return menu


## 原生 `Menu_Party_mKeyPressed@0x4D37C:41-42`：队伍页的 −16 分支先看 `Ball_stdPartys()`，
## 队伍为空就 `Game_warnSet(2)`（fxt 133「请组建队伍」）并留在本页——不能切页、也不能关菜单。
func test_empty_party_cannot_leave_the_party_page() -> void:
	var menu := _menu([])
	menu.select_tab(MenuModel.Tab.PARTY)
	assert_eq(menu.selected_tab, MenuModel.Tab.PARTY, "先进到队伍页")
	menu.select_tab(MenuModel.Tab.ITEMS)
	assert_eq(menu.selected_tab, MenuModel.Tab.PARTY, "空队伍时切页被拒")
	assert_eq(menu.notice, menu._menu_text(Msg.Id.PARTY_REQUIRED), "提示「请组建队伍」")
	menu.select_tab(MenuModel.Tab.PARTY)
	menu.close_menu()
	assert_false(menu.closed, "空队伍时关菜单也被拒")
	assert_eq(menu.notice, menu._menu_text(Msg.Id.PARTY_REQUIRED), "提示保持")
