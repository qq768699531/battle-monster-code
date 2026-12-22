extends "res://tests/unit/gut_case.gd"

const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")


func _catalog() -> GameplayData:
	var catalog := GameplayData.new()
	for grade in 6:
		var definition := MonsterDefinition.new()
		definition.id = grade
		definition.attribute_entry = grade
		catalog.monsters.append(definition)
	return catalog


func _member(id: int, level := 1) -> Dictionary:
	return {"species": id, "level": level, "nativeArguments": [id, level, 0, -1, 0]}


func test_m016_m017_pending_budget_and_limit() -> void:
	var progress := Story.initial_progress(0, 0)
	var development: Dictionary = progress.parameter.development
	development.points = 3
	var pending := [1, 1, 1]
	for i in 3:
		assert_false(Menu.status_allocation_preview(progress, pending, i).ok)
		assert_eq(pending, [1, 1, 1])
	development.points = 10
	for points in [239, 240]:
		development.allocated = [points, 0, 0]
		var result := Menu.status_allocation_preview(progress, [0, 0, 0], 0)
		assert_eq(result.get("pending", [0, 0, 0]), [1, 0, 0] if points == 239 else [0, 0, 0])
		assert_eq(development.points, 10)


func test_m018_allocation_spends_total() -> void:
	var progress := Story.initial_progress(0, 0)
	var development: Dictionary = progress.parameter.development
	development.allocated = [1, 2, 3]
	development.points = 5
	assert_true(Menu.apply_status_allocation(progress, [2, 1, 0]).ok)
	assert_eq(development.allocated, [3, 3, 3])
	assert_eq(development.points, 2)


func test_m022_m025_party_admission_priority() -> void:
	var catalog := _catalog()
	for v in [[[0,1,2],2,16,Menu.PartyChange.PARTY_FULL,[0,1,2]],
			[[0],2,16,Menu.PartyChange.POINTS_SHORT,[0]],
			[[0],1,10,Menu.PartyChange.CHANGED,[0,3]],
			[[],1,15,Menu.PartyChange.CHANGED,[3]],
			[[],1,16,Menu.PartyChange.LEVEL_GAP,[]]]:
		var progress := Story.initial_progress(0, 0)
		progress.parameter.level = 10
		progress.monsters = [_member(1), _member(0), _member(0), _member(v[1], v[2])]
		progress.partyOrder = v[0].duplicate()
		assert_eq(Menu.join_party(progress, catalog, 3), v[3], str(v))
		assert_eq(progress.partyOrder, v[4])


func test_m026_party_cost_by_grade() -> void:
	var catalog := _catalog()
	for grade in 6:
		var progress := {"monsters": [_member(grade)]}
		assert_eq(Menu.party_points(progress, catalog, [0]), [1,2,4,7,8,9][grade])
	catalog.monsters[0].attribute_entry = 6
	assert_null(Menu.party_points({"monsters": [_member(0)]}, catalog, [0]),
		"品级 6 不在合法配置内，拒绝组队而非允许零耗点成员")


func test_m027_party_limits_by_guild() -> void:
	var progress := Story.initial_progress(0, 0)
	for v in [[99,4], [89,5], [79,7], [69,9], [59,11], [49,13], [39,14], [29,15], [19,16], [9,17], [1,27]]:
		progress.guildCode = v[0]
		assert_eq(Menu.party_point_limit(progress), v[1])


func test_m028_party_limits_by_level() -> void:
	var progress := Story.initial_progress(0, 0)
	for v in [[3420,19,4], [3800,20,5], [14820,39,5], [15600,40,6], [95060,98,8], [97020,99,10]]:
		progress.parameter.standardProgressPoints = v[0]
		assert_eq(Menu.standard_level(progress), v[1])
		assert_eq(Menu.party_point_limit(progress), v[2])


func test_m030_m031_party_removal() -> void:
	for index in 4:
		var progress := {"monsters": [_member(0), _member(1), _member(2), _member(3)], "partyOrder": [0,1,2]}
		if index == 3:
			assert_eq(Menu.leave_party(progress, index), Menu.PartyChange.INVALID_DATA)
			assert_push_error("要离开的成员不在当前出战队伍中")
		else:
			assert_eq(Menu.leave_party(progress, index), Menu.PartyChange.CHANGED)
		assert_eq(progress.partyOrder, [[1,2],[0,2],[0,1],[0,1,2]][index])


func test_m037_m153_protect_active_member() -> void:
	var progress := {"monsters": [_member(49, 10), _member(49, 11)], "partyOrder": [0]}
	assert_eq(Menu.discard_party_member(progress, 1), Menu.Discard.DISCARDED)
	assert_eq(progress.monsters, [_member(49, 10)])
	assert_eq(Menu.discard_party_member(progress, 0), Menu.Discard.IN_PARTY)
	assert_eq(progress.monsters, [_member(49, 10)])


func test_m042_m043_equip_inventory_guard() -> void:
	var catalog := AssetCatalog.load_gameplay_catalog()
	for v in [[2000,1], [1000,1], [2000,0]]:
		var progress := Story.initial_progress(0, 0)
		progress.monsters = [_member(49)]
		progress.monsters[0].nickname = 0
		assert_eq(Menu.native_member_details(progress, catalog, 0).ball.percentages, [0,0,0,0])
		progress.inventory = {str(v[0]): v[1]}
		var result := Menu.equip_party_member(progress, catalog, 0, v[0])
		if v == [2000,1]:
			assert_eq(result.status, Menu.PartyChange.CHANGED)
			assert_eq(progress.monsters[0].nativeArguments[3], 0)
			# Item_datBasic(2,0) 的第 10 槽为 5，Ball_stdBasic:149 加到攻击修正。
			assert_eq(Menu.native_member_details(progress, catalog, 0).ball.percentages, [5,0,0,0])
			assert_eq(progress.inventory, {})
		else:
			assert_push_error("该装备不在可用背包中")
			assert_eq(result.status, Menu.PartyChange.INVALID_DATA)
			assert_eq(progress.monsters[0].nativeArguments[3], -1)
			assert_eq(progress.inventory, {str(v[0]): v[1]})


func test_m044_m046_unequip_and_capacity() -> void:
	var catalog := AssetCatalog.load_gameplay_catalog()
	var progress := Story.initial_progress(0, 0)
	progress.monsters = [_member(49)]
	progress.monsters[0].nativeArguments[3] = 7
	progress.itemCapacity = [1,1,1,1,1,1]
	progress.inventory = {"2000": 1}
	assert_eq(Menu.unequip_party_member(progress, catalog, 0).status, Menu.PartyChange.EQUIPMENT_BAG_FULL)
	assert_eq(progress.monsters[0].nativeArguments[3], 7)
	assert_eq(progress.inventory, {"2000": 1})
	progress.inventory.clear()
	assert_eq(Menu.unequip_party_member(progress, catalog, 0).status, Menu.PartyChange.CHANGED)
	assert_eq(progress.monsters[0].nativeArguments[3], -1)
	assert_eq(progress.inventory, {"2007": 1})
	assert_eq(Menu.unequip_party_member(progress, catalog, 0).status, Menu.PartyChange.INVALID_DATA)
	assert_push_error("成员没有有效装备索引")
	assert_eq(progress.inventory, {"2007": 1})


func test_m021_invalid_members_cannot_join() -> void:
	var catalog := _catalog()
	var progress := {"monsters": [null, {}], "partyOrder": []}
	for i in 2:
		assert_eq(Menu.join_party(progress, catalog, i), Menu.PartyChange.INVALID_DATA)
		assert_push_error(["要组队的成员不存在", "成员原始参数不可用"][i])
		assert_eq(progress.partyOrder, [])


func test_m029_local_island_win_counts_before_sync() -> void:
	var transaction := preload("res://game/save/island_progress_transaction/island_progress_transaction.gd")
	var progress := Story.initial_progress(0, 0)
	progress.parameter.standardProgressPoints = 3795
	assert_eq(Menu.party_point_limit(progress), 4)
	transaction.record_local_win(progress.parameter)
	assert_eq(progress.parameter.standardProgressPoints, 3800)
	assert_eq(progress.parameter.islandLocalWins, 1)
	assert_eq(Menu.party_point_limit(progress), 5)


func test_m152_m154_m155_awakened_and_active_removal() -> void:
	var active := _member(49, 10)
	var spare := _member(49, 11)
	spare.nativeArguments[2] = 1
	var progress := {"monsters":[spare], "partyOrder":[]}
	assert_eq(Menu.discard_party_member(progress, 0), Menu.Discard.DISCARDED)
	assert_eq(progress.monsters, [])
	progress.monsters = [active,spare]
	progress.partyOrder = [0]
	assert_eq(Menu.discard_party_member(progress, 1), Menu.Discard.DISCARDED)
	assert_eq(progress.monsters, [active])
	assert_eq(progress.partyOrder, [0])
	assert_eq(Story.remove_monster_at(progress, 0), active)
	assert_eq(progress.monsters, [])
	assert_eq(progress.partyOrder, [])


## Ball_bagSort:34–59、194–250。空槽整理后移至紧凑数组以外，不占实际容量。
func test_m149_grade_precedes_species_and_compacts_gaps() -> void:
	var store := preload("res://game/save/save_data/save_data.gd")
	var catalog := _catalog()
	catalog.monster(1).attribute_entry = 2
	catalog.monster(2).attribute_entry = 1
	var a := _member(1, 10)
	var b := _member(2, 12)
	var progress := {"monsterCapacity": 3, "monsters": [a, {}, b], "partyOrder": [2]}
	assert_true(store.sort_monsters(progress, catalog))
	assert_eq(progress.monsters, [b, a])
	assert_true(is_same(progress.monsters[0], b))
	assert_eq(progress.partyOrder, [0])
	assert_eq(progress.monsterCapacity, 3)


func test_m150_same_grade_orders_by_definition_not_level() -> void:
	var store := preload("res://game/save/save_data/save_data.gd")
	var catalog := _catalog()
	catalog.monster(2).attribute_entry = 1
	for pair in [[1,99], [99,1]]:
		var a := _member(2, pair[0])
		var b := _member(1, pair[1])
		var progress := {"monsters": [a, b]}
		assert_true(store.sort_monsters(progress, catalog))
		assert_eq(progress.monsters, [b, a])
		assert_false(progress.has("partyOrder"))


func test_m151_party_members_keep_identity_and_order() -> void:
	var store := preload("res://game/save/save_data/save_data.gd")
	var catalog := _catalog()
	var progress := {"monsters": [_member(3), _member(2), _member(1)], "partyOrder": [0,1,2]}
	for i in 3:
		progress.monsters[i].nickname = i + 1
	var before := store.party_monsters(progress)
	assert_true(store.sort_monsters(progress, catalog))
	assert_eq(progress.partyOrder, [2,1,0])
	var after := store.party_monsters(progress)
	for i in 3:
		assert_true(is_same(before[i], after[i]))
		assert_eq(after[i].nickname, i + 1)
	assert_true(store.sort_monsters(progress, catalog))
	assert_eq(progress.partyOrder, [2,1,0])


func test_invalid_sort_does_not_change_party_or_storage() -> void:
	var store := preload("res://game/save/save_data/save_data.gd")
	for order in [[0,1],[3],[1,1],[0,-1]]:
		var progress := {"monsters": [{}, _member(3), _member(1)], "partyOrder": order}
		var before := progress.duplicate(true)
		assert_false(store.sort_monsters(progress, _catalog()))
		assert_eq(progress, before)
	var invalid := {"monsters":[_member(2), _member(99), _member(1)], "partyOrder":[0]}
	var snapshot := invalid.duplicate(true)
	assert_false(store.sort_monsters(invalid, _catalog()))
	assert_eq(invalid, snapshot)


func test_m018_m019_confirm_and_cancel_pending_allocations() -> void:
	for apply in [true, false]:
		var menu := preload("res://game/menu/screen/menu/menu.tscn").instantiate()
		add_child_autofree(menu)
		var progress := Story.initial_progress(0, 0)
		progress.parameter.development.allocated = [1,2,3]
		progress.parameter.development.points = 5 if apply else 9
		menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
		menu.status_navigation_open = true
		menu.status_allocation_open = true
		menu.pending_status_allocation.assign([2,1,0] if apply else [1,2,3])
		var status := menu.get_node("status")
		var transition := menu.get_node("status_confirmation/WindowFrame/AnimationPlayer")
		status.handle_key("Escape")
		transition.advance(1.0)
		if apply:
			status.handle_key("ArrowLeft")
		status.handle_key("Enter")
		transition.advance(1.0)
		var development: Dictionary = menu.story_runtime.progress.parameter.development
		assert_eq(menu.pending_status_allocation, [0,0,0])
		assert_eq(development.allocated, [3,3,3] if apply else [1,2,3])
		assert_eq(development.points, 2 if apply else 9)


## Ball_stdDels:21–52。移植存档中原版 1049 表示为基础物种 49、觉醒档 1。
func test_m152_m155_remove_first_eligible_species() -> void:
	var active := _member(49, 10)
	var spare := _member(49, 11)
	spare.nativeArguments[2] = 1
	var progress := {"monsters":[spare], "partyOrder":[]}
	assert_true(Story.remove_monster_by_species(progress, 49))
	assert_eq(progress.monsters, [])
	progress.monsters = [active]
	progress.partyOrder = [0]
	assert_false(Story.remove_monster_by_species(progress, 49))
	assert_eq(progress.monsters, [active])
	progress.monsters.append(spare)
	assert_true(Story.remove_monster_by_species(progress, 49))
	assert_eq(progress.monsters, [active])
	assert_eq(progress.partyOrder, [0])
	assert_true(Story.remove_monster_by_species(progress, 49, true))
	assert_eq(progress.monsters, [])
	assert_eq(progress.partyOrder, [])


func test_unrelated_extended_species_survives_native_removal() -> void:
	var custom := _member(1049)
	var progress := {"monsters":[custom, _member(49), _member(3)], "partyOrder":[2]}
	assert_true(Story.remove_monster_by_species(progress, 49))
	assert_eq(progress.monsters, [custom, _member(3)])
	assert_eq(progress.partyOrder, [1])
	assert_false(Story.remove_monster_by_species(progress, 49))
