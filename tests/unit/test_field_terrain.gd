extends "res://tests/unit/gut_case.gd"

const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const ACTOR_SCENE = preload("res://game/field/actors/actor/actor.tscn")
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")


func _isolated_wall(map: BattleMap) -> Vector2i:
	for y in range(1, map.size_tiles.y - 1):
		for x in range(2, map.size_tiles.x - 2):
			var cell := Vector2i(x, y)
			if not map.terrain_blocked(cell):
				continue
			if map.terrain_blocked(cell + Vector2i.LEFT) or \
					map.terrain_blocked(cell + Vector2i.RIGHT) or \
					map.terrain_blocked(cell + Vector2i(-2, 0)) or \
					map.terrain_blocked(cell + Vector2i(2, 0)):
				continue
			return cell
	return Vector2i(-1, -1)


func _collision_mismatches(map: BattleMap) -> int:
	var mismatches := 0
	var layer := map.collision_layer()
	for y in range(-1, map.size_tiles.y + 1):
		for x in range(-1, map.size_tiles.x + 1):
			var cell := Vector2i(x, y)
			if map.terrain_blocked(cell) != (layer.get_cell_source_id(cell) != -1):
				mismatches += 1
	return mismatches


func test_all_map_collision_layers_match_terrain() -> void:
	var started := Time.get_ticks_msec()
	var slowest := 0
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map_ids: Array = AssetCatalog.map_scene_ids()
	var mismatches := 0
	var checked := 0
	for map_id: int in map_ids:
		var map_started := Time.get_ticks_msec()
		var scene := load(AssetCatalog.map_scene_path(map_id)) as PackedScene
		var map := scene.instantiate() as BattleMap
		if map == null:
			fail_test("Map %d has no BattleMap root" % map_id)
			continue
		if not map.setup(resources.load_map(map_id)):
			fail_test("Map %d rejected its terrain" % map_id)
			map.free()
			continue
		add_child(map)
		mismatches += _collision_mismatches(map)
		checked += 1
		map.free()
		slowest = maxi(slowest, Time.get_ticks_msec() - map_started)
	assert_eq(checked, map_ids.size())
	assert_eq(mismatches, 0)
	print("FIELD_TERRAIN maps=%d cell_mismatches=%d total_ms=%d slowest_ms=%d" %
		[checked, mismatches, Time.get_ticks_msec() - started, slowest])


func test_collision_follows_terrain_and_overlapping_rects() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map_data: Dictionary = resources.load_map(17)
	var scene := load(AssetCatalog.map_scene_path(17)) as PackedScene
	var map := scene.instantiate() as BattleMap
	assert_true(map.setup(map_data))
	var cell := _isolated_wall(map)
	assert_ne(cell, Vector2i(-1, -1))
	if cell == Vector2i(-1, -1):
		map.free()
		return
	var first := [17, cell.x, cell.y, 1, 1]
	var second := [17, cell.x, cell.y, 2, 1]
	map.set_move_rects([first, second])
	add_child_autofree(map)
	assert_eq(_collision_mismatches(map), 0)
	map.set_move_rects([second])
	assert_eq(_collision_mismatches(map), 0)
	map.set_move_rects([])
	assert_eq(_collision_mismatches(map), 0)
	map.collision_layer().erase_cell(cell)
	assert_true(map.setup(map_data))
	assert_eq(map.collision_layer().get_cell_source_id(cell), 0)
	assert_eq(_collision_mismatches(map), 0)
	assert_true(map.setup_terrain({"width_tiles": 1, "height_tiles": 1, "cell_flags": [[0]]}))
	assert_eq(_collision_mismatches(map), 0)
	assert_eq(map.collision_layer().get_cell_source_id(Vector2i(2, 0)), -1)


func test_airship_collision_matches_native_corner_boundaries() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map_data: Dictionary = resources.load_map(148)
	var scene := load(AssetCatalog.map_scene_path(148)) as PackedScene
	var map := scene.instantiate() as BattleMap
	assert_true(map.setup(map_data))
	add_child_autofree(map)
	for frame in range(3):
		await get_tree().physics_frame
	var query := PhysicsPointQueryParameters2D.new()
	query.collision_mask = 1
	var space := map.get_world_2d().direct_space_state
	for sample: Array in [
			[Vector2(239.5, 216.0), true],
			[Vector2(240.5, 216.0), false],
			[Vector2(248.0, 223.5), false],
			[Vector2(248.0, 224.5), true]]:
		query.position = sample[0]
		assert_eq(not space.intersect_point(query, 1).is_empty(), sample[1],
			"飞艇障碍边界应与原始 MDT 格子坐标一致")


func test_manual_motion_bypasses_real_map_terrain() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map_data: Dictionary = resources.load_map(17)
	var scene := load(AssetCatalog.map_scene_path(17)) as PackedScene
	var map := scene.instantiate() as BattleMap
	assert_true(map.setup(map_data))
	add_child_autofree(map)
	var cell := Vector2i(-1, -1)
	for y in range(1, map.size_tiles.y - 1):
		for x in range(2, map.size_tiles.x - 2):
			var candidate := Vector2i(x, y)
			if map.terrain_blocked(candidate) and not map.terrain_blocked(candidate + Vector2i.LEFT) \
					and not map.terrain_blocked(candidate + Vector2i.RIGHT) \
					and not map.terrain_blocked(candidate + Vector2i.UP) \
					and not map.terrain_blocked(candidate + Vector2i(-1, -1)) \
					and not map.terrain_blocked(candidate + Vector2i(1, -1)):
				cell = candidate
				break
		if cell.x >= 0:
			break
	assert_ne(cell, Vector2i(-1, -1), "map17 needs an obstacle with a clear side")
	if cell.x < 0:
		Engine.max_fps = previous_fps
		return
	var actor := ACTOR_SCENE.instantiate() as FieldActor
	actor.position = Vector2(cell.x * 16.0 - 24.0, cell.y * 16.0 + 8.0)
	add_child_autofree(actor)
	actor.configure(0)
	var state := {"direction": 32, "action": 0}
	assert_true(actor.start_continuous_motion(1, state, actor.position,
		Vector2.RIGHT, 80.0, FieldActorState.Action.WALK))
	for frame in range(150):
		await get_tree().process_frame
	assert_gt(actor.position.x, cell.x * 16.0 + 24.0, "manual motion passes a real terrain obstacle")
	assert_eq(state.action, FieldActorState.Action.WALK)
	assert_true(actor.cancel_motion(1))
	Engine.max_fps = previous_fps


func test_map17_terrain_and_runtime_rects() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var world := WorldResources.new()
	assert_true(world.initialize(AssetCatalog))
	var map_data: Dictionary = world.load_map(17)
	var scene := load(AssetCatalog.map_scene_path(17)) as PackedScene
	var map := scene.instantiate() as BattleMap
	assert_not_null(map)
	if map == null:
		Engine.max_fps = previous_fps
		return
	assert_true(map.setup(map_data))
	add_child_autofree(map)
	assert_eq(_collision_mismatches(map), 0)
	var cell := _isolated_wall(map)
	assert_ne(cell, Vector2i(-1, -1), "map17 needs a traversable test corridor")
	if cell == Vector2i(-1, -1):
		Engine.max_fps = previous_fps
		return
	var actor := ACTOR_SCENE.instantiate() as FieldActor
	actor.position = Vector2(cell.x * 16.0 - 24.0, cell.y * 16.0 + 8.0)
	add_child_autofree(actor)
	actor.configure(0)
	assert_true(actor.start_motion(1, {"direction": 32}, actor.position,
		Vector2(cell.x * 16.0 + 32.0, actor.position.y), 40.0))
	for frame in range(45):
		await get_tree().process_frame
	var blocked := actor.position.x
	assert_lt(blocked, cell.x * 16.0)
	map.set_move_rects([[17, cell.x, cell.y, 1, 1]])
	assert_true(actor.start_continuous_motion(2, {"direction": 32}, actor.position,
		Vector2.RIGHT, 40.0, FieldActorState.Action.WALK))
	for frame in range(60):
		await get_tree().process_frame
	var opened := actor.position.x
	assert_gt(opened, cell.x * 16.0 + 16.0)
	assert_true(actor.cancel_motion(2))
	map.set_move_rects([])
	assert_true(actor.start_motion(3, {"direction": 32}, actor.position,
		Vector2(cell.x * 16.0 - 32.0, actor.position.y), 40.0))
	for frame in range(60):
		await get_tree().process_frame
	var restored := actor.position.x
	assert_gt(restored, cell.x * 16.0 + 16.0)
	assert_false(actor.has_active_motion())
	print("FIELD_TERRAIN map17 cell=%s blocked=%.3f opened=%.3f restored=%.3f" %
		[cell, blocked, opened, restored])
	Engine.max_fps = previous_fps
