extends "res://tests/unit/gut_case.gd"

const FieldActor = preload("res://game/field/actors/actor/actor.gd")
const ActorScene = preload("res://game/field/actors/actor/actor.tscn")
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")
const NPC_WANDER_ACTION := 5


func _make_actor(start: Vector2, actor_id: int) -> FieldActor:
	var actor := ActorScene.instantiate() as FieldActor
	actor.position = start
	add_child_autofree(actor)
	actor.configure(actor_id)
	return actor


func _terrain() -> BattleMap:
	var map := BattleMap.new()
	var rows: Array = []
	for y: int in range(16):
		var row: Array = []
		row.resize(16)
		row.fill(0)
		row[5] = 1
		rows.append(row)
	assert_true(map.setup_terrain({"width_tiles": 16, "height_tiles": 16, "cell_flags": rows}))
	add_child_autofree(map)
	return map


func test_script_walk_bypasses_terrain_and_restores_mask_on_arrival_and_cancel() -> void:
	var actor := _make_actor(Vector2(24.0, 40.0), 0)
	actor.set_collision_map(_terrain())
	var original_mask := actor.collision_mask
	var destination := Vector2(152.0, 40.0)
	assert_true(actor.start_motion(1, {}, actor.position, destination, 80.0,
		FieldActorState.Action.SCRIPT_WALK))
	assert_eq(actor.collision_mask, original_mask & ~actor.TERRAIN_LAYER)
	for frame in range(150):
		await get_tree().process_frame
	assert_eq(actor.position, destination, "剧情目标移动应穿过地形到达目标")
	assert_eq(actor.collision_mask, original_mask, "正常到达后恢复原碰撞设置")
	assert_true(actor.start_motion(2, {}, actor.position, destination + Vector2(80.0, 0.0),
		80.0, FieldActorState.Action.SCRIPT_WALK))
	assert_eq(actor.collision_mask, original_mask & ~actor.TERRAIN_LAYER)
	assert_true(actor.cancel_motion(2))
	assert_eq(actor.collision_mask, original_mask, "取消剧情移动后恢复原碰撞设置")


func test_npc_wander_target_keeps_terrain_collision() -> void:
	var npc := _make_actor(Vector2(24.0, 40.0), 1)
	npc.set_collision_map(_terrain())
	var original_mask := npc.collision_mask
	assert_true(npc.start_motion(NPC_WANDER_ACTION, {}, npc.position,
		Vector2(152.0, 40.0), 80.0, NPC_WANDER_ACTION))
	assert_eq(npc.collision_mask, original_mask)
	for frame in range(90):
		await get_tree().process_frame
	assert_lt(npc.position.x, 80.0, "NPC 自主游走仍须被地形墙阻挡")
	assert_eq(npc.collision_mask, original_mask)
