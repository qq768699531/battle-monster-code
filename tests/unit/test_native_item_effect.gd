extends "res://tests/unit/gut_case.gd"

const Traits = preload("res://game/monsters/monster_traits/monster_traits.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")


func _item(id: int) -> Dictionary:
	return {"id": id, "type": id / 1000, "index": id % 1000, "quantity": 1}


func _saved_progress(progress: Dictionary) -> Dictionary:
	var directory := "user://native-item-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var store := preload("res://engine/data/save_store/save_store.gd").new(directory,
		Callable(Story, "initial_progress"), Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.check_storage(), OK)
	assert_eq(store.save(0, progress), OK)
	var saved := store.load_slot(0)
	_cleanup(directory)
	return saved.progress


func test_m014_m015_hp_and_m081_sp_restoration() -> void:
	assert_eq(ItemEffect.restored(101, 20, 3, 25), 48)
	assert_eq(ItemEffect.restored(101, 20, -21, 0), 0)
	assert_eq(ItemEffect.restored(101, 20, 82, 0), 101)
	assert_eq(ItemEffect.restored(13, 2, 1, 50), 9)


func test_m020_repeated_ability_refund() -> void:
	var item := _item(7015)
	var development := {"allocated": [3,5,7], "points": 2}
	item.parameter = {"development": development}
	for i in 2:
		assert_true(ItemEffect.apply({}, item).ok)
		assert_eq(development, {"allocated": [0,0,0], "points": 17})


func test_m063_m064_clear_all_skills() -> void:
	var catalog := AssetCatalog.load_gameplay_catalog()
	var progress := Story.initial_progress(0, 0)
	progress.monsters = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 1,
		"passiveSlots": [[3,1],[0,0],[0,0],[0,0],[0,0],[9,2]]}]
	progress.inventory = {"7021": 2}
	var before: Array = Menu.native_member_details(progress, catalog, 0).ball.passives
	assert_eq(Menu.use_item(progress, catalog, 7021, 0).code, 29)
	var saved := _saved_progress(progress)
	assert_eq(saved.inventory, {"7021": 1})
	assert_eq(saved.monsters[0].passiveSlots, [[0,0],[0,0],[0,0],[0,0],[0,0],[0,0]])
	var after: Array = Menu.native_member_details(saved, catalog, 0).ball.passives
	assert_ne(before, after)
	assert_true(after.all(func(value: int) -> bool: return value == 0))
	var subject := {"hp": 1, "passive_slots": [[3,1],[0,0],[0,0],[0,0],[0,0],[9,2]]}
	for i in 2:
		var result := ItemEffect.apply(subject, _item(7021))
		assert_eq(result.code, 29 if i == 0 else 30)
		assert_eq(result.consumed, i == 0)
		assert_eq(subject.passive_slots, [[0,0],[0,0],[0,0],[0,0],[0,0],[0,0]])


func test_m065_m066_bonus_duration() -> void:
	var progress := Story.initial_progress(0, 0)
	progress.inventory = {"7018":2}
	var applied := Menu.use_item(progress, AssetCatalog.load_gameplay_catalog(), 7018, -1)
	assert_eq(applied.code, 28)
	var saved := _saved_progress(progress)
	assert_eq(saved.inventory, {"7018":1})
	assert_eq(Story.exp_bonus_remaining(saved.parameter), 3600000)
	for duration in [0, 1, 3599999]:
		var item := _item(7018)
		item.parameter = {Story.EXP_BONUS_KEY: duration}
		var result := ItemEffect.apply({}, item)
		assert_eq(result.code, 28 if duration == 0 else 36)
		assert_eq(result.consumed, duration == 0)
		assert_eq(Story.exp_bonus_remaining(item.parameter), 3600000 if duration == 0 else duration)


func test_m067_down_target() -> void:
	var subject := {"hp": 0, "max_hp": 100}
	var potion := _item(1000)
	potion.detail_slots = AssetCatalog.load_gameplay_catalog().item(1000).detail_slots
	var result := ItemEffect.apply(subject, potion)
	assert_eq(result.code, 35)
	assert_false(result.consumed)
	assert_eq(subject.hp, 0)


func test_m068_m069_super_food() -> void:
	for v in [[30,0,140], [31,0,70], [30,8,148], [31,8,78]]:
		var passives := []
		passives.resize(66)
		passives.fill(0)
		passives[21] = v[1]
		var subject := {"hp": 1, "food": v[0], "feel": 0, "passives": passives}
		var result := ItemEffect.apply(subject, _item(7020))
		assert_eq([result.code, subject.feel, subject.food], [15, v[2], 100])


func test_m070_food_awakens_and_consumes() -> void:
	var progress := Story.initial_progress(0, 0)
	progress.monsters = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 1, "feel": 859, "food": 30}]
	progress.inventory = {"7020": 1}
	var result := Menu.use_item(progress, AssetCatalog.load_gameplay_catalog(), 7020, 0)
	assert_true(result.ok, str(result))
	var member: Dictionary = progress.monsters[0]
	assert_eq([member.feel, member.food, member.nativeArguments[2]], [0, 100, 1])
	assert_false(progress.inventory.has("7020"))
	var saved := _saved_progress(progress)
	var reloaded: Dictionary = saved.monsters[0]
	assert_eq([reloaded.feel, reloaded.food, reloaded.nativeArguments[2]], [0, 100, 1])
	assert_false(saved.inventory.has("7020"))


func test_m071_m072_attribute_food() -> void:
	for v in [[1031,1], [1032,0], [1033,4], [1034,2], [1035,3], [1036,5]]:
		for meal in [[30,v[1],30,15], [31,v[1],10,15], [30,(v[1] + 1) % 6,5,16]]:
			var subject := {"hp": 1, "food": meal[0], "feel": 0, "attribute": meal[1]}
			var result := ItemEffect.apply(subject, _item(v[0]))
			assert_eq([subject.feel, subject.food, result.code], [meal[2], 100, meal[3]], str(v))


func test_m073_feed_until_full() -> void:
	var subject := {"hp": 1, "food": 99}
	for code in [17, 18]:
		var result := ItemEffect.apply(subject, _item(1037))
		assert_eq([subject.food, result.code], [100, code])


func test_m074_m077_nickname_bias() -> void:
	for neutral in [0, 7, 255]:
		assert_eq(Traits.nickname_bias_row(neutral), [0,0,0,0,0,0])
	for v in [[1,[1,-1,0,0,0,0]], [2,[-1,1,0,0,0,0]], [3,[0,0,1,-1,0,0]],
			[4,[0,0,-1,1,0,0]], [5,[0,0,0,0,-1,1]], [6,[0,0,0,0,1,-1]]]:
		assert_eq(Traits.nickname_bias_row(v[0]), v[1])


func test_m083_random_nickname() -> void:
	for v in [[0,0], [6,6], [7,0]]:
		var roll := func(limit: int) -> int: return v[0] % limit
		assert_eq(Traits.nickname_or_roll(-1, roll), v[1])


## Ball_stdUse:138–216，材料槽高字节为数量，低字节为材料索引。
func test_m057_m059_skill_book_materials() -> void:
	var catalog := AssetCatalog.load_gameplay_catalog()
	for v in [[0x0301,0,2,0,33], [0x0201,0x0202,2,1,33], [0x0201,0x0302,2,3,31]]:
		var item := _item(4003)
		item.detail_slots = [0,v[0],v[1]]
		var progress := Story.initial_progress(0, 0)
		progress.parameter.moneyBalance = 200
		progress.monsters = [{"nativeArguments": [49,5,0,-1,0],
			"passiveSlots": [[0,1],[0,0],[0,0],[0,0],[0,0],[0,0]]}]
		progress.inventory = {"4003":1, "3001":v[2]}
		if v[3] > 0:
			progress.inventory["3002"] = v[3]
		var before: Dictionary = progress.inventory.duplicate()
		var result := Menu.mix_item(progress, item, 0, catalog)
		assert_eq(result.code, v[4], str(v))
		assert_eq(progress.monsters[0].passiveSlots[1], [3,1] if v[4] == 31 else [0,0])
		assert_eq(progress.inventory, {} if v[4] == 31 else before)


func test_m061_passive_change_clamps_each_occupied_slot() -> void:
	var slots := [[4, 1], [5, 0], [6, 7], [0, 0], [0, 0], [7, 3]]
	for pair in [[0, -2], [1, 3], [2, 5], [5, -1], [-1, 3], [6, 1]]:
		ItemEffect.change_passive_level(slots, pair[0], pair[1])
	assert_eq(slots, [[4, 0], [5, 0], [6, 9], [0, 0], [0, 0], [7, 2]])


func test_m007_no_monster_no_awakening() -> void:
	var events := []
	var on_awaken := func(subject: Dictionary) -> String:
		events.append(subject)
		return ""
	for subject in [null, {}]:
		var result: Dictionary = ItemEffect.change_feel(subject, 100, on_awaken)
		assert_false(result.evolved)
	for gain in [1, 3]:
		var member := {"species": 49, "feel_state": 3, "feel": 998, "passive_slots": [[4, 1]]}
		var result: Dictionary = ItemEffect.change_feel(member, gain, on_awaken)
		assert_false(result.evolved)
		assert_eq(member.feel, 999)
		assert_eq(member.passive_slots, [[4, 1]])
	assert_true(events.is_empty())


func test_m060_m062_passive_upgrade_limit() -> void:
	var catalog := AssetCatalog.load_gameplay_catalog()
	for gain in [1, 2]:
		var slots := [[0,0],[0,0],[0,0],[0,0],[0,0],[1,8]]
		var progress := Story.initial_progress(0, 0)
		progress.monsters = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
			"nickname": 0, "experience": 0, "passiveSlots": slots}]
		var before: Array = Menu.native_member_details(progress, catalog, 0).ball.passives
		for index in [0, 5, 6]:
			ItemEffect.change_passive_level(slots, index, gain)
		assert_eq(slots, [[0,0],[0,0],[0,0],[0,0],[0,0],[1,9]])
		assert_ne(Menu.native_member_details(progress, catalog, 0).ball.passives, before)
	var subject := {"hp":1, "attribute":1, "passive_slots":[[0,0],[0,0],[0,0],[0,0],[0,0],[3,8]]}
	for i in 2:
		assert_eq(ItemEffect.apply(subject, _item(1019)).consumed, i == 0)
		assert_eq(subject.passive_slots[5], [3,9])
		assert_eq(subject.passive_slots[0], [0,0])


func test_m084_m085_last_skill_slot() -> void:
	var context := {"catalog": AssetCatalog.load_gameplay_catalog()}
	for full in [true, false]:
		var subject := {"hp":1, "feel_state":3,
			"passive_slots":[[0,1],[3,1],[6,1],[9,1],[12,1],[15,1] if full else [0,0]]}
		var before: Array = subject.passive_slots.duplicate(true)
		var result := ItemEffect.apply(subject, _item(4018), Callable(), context)
		assert_eq(result.code, 34 if full else 31)
		if full:
			assert_eq(subject.passive_slots, before)
		else:
			assert_eq(subject.passive_slots[5], [18,1])
