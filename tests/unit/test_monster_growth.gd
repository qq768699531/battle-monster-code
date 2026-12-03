extends "res://tests/unit/gut_case.gd"

const Growth = preload("res://game/growth/monster_growth/monster_growth.gd")
const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")


func test_default_enhancer_requirement_uses_injected_indexes() -> void:
	var species := MonsterDefinition.new()
	species.attribute_group = 4
	var item_indexes: Array[int] = [25, 26, 27, 30, 28, 29]
	var required: Dictionary = Growth.enhancer_requirement(species, 2, false, item_indexes)
	var expected_id: int = ItemKind.id_of(ItemKind.Kind.CONSUMABLE, 30)
	assert_eq(required, {"id": expected_id, "count": 3},
		"强化剂按物种属性组读取注入的内容定义号")
	assert_true(Growth.is_ready({expected_id: 3}, species, 2, false, item_indexes),
		"持有该组默认强化剂足量时可以强化")
	assert_false(Growth.is_ready({expected_id: 2}, species, 2, false, item_indexes),
		"数量不足时不能强化")


func test_failed_enchant_locks_current_brain_and_success_increases_it() -> void:
	var monster := {"brainCurrent": 7, "brainLimit": 99}
	Growth.apply_brain(monster, false)
	assert_eq(monster["brainLimit"], 7)
	var other := {"brainCurrent": 7, "brainLimit": 99}
	Growth.apply_brain(other, true)
	assert_eq(other["brainCurrent"], 8)
