extends "res://tests/unit/gut_case.gd"

const Bag = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")


## Item_datBasic:27–31，空输入不能留下上一件物品的数据。
func test_native_empty_item() -> void:
	assert_true(Bag.item_row(null).is_empty())
	var output := {"id": 1025, "detail_slots": [12]}
	assert_false(Bag.read_item_row(ItemDefinition.new(), null))
	assert_false(Bag.read_item_row(null, output))
	assert_true(output.is_empty())


## Item_datDetail:5–8。-1 不是 Godot 数组的倒数第一槽。
func test_native_item_detail_bounds() -> void:
	var entry := ItemDefinition.new()
	entry.detail_slots.resize(14)
	entry.detail_slots.fill(10)
	var original := entry.detail_slots.duplicate()
	var other := Bag.item_row(entry)
	for index: int in [-1, 0, 13, 14]:
		var row := {}
		assert_true(Bag.read_item_row(entry, row))
		var expected := original.duplicate()
		var valid := index in [0, 13]
		if valid:
			expected[index] = 12
		assert_eq(Bag.add_detail_value(row, index, 2), valid)
		assert_eq(row.detail_slots, expected)
		assert_eq(entry.detail_slots, original)
		assert_eq(other.detail_slots, original)
	assert_false(Bag.add_detail_value(null, 0, 2))
	assert_false(Bag.add_detail_value({}, 0, 2))
	var shared := {"detail_slots": entry.detail_slots}
	assert_true(Bag.add_detail_value(shared, 0, -3))
	assert_eq(shared.detail_slots[0], 7)
	assert_eq(entry.detail_slots, original)
