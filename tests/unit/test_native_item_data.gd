extends "res://tests/unit/gut_case.gd"

const Bag = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")


## D014。Item_datBasic:34–43 按类型选表并取末三位，Item_datBuff:32–34 限制组号范围。
func test_native_item_group_lookup_boundaries() -> void:
	const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
	var catalog := Fixtures.data({"items": [
		{"id": 4001, "type": 4, "index": 1, "purchase_price": 52},
		{"id": 1000, "type": 1, "index": 0, "purchase_price": 11},
		{"id": 4000, "type": 4, "index": 0, "purchase_price": 51},
	]})
	for sample in [[1000, 1, 0, 11], [4000, 4, 0, 51], [4001, 4, 1, 52]]:
		var id: int = sample[0]
		assert_eq([ItemKind.kind_of(id), ItemKind.index_of(id)], [sample[1], sample[2]])
		assert_eq(ItemKind.id_of(sample[1], sample[2]), id)
		var item := catalog.item(id)
		assert_not_null(item)
		assert_eq([item.type, item.index, item.purchase_price], [sample[1], sample[2], sample[3]])
	for missing in [1001, 4002, 7000]:
		assert_null(catalog.item(missing))
	var progress := {"inventory": {"1000": 1, "4000": 2, "4001": 3}}
	var books := Bag.rows_for_bag(progress, catalog, Bag.Bag.SKILL_BOOKS)
	var items := Bag.rows_for_bag(progress, catalog, Bag.Bag.ITEMS)
	assert_eq(books.size(), 2)
	assert_eq(items.size(), 1)
	assert_eq(items[0].id, 1000)
	var ids := books.map(func(row): return row.id)
	ids.sort()
	assert_eq(ids, [4000, 4001])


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
