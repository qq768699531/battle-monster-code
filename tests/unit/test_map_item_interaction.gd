extends "res://tests/unit/gut_case.gd"

const MapItem = preload("res://game/field/runtime/map_item_interaction/map_item_interaction.gd")
const FieldActors = preload("res://game/field/runtime/field_actors/field_actors.gd")
const Drop = MapItem.GatherDrop
const FieldAction = preload("res://game/field/runtime/field_action/field_action.gd")

class HarvestActors extends Node2D:
	func react_at(_tile: Vector2i, _from: int, _to: int) -> bool:
		return true


class HarvestField extends "res://game/field/runtime/field_runtime/field_runtime.gd":
	func _refresh() -> void:
		pass


class Rolls extends RefCounted:
	var values: Array[int]
	var limits: Array[int] = []

	func _init(sequence: Array[int]) -> void:
		values = sequence

	func next(limit: int) -> int:
		limits.append(limit)
		return values.pop_front()


func test_harvest_rolls_match_native_branches() -> void:
	var empty: Rolls = Rolls.new([80])
	assert_eq(MapItem.gather_drop(MapItem.Kind.ORE, empty.next).status, Drop.Status.EMPTY)
	assert_eq(empty.limits, [100])
	var ore: Rolls = Rolls.new([79, 76, 2, 3])
	_assert_item(MapItem.gather_drop(MapItem.Kind.ORE, ore.next), 3026, 4)
	assert_eq(ore.limits, [100, 100, 3, 4])
	var tree: Rolls = Rolls.new([0, 0, 0, 1])
	_assert_item(MapItem.gather_drop(MapItem.Kind.TREE, tree.next), 3027, 2)
	assert_eq(tree.limits, [100, 100, 3, 2])
	var consumable: Rolls = Rolls.new([0, 77, 10, 1])
	_assert_item(MapItem.gather_drop(MapItem.Kind.TREE, consumable.next), 1037, 2)
	var last_consumable: Rolls = Rolls.new([0, 96, 0, 0])
	_assert_item(MapItem.gather_drop(MapItem.Kind.ORE, last_consumable.next), 1001, 1)
	var rare: Rolls = Rolls.new([0, 97, 2])
	_assert_item(MapItem.gather_drop(MapItem.Kind.ORE, rare.next), 7006, 1)
	assert_eq(rare.limits, [100, 100, 3])


func _assert_item(drop: Drop, item_id: int, quantity: int) -> void:
	assert_eq(drop.status, Drop.Status.ITEM)
	assert_eq([drop.id, drop.count], [item_id, quantity])


func test_harvest_hits_request_matching_sounds() -> void:
	var field := HarvestField.new()
	autofree(field)
	field._actors = HarvestActors.new()
	field.add_child(field._actors)
	watch_signals(field)
	for kind: int in [MapItem.Kind.ORE, MapItem.Kind.TREE]:
		field._harvest = {"kind": kind, "tile": Vector2i.ZERO, "facing": Vector2i.DOWN,
			"from_action": 0}
		field._map_harvest_hit(false)
		field._map_harvest_hit(false)
	assert_signal_emit_count(field, "effect_requested", 4, "每次命中各播放一次音效")
	assert_eq(get_signal_parameters(field, "effect_requested", 0), [127])
	assert_eq(get_signal_parameters(field, "effect_requested", 1), [127])
	assert_eq(get_signal_parameters(field, "effect_requested", 2), [126])
	assert_eq(get_signal_parameters(field, "effect_requested", 3), [126])


func test_kind_of_matches_native_hit_set() -> void:
	assert_eq([MapItem.kind_of(152, false), MapItem.kind_of(176, false), MapItem.kind_of(166, false)],
		[MapItem.Kind.ORE, MapItem.Kind.CHEST, MapItem.Kind.GLOW],
		"宽物件 152／宝箱 176／发光石 166 在任意地图组都按原生命中集合分派")
	assert_eq([MapItem.kind_of(0, true), MapItem.kind_of(5, true), MapItem.kind_of(10, true)],
		[MapItem.Kind.TREE, MapItem.Kind.TREE, MapItem.Kind.TREE],
		"树只在第 0 组地图可交互（Map_objCREATE 只对第 0 组置 active_state = 3）")
	assert_eq([MapItem.kind_of(0, false), MapItem.kind_of(164, true), MapItem.kind_of(-1, true)],
		[MapItem.Kind.NONE, MapItem.Kind.NONE, MapItem.Kind.NONE],
		"非第 0 组的树帧、传送门帧与空格都不参与物品交互")


func test_reaction_action_follows_facing() -> void:
	assert_eq([MapItem.reaction_action(Vector2i.DOWN), MapItem.reaction_action(Vector2i.UP)],
		[MapItem.ORE_REACTION_VERTICAL, MapItem.ORE_REACTION_VERTICAL],
		"上下方向交互播 153（原生 case 3）")
	assert_eq([MapItem.reaction_action(Vector2i.RIGHT), MapItem.reaction_action(Vector2i.LEFT)],
		[155, 154], "原生 `Field_Hero_procCurr`：面向右 → 155，面向左 → 154")


## 树受击摇摆帧：0／5／10 三组基础帧各自映射到 1–4／6–9／11–14（下、上、左、右）。
func test_tree_reaction_mapping() -> void:
	assert_eq([MapItem.tree_reaction_action(0, Vector2i.DOWN),
		MapItem.tree_reaction_action(0, Vector2i.UP),
		MapItem.tree_reaction_action(0, Vector2i.LEFT),
		MapItem.tree_reaction_action(0, Vector2i.RIGHT)], [1, 2, 3, 4], "帧 0 的四个方向")
	assert_eq([MapItem.tree_reaction_action(5, Vector2i.DOWN),
		MapItem.tree_reaction_action(5, Vector2i.RIGHT)], [6, 9], "帧 5：下=6、右=9")
	assert_eq([MapItem.tree_reaction_action(10, Vector2i.UP),
		MapItem.tree_reaction_action(10, Vector2i.LEFT)], [12, 13], "帧 10：上=12、左=13")
	assert_eq(MapItem.tree_reaction_action(20, Vector2i.DOWN), 0, "非树基础帧没有摇摆映射")


## 交互命中是像素级（`Object_objHIT`）：主角位置是连续浮点，不能取整成格子再找物体。
func test_object_hit_window_is_pixel_based() -> void:
	var hero := Vector2(168, 88)
	assert_true(FieldActors._facing_window(hero, Vector2(160, 88), FieldAction.Facing.LEFT),
		"面向左时左侧 8px 的物件命中（像素差）")
	assert_true(not FieldActors._facing_window(hero, Vector2(160, 88), FieldAction.Facing.RIGHT),
		"同一个物件在反方向不命中")
	assert_true(not FieldActors._facing_window(hero, Vector2(160, 79), FieldAction.Facing.LEFT),
		"横向前后看 |dy| ≤ 8，9px 不命中")
	assert_true(not FieldActors._facing_window(hero, Vector2(135, 88), FieldAction.Facing.LEFT),
		"纵深只到 32px，33px 不命中")
	assert_true(FieldActors._facing_window(hero, Vector2(168, 56), FieldAction.Facing.UP),
		"面向上的物件按 |dx| ≤ 8、上方 0..32px 命中")
	assert_true(not FieldActors._facing_window(hero, Vector2(168, 55), FieldAction.Facing.UP),
		"上方 33px 不命中")


## 两遍英雄动作、命中帧与次数上限取原生 active_state 规则，改动时这组断言会提醒同步文档。
func test_harvest_rhythm_constants() -> void:
	assert_eq(MapItem.HARVEST_SWINGS, 2, "一次采集播两遍英雄动作（计数 0 → 重播）")
	assert_eq([MapItem.harvest_limit(MapItem.Kind.ORE), MapItem.harvest_limit(MapItem.Kind.TREE)],
		[2, 2], "矿石 active_state 2、树 3 都是两次可得道具")
	assert_eq(MapItem.harvest_limit(MapItem.Kind.NONE), 0, "非采集种类没有收获上限")
	assert_eq(MapItem.MINE_HIT_FRAME, 6, "采矿动作在第 6 帧命中")


## 采集进行中主角动作被顶替（按移动键走／跑）就整场作废：原生的方向键无条件
## `Object_objANI(hero, 1／2)`，采集状态不跟着清掉就会被当成「一直在采集」，
## 之后每次按 OK 都被 `_start_map_harvest` 拒绝，只有换图才恢复。
func test_harvest_ends_when_hero_action_is_replaced() -> void:
	var harvest := {"action": FieldAction.Hero.MINE_ORE}
	assert_true(MapItem.harvest_continues(harvest, FieldAction.Hero.MINE_ORE),
		"主角还在播采矿动作，采集继续")
	assert_true(not MapItem.harvest_continues(harvest, FieldAction.Hero.WALK),
		"走路动作顶掉采集动作 → 这场采集作废")
	assert_true(not MapItem.harvest_continues({}, FieldAction.Hero.MINE_ORE),
		"没有进行中的采集时判据为假")
