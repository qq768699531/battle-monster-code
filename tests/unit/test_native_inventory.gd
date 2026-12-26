extends "res://tests/unit/gut_case.gd"

const Grant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const Bag = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Book = preload("res://game/collection/book_records/book_records.gd")


func _grant(progress: Dictionary, id: int, quantity: int) -> int:
	var record := ItemDefinition.new()
	record.id = id
	record.type = id / 1000
	record.index = id % 1000
	return Grant.item_result(progress, id, quantity, record, func(_kind, _effect): pass).status


func test_m140_expansion_is_immediate() -> void:
	for v in [[75,95], [90,100], [100,100]]:
		var progress := Story.initial_progress(0, 0)
		progress.monsterCapacity = v[0]
		assert_eq(_grant(progress, 7008, 1), Grant.ItemStatus.SUCCESS)
		assert_eq(progress.monsterCapacity, v[1])
		assert_false(progress.inventory.has("7008"))


## Item_stdMax:13–26，libjconvertor.so 偏移 0x9C0A8 处的表，第 10–17 项。
func test_m047_m048_item_limits() -> void:
	for v in [[1,99], [2,1], [3,99], [4,10], [5,1], [7,20]]:
		assert_eq(Bag.max_stack(v[0], 0), v[1])
	for index in range(19, 25):
		assert_eq(Bag.max_stack(1, index), 10)
	for index in [6, 7]:
		assert_eq(Bag.max_stack(7, index), 1)


func test_m117_m119_bag_types() -> void:
	for v in [[1,0], [2,1], [3,2], [4,3], [5,4], [6,5], [25,-1], [26,-1]]:
		assert_eq(Bag.bag_of(v[0], 1), v[1])
	for v in [[5,0], [6,4], [7,4], [8,0]]:
		assert_eq(Bag.bag_of(7, v[0]), v[1])


func test_m120_m122_occupied_slots() -> void:
	for v in [[4,100,false,2], [9,792,false,8], [9,793,true,9], [0,0,true,0]]:
		var progress := Story.initial_progress(0, 0)
		progress.itemCapacity = [1,1,v[0],1,1,1]
		progress.inventory = {"3001": v[1]} if v[1] > 0 else {}
		assert_eq(Grant.any_item_bag_full(progress), v[2])
		assert_eq(Bag.stack_slots(3, 1, v[1]), v[3])


func test_m123_any_full_bag() -> void:
	var progress := Story.initial_progress(0, 0)
	progress.itemCapacity = [1,1,1,1,1,1]
	progress.inventory = {}
	assert_false(Grant.any_item_bag_full(progress))
	for id in [1001, 2001, 3001, 4001, 5001, 6001]:
		progress.inventory = {str(id): 1}
		assert_true(Grant.any_item_bag_full(progress), str(id))


func test_m124_m138_full_but_stackable() -> void:
	for count in [1, 2, 3]:
		var progress := Story.initial_progress(0, 0)
		progress.itemCapacity = [1,1,1,1,1,1]
		progress.inventory = {"3001": 98}
		assert_true(Grant.any_item_bag_full(progress))
		assert_eq(_grant(progress, 3001, count), Grant.ItemStatus.SUCCESS if count == 1 else Grant.ItemStatus.FULL)
		assert_eq(progress.inventory["3001"], 99 if count == 1 else 98)


func test_m128_m129_stack_remainder() -> void:
	assert_true(Bag.fits_quantity(3001, 98, 100, 2))
	assert_false(Bag.fits_quantity(3001, 98, 101, 2))
	assert_true(Bag.fits_quantity(3001, 171, 126, 3))
	assert_false(Bag.fits_quantity(3001, 171, 127, 3))
	for v in [[4, {"3001":171, "3002":3}, 126], [2, {"3001":98}, 100]]:
		for extra in [0, 1]:
			var progress := Story.initial_progress(0, 0)
			progress.itemCapacity = [1,1,v[0],1,1,1]
			progress.inventory = v[1].duplicate()
			assert_eq(_grant(progress, 3001, v[2] + extra), Grant.ItemStatus.SUCCESS if extra == 0 else Grant.ItemStatus.FULL)
			if extra == 1:
				assert_eq(progress.inventory, v[1])


func test_m130_invalid_source() -> void:
	var progress := Story.initial_progress(0, 0)
	var before: Dictionary = progress.inventory.duplicate()
	assert_eq(_grant(progress, 3001, 0), Grant.ItemStatus.ERROR)
	assert_eq(Grant.item_result(progress, 3001, 1, null).status, Grant.ItemStatus.ERROR)
	assert_eq(progress.inventory, before)


func test_m137_book_discovered_on_grant() -> void:
	var progress := Story.initial_progress(0, 0)
	assert_false(Book.is_discovered(progress, "skills", 7))
	assert_eq(_grant(progress, 4007, 1), Grant.ItemStatus.SUCCESS)
	assert_true(Book.is_discovered(progress, "skills", 7))


func test_m141_auto_experience_is_permanent() -> void:
	var progress := Story.initial_progress(0, 0)
	for i in 2:
		assert_eq(_grant(progress, 7017, 1), Grant.ItemStatus.SUCCESS)
		assert_true(progress.parameter[Story.AUTO_EXPERIENCE_BONUS_KEY])
		assert_false(progress.inventory.has("7017"))


func test_m134_m136_virtual_rewards_bypass_full_bags() -> void:
	var story := Story.new(AssetCatalog, Story.initial_progress(0, 0),
		preload("res://game/field/runtime/story_battle/story_battle.gd"))
	story.notice_sink = func(_kind, _effect): pass
	story.cheats_enabled = true
	story.progress.parameter.moneyBalance = 100
	story.progress.itemCapacity = [0,0,0,0,0,0]
	story.progress.inventory = {}
	assert_true(Grant.any_item_bag_full(story.progress))
	for v in [[23000,1], [24000,1], [25000,65], [26000,7]]:
		assert_eq(story.network_buy_item(v[0], v[1]), Grant.ItemStatus.SUCCESS)
		assert_eq(story.progress.inventory, {})
		if v[0] < 25000:
			assert_eq([story.progress.parameter.level, story.progress.parameter.moneyBalance], [1, 100])
	assert_eq([story.progress.parameter.level, story.progress.parameter.moneyBalance], [2, 107])
	story.dispose()


func test_m051_m053_stack_occupancy() -> void:
	for v in [[1,98,0], [2,99,0], [3,99,1]]:
		var slots := [{"id":3001, "quantity":97}]
		var source := {"id":3001, "quantity":v[0]}
		assert_eq(Bag.transfer_to_slots(slots, source), v[2] == 0)
		assert_eq(slots[0].quantity, v[1])
		assert_eq(source.get("quantity", 0), v[2])
	for v in [[0,1,1], [1,1,1], [98,1,1], [99,1,2], [97,1,1], [97,2,1], [97,3,2]]:
		var progress := Story.initial_progress(0, 0)
		progress.itemCapacity = [1,1,2,1,1,1]
		progress.inventory = {"3001":v[0]} if v[0] else {}
		assert_eq(_grant(progress, 3001, v[1]), Grant.ItemStatus.SUCCESS)
		assert_eq(progress.inventory["3001"], v[0] + v[1])
		assert_eq(Grant.any_item_bag_full(progress), v[2] == 2)
	for other in [1001,3002]:
		var progress := Story.initial_progress(0, 0)
		progress.inventory = {"3001":1}
		assert_eq(_grant(progress, other, 1), Grant.ItemStatus.SUCCESS)
		assert_eq(progress.inventory, {"3001":1, str(other):1})


func test_m127_m132_aggregate_stacks() -> void:
	for v in [[0,101], [98,3]]:
		var progress := Story.initial_progress(0, 0)
		progress.itemCapacity = [1,1,3,1,1,1]
		progress.inventory = {"3002":7}
		if v[0]:
			progress.inventory["3001"] = v[0]
		assert_eq(_grant(progress, 3001, v[1]), Grant.ItemStatus.SUCCESS)
		assert_eq(progress.inventory, {"3001":101, "3002":7})
		assert_eq(Bag.stack_slots(3, 1, progress.inventory["3001"]), 2)
		assert_eq(_grant(progress, 3001, 1), Grant.ItemStatus.SUCCESS)
		assert_eq(progress.inventory.get("3001", 0), 102)
		assert_eq(progress.inventory.get("3002", 0), 7)
		assert_eq(progress.inventory.get("3003", 0), 0)


func test_m049_m050_capacity_per_bag() -> void:
	var story := Story.new(AssetCatalog, Story.initial_progress(0, 0),
		preload("res://game/field/runtime/story_battle/story_battle.gd"))
	for index in [0, 5]:
		for v in [[71,71], [72,72], [73,72]]:
			var capacities: Array[int] = [1,2,3,4,5,6]
			capacities[index] = v[0]
			story.item_inventory().set_capacities(capacities)
			var expected := [1,2,3,4,5,6]
			expected[index] = v[1]
			assert_eq(story.progress.itemCapacity, expected)
	var before: Array = story.progress.itemCapacity.duplicate()
	story.item_inventory().set_capacities([1,2,3,4,5,6,20])
	assert_push_error("物品袋容量数量无效")
	assert_eq(story.progress.itemCapacity, before)
	story.dispose()


class MaterialQuest:
	extends RefCounted

	func load_gameplay() -> GameplayData:
		return AssetCatalog.load_gameplay_catalog()

	func load_event(_id: int) -> Dictionary:
		return {"trigger":{"kind":"ITEM_COUNT", "arguments":[3001,3,0,0,0]}, "actions":[]}


func test_m139_reward_updates_both_material_goals() -> void:
	var story := Story.new(MaterialQuest.new(), Story.initial_progress(0, 0),
		preload("res://game/field/runtime/story_battle/story_battle.gd"))
	var notices := []
	story.notice_sink = func(kind, effect): notices.append([kind, effect.get("count", 0)])
	story.progress.quest = 7
	story.progress.cursor = 0
	story.progress.quests.slots[QuestLog.SLOT_FIRST_NORMAL] = {
		"marker": QuestLog.CONTEXT_NPC, "npc": 1, "quest": 46,
		"goal_kind": QuestTable.GOAL_MATERIAL, "goal_target": 1, "goal_count": 3, "progress": 0}
	story.cheats_enabled = true
	assert_eq(story.network_buy_item(3001, 2), Grant.ItemStatus.SUCCESS)
	assert_eq(story.progress.inventory.get("3001"), 2)
	assert_eq(story.quest_progress, 2)
	assert_eq(notices, [["item-obtained", 2], ["quest-progress", 2], ["quest-progress", 2]])
	story.dispose()


func test_m032_monster_capacity_limit() -> void:
	for v in [[79,99], [80,100], [81,100]]:
		var progress := Story.initial_progress(0, 0)
		progress.monsterCapacity = v[0]
		assert_eq(_grant(progress, 7008, 1), Grant.ItemStatus.SUCCESS)
		assert_eq(progress.monsterCapacity, v[1])


func test_m142_m143_item_definition_and_quantity() -> void:
	var progress := Story.initial_progress(0, 0)
	progress.inventory = {}
	var definition := AssetCatalog.load_gameplay_catalog().item(3001)
	var row := Bag.item_row(definition)
	assert_eq([row.type, row.index], [3,1])
	assert_eq(Grant.item_result(progress, 3001, 5, definition, func(_kind, _effect): pass).status,
		Grant.ItemStatus.SUCCESS)
	assert_eq(progress.inventory, {"3001": 5})
	assert_eq(Grant.item_result(progress, 3002, 5, definition).status, Grant.ItemStatus.ERROR)
	assert_eq(progress.inventory, {"3001": 5})


func test_m054_m144_m145_material_deductions() -> void:
	for v in [[2,1,0], [3,0,0], [4,0,1]]:
		var slots := [{"id":3001, "quantity":3}]
		assert_eq(Bag.take_from_slots(slots, 3001, v[0]), v[2])
		assert_eq(slots[0].get("quantity", 0), v[1])
		assert_eq(slots[0].is_empty(), v[1] == 0)
	var menu := preload("res://game/menu/screen/menu_model/menu_model.gd")
	for v in [[3,2,1], [3,3,0], [7,2,5], [7,5,2]]:
		var progress := {"inventory": {"3001": v[0], "3002": 1}}
		var result := menu.discard_inventory_item(progress, {"id": 3001}, v[1])
		assert_true(result.ok)
		assert_eq(progress.inventory.get("3001", 0), v[2])
		assert_eq(progress.inventory.has("3001"), v[2] > 0)
		assert_eq(progress.inventory["3002"], 1)


class GradeNotices:
	extends Control

	var messages: Array[String] = []

	func push(_icon: int, text: String) -> void:
		messages.append(text)


## Ball_stdGradeINDEX:6–30，libjconvertor.so:0x9C208 为 #CB，0x9C20C 为 #CA。
func test_m156_obtained_monster_grade_notice() -> void:
	var stack := preload("res://engine/ui/message_stack/message_stack.gd")
	var previous: Node = stack.active
	var collector := GradeNotices.new()
	add_child_autofree(collector)
	stack.active = collector
	var base := stack.resolve(Msg.SOURCE, Msg.Id.MONSTER_OBTAINED, ["毛球兽"])
	var tags := ["#CA","#CB","#CC","#CD","#CE","#CF",""]
	for grade in tags.size():
		Grant.push_monster("毛球兽", grade, 0, 1)
		assert_eq(collector.messages.back(), tags[grade] + base)
	stack.active = previous
