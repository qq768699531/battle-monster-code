extends "res://tests/unit/gut_case.gd"

const Bag = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const Grant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")


## Item_bagIndex:11–112。两格内容相同时仍按记录引用定位。
func test_slot_identity_rejects_copies() -> void:
	var first := {"id": 3001, "quantity": 4}
	var last := first.duplicate()
	var slots := [first, {}, last]
	assert_eq(Bag.row_index(slots, first), 0)
	assert_eq(Bag.row_index(slots, last), 2)
	assert_eq(Bag.row_index(slots, null), -1)
	assert_eq(Bag.row_index(slots, first.duplicate()), -1)
	assert_false(Bag.transfer_to_slots(slots, first))
	assert_eq(first.quantity, 4)


## Item_stdAdd:106–117,198–246,479–494。先补现有堆，再按空位顺序转入。
func test_partial_transfer_preserves_source() -> void:
	var slots := [{"id": 3001, "quantity": 98}]
	var source := {"id": 3001, "quantity": 3}
	assert_false(Bag.transfer_to_slots(slots, source))
	assert_eq(slots, [{"id": 3001, "quantity": 99}])
	assert_eq(source, {"id": 3001, "quantity": 2})
	assert_false(Bag.transfer_to_slots(slots, source))
	assert_eq(source.quantity, 2)
	for previous in [0, 98]:
		slots = [{}, {}] if previous == 0 else [{}, {"id": 3001, "quantity": 98}]
		source = {"id": 3001, "quantity": 101 - previous}
		assert_true(Bag.transfer_to_slots(slots, source))
		assert_true(source.is_empty())
		assert_eq([slots[0].quantity, slots[1].quantity], [99, 2] if previous == 0 else [2, 99])


## Item_stdDels:29–40,218–232。按尾部优先、不排序，未满足的扣除量返回调用方。
func test_tail_first_deduction_returns_shortfall() -> void:
	for sample in [[2, 4, 1, 0], [5, 2, 0, 0], [8, 0, 0, 1]]:
		var slots := [{"id": 3001, "quantity": 4}, {"id": 3002, "quantity": 1},
			{"id": 3001, "quantity": 3}]
		assert_eq(Bag.take_from_slots(slots, 3001, sample[0]), sample[3])
		assert_eq(slots[1], {"id": 3002, "quantity": 1})
		for i in [0, 2]:
			var count: int = sample[1 if i == 0 else 2]
			assert_eq(slots[i], {} if count == 0 else {"id": 3001, "quantity": count})


## Item_stdAddEx:63–67 在部分转入前预检，交易消费同样必须足量。
func test_public_grants_and_consumption_remain_atomic() -> void:
	var state := Story.initial_progress(0, 0)
	state.itemCapacity = [1, 1, 1, 1, 1, 1]
	state.inventory = {"03001": 98, "1001": 1}
	var record := Fixtures.item({"id": 3001, "type": 3, "index": 1})
	var before: Dictionary = state.inventory.duplicate()
	assert_eq(Grant.item_result(state, 3001, 3, record).status, Grant.ItemStatus.FULL)
	assert_eq(state.inventory, before)
	var story := Story.new(null, state, preload("res://game/field/runtime/story_battle/story_battle.gd"))
	assert_false(story.consume_items({1001: 1, 3001: 99}))
	assert_eq(story.progress.inventory, before)
	assert_true(story.consume_item(3001, 1))
	assert_eq(story.progress.inventory, {"03001": 97, "1001": 1})
	story.dispose()
