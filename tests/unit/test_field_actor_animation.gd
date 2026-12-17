extends "res://tests/unit/gut_case.gd"

## 野外演员的末帧回调（原生 `ObjLink.callbacks` 的 `next_animation_callback_address`）。
## 只有 2／3／5／6／7／9 号 NPC 注册了专用回调；`Object_procNEXT` 只在结束模式 0
## （CALLBACK_OR_RESTART）时问回调，1（RESTART）重播、2（HOLD_LAST_FRAME）停末帧。
## 剧情动作号是 `100 + p[1]`，所以表里用完整动作号（小丑的 104／113 就是 p[1] = 4／13）。

const FieldActors = preload("res://game/field/runtime/field_actors/field_actors.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const FieldActorScene = preload("res://game/field/actors/actor/actor.tscn")
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")


class Provider extends RefCounted:
	pass


class ManualField extends FieldRuntime:
	var hero: Dictionary

	func _actor(_id: int) -> Dictionary:
		return hero

	func _sync_actors() -> void:
		_actors.sync([hero], [])

	func _motions_paused() -> bool:
		return false


func _motion_map(wall_column: int = -1) -> BattleMap:
	var map: BattleMap = BattleMap.new()
	var rows: Array = []
	for y: int in range(32):
		var row: Array = []
		row.resize(32)
		row.fill(0)
		if wall_column >= 0:
			row[wall_column] = 1
		rows.append(row)
	assert_true(map.setup_terrain({"width_tiles": 32, "height_tiles": 32, "cell_flags": rows}))
	add_child_autofree(map)
	return map


func test_common_motion_accepts_scene_speeds() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var groups: Array[FieldActor] = []
	var map: BattleMap = _motion_map()
	var origin := Vector2(32, 32)
	for actor_id in [0, 0, 2, 2]:
		var group: FieldActor = FieldActorScene.instantiate()
		add_child_autofree(group)
		group.configure(actor_id)
		group.set_collision_map(map)
		group.motion_position = origin
		groups.append(group)
	var actor := {"action": 0, "direction": 32}
	var destination := Vector2(192, 32)
	assert_true(groups[0].start_motion(1, actor.duplicate(), origin, destination, 40.0))
	assert_true(groups[1].start_continuous_motion(2, actor.duplicate(), origin,
		Vector2.RIGHT, 40.0, FieldActorState.Action.WALK))
	assert_true(groups[2].start_motion(3, actor.duplicate(), origin, destination))
	assert_true(groups[3].start_motion(4, actor.duplicate(), origin, destination, 20.0))
	for _frame in range(15):
		await get_tree().process_frame
	var start := []
	for group in groups:
		start.append(group.position.x)
	var started := Time.get_ticks_usec()
	for _frame in range(45):
		await get_tree().process_frame
	var elapsed := float(Time.get_ticks_usec() - started) / 1000000.0
	var speeds: Array[float] = []
	for index in range(groups.size()):
		speeds.append((groups[index].position.x - float(start[index])) / elapsed)
	print("MEASURE elapsed=%.3f story40=%.1f manual40=%.1f npc_default=%.1f npc_idle=%.1f px/s" %
		[elapsed, speeds[0], speeds[1], speeds[2], speeds[3]])
	assert_almost_eq(speeds[0], speeds[1], 5.0, "剧情与手控相同速度应有相同位移")
	assert_gt(speeds[2], speeds[0] * 1.4, "NPC 默认速度应高于 40 px/s")
	assert_gt(speeds[0], speeds[3] * 1.4, "剧情 40 px/s 应高于闲置 20 px/s")
	Engine.max_fps = previous_fps


func test_blocked_manual_motion_keeps_walk_animation_playing() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	field.set_collision_map(_motion_map(5))
	var actor := {"id": 0, "x": 1.0, "y": 2.0, "action": 0, "direction": 32}
	field.sync([actor], [])
	field.set_monster_running(true)
	var runtime := ManualField.new()
	runtime._actors = field
	runtime.hero = actor
	field.motion_cancelled.connect(runtime._on_actor_motion_cancelled)
	runtime._push_walk_direction(Vector2i.RIGHT)
	assert_ne(runtime._manual_motion_id, -1)
	var frames: Array[int] = []
	for frame in range(120):
		await get_tree().process_frame
		var pushing: bool = field.hero_pushing_terrain()
		runtime._advance_actor_animations(1.0 / 60.0, false)
		if pushing:
			var displayed: int = field.snapshot()[0].body.frame
			if not frames.has(displayed):
				frames.append(displayed)
	assert_gt(frames.size(), 1, "walking animation must advance while held against a wall")
	assert_eq(actor.action, FieldActorState.Action.WALK)
	assert_eq(actor.lastDirection, FieldActorState.Facing.RIGHT)
	runtime._release_walk_direction(Vector2i.RIGHT)
	assert_eq(actor.action, FieldActorState.Action.IDLE)
	assert_eq(runtime._manual_motion_id, -1)
	runtime.free()
	Engine.max_fps = previous_fps


func test_scripted_placement_interrupts_manual_motion_only_when_consumed() -> void:
	var actors: FieldActors = FieldActors.new()
	add_child_autofree(actors)
	actors.configure(AssetCatalog)
	actors.set_collision_map(_motion_map())
	var runtime: ManualField = ManualField.new()
	runtime._actors = actors
	runtime.story = Story.new(Provider.new(), Story.initial_progress(0), StoryBattle)
	runtime.hero = {"id": 0, "x": 1.0, "y": 2.0, "action": 0, "direction": 32}
	runtime.story.progress.actors = [runtime.hero]
	runtime.story.take_effects()
	runtime._sync_actors()
	actors.motion_cancelled.connect(runtime._on_actor_motion_cancelled)
	runtime._push_walk_direction(Vector2i.RIGHT)
	var motion: int = runtime._manual_motion_id
	assert_ne(motion, -1)
	assert_true(runtime.story._instructions._op_place_actor([0, 1005, 0, 0, 0]))
	runtime._sync_actors()
	assert_eq(runtime._manual_motion_id, motion)
	assert_true(runtime._drain_effects())
	assert_eq(runtime._manual_motion_id, -1)
	assert_eq(actors.snapshot()[0].position, Vector2(168, 88))
	runtime.story.dispose()
	runtime.story = null
	runtime.free()


func _npc_bindings() -> Array:
	var world := WorldResources.new()
	world._assets = AssetCatalog
	return world.npc_bindings()


func test_layer_rect_preserves_mirrored_rotation_geometry() -> void:
	var image := {"width": 10, "height": 20, "x_offset": 2, "y_offset": 3}
	assert_eq(FieldActors.layer_rect(0, {"x": 4, "y": 5}, image, 0),
		{"x": -6, "y": -8, "width": 10, "height": 20, "flipX": false, "flipY": false, "rotation": 0})
	assert_eq(FieldActors.layer_rect(1, {"x": 4, "y": 5, "transform": 17}, image, 1),
		{"x": -8, "y": -8, "width": 20, "height": 10, "flipX": true, "flipY": false, "rotation": 3})


func test_unchanged_and_horizontal_sync_do_not_reorder_feet() -> void:
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var actors := [
		{"id": 0, "x": 10.0, "y": 10.0, "action": 0, "direction": 32},
		{"id": 6, "x": 11.0, "y": 9.0, "action": 0, "direction": 32},
	]
	var bindings := [{"record_index": 6, "field_sprite_id": 6}]
	field.sync(actors, bindings)
	var reorders := [0]
	field.child_order_changed.connect(func() -> void: reorders[0] += 1)
	field.sync(actors, bindings)
	actors[0].x += 1.0
	field.update_position(actors[0])
	field.sync(actors, bindings)
	actors[0].y += 0.0625
	field.update_position(actors[0])
	field.advance(0.0, false)
	assert_eq(reorders[0], 0, "相同状态及未跨脚点的移动不重排绘制节点")


func test_dialogue_hides_nearby_name_plate_without_losing_facing_state() -> void:
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var actors := [
		{"id": 0, "x": 10.0, "y": 10.0, "action": 0, "direction": 32,
			"lastDirection": FieldAction.Facing.RIGHT},
		{"id": 6, "x": 11.0, "y": 10.0, "action": 0, "direction": 32},
	]
	field.sync(actors, [{"record_index": 6, "field_sprite_id": 6, "name_text": "NPC"}])
	field.advance(0.0, false)
	field.advance(0.3)
	assert_true(field.snapshot()[1].emotion.has("name_plate"), "无对话时靠近显示提示")
	field.set_dialogue_speaker(999)
	assert_false(field.snapshot()[1].emotion.has("name_plate"), "对话打开立即隐藏已有提示")
	actors[0].x = 5.0
	field.update_position(actors[0])
	field.advance(0.3)
	actors[0].x = 10.0
	field.update_position(actors[0])
	field.advance(0.0)
	field.advance(0.3)
	assert_false(field.snapshot()[1].emotion.has("name_plate"), "对话期间移动靠近不显示提示")
	field.set_dialogue_speaker(-1)
	assert_true(field.snapshot()[1].emotion.has("name_plate"), "对话关闭后仍在范围内立即恢复")


func test_story_prompt_stays_hidden_while_name_animation_advances() -> void:
	var scene: PackedScene = load("res://game/field/actors/emotion/emotion.tscn")
	var emotion: Node2D = scene.instantiate()
	add_child_autofree(emotion)
	var actor := {"id": 6, "emotion": null}
	emotion.present(actor, false, true, "NPC")
	emotion.advance(0.3)
	assert_true(emotion.drawing().has("name_plate"))
	emotion.present(actor, false, true, "NPC", 0, false, true)
	emotion.advance(0.05)
	assert_false(emotion.drawing().has("name_plate"), "剧情开始立即隐藏已有提示")
	emotion.present(actor, false, false, "NPC", 0, false, true)
	emotion.advance(0.05)
	assert_false(emotion.drawing().has("name_plate"), "剧情内离开时收起动画不能恢复提示")
	emotion.present(actor, false, true, "NPC", 0, false, true)
	emotion.advance(0.05)
	assert_false(emotion.drawing().has("name_plate"), "剧情内重新靠近时展开动画不能恢复提示")
	emotion.present(actor, false, true, "NPC")
	emotion.advance(0.3)
	assert_true(emotion.drawing().has("name_plate"), "剧情结束后正常恢复提示")


func test_common_motion_reaches_target_without_visible_jump() -> void:
	var actors := FieldActors.new()
	add_child_autofree(actors)
	actors.configure(AssetCatalog)
	actors.set_collision_map(_motion_map())
	var actor := {"id": 2, "x": 10.0, "y": 5.0, "action": 0, "direction": 32}
	var view: Dictionary = actors._actor_view(2)
	view["actor"] = actor
	actors.update_position(actor)
	var group: FieldActor = view["group"]
	group.motion_position_changed.connect(
		func(_effect_id: int, position: Vector2) -> void:
			actor["x"] = (position.x - 8.0) / 16.0
			actor["y"] = (position.y - 8.0) / 16.0
	)
	var start := group.position
	var destination := start + Vector2(32.0, 0.0)
	assert_true(actors.start_motion(2, 7, start, destination))
	var previous := group.position
	var arrived := false
	for _frame in range(90):
		await get_tree().create_timer(0.016).timeout
		var current := group.position
		assert_lte(previous.distance_to(current), 6.001,
			"场景连续移动时演员位置不能跳回或闪现")
		previous = current
		if not group.has_active_motion():
			arrived = true
			break
	assert_true(arrived, "公共移动应在有限渲染帧内到达")
	assert_eq(group.position, destination)


func test_story_presentation_suppresses_name_plate_through_battle_and_interrupt() -> void:
	var field := FieldRuntime.new()
	var actors := FieldActors.new()
	add_child_autofree(actors)
	actors.configure(AssetCatalog)
	field._actors = actors
	var story := Story.new(Provider.new(), Story.initial_progress(0), StoryBattle)
	field.story = story
	var members := [
		{"id": 0, "x": 10.0, "y": 10.0, "action": 0, "direction": 32,
			"lastDirection": FieldAction.Facing.RIGHT},
		{"id": 6, "x": 11.0, "y": 10.0, "action": 0, "direction": 32},
	]
	actors.sync(members, [{"record_index": 6, "field_sprite_id": 6, "name_text": "NPC"}])
	actors.advance(0.0, false)
	actors.advance(0.3)
	field._refresh()
	assert_true(actors.snapshot()[1].emotion.has("name_plate"), "等待触发时提示正常")
	story.progress.cursor = 1
	field._refresh()
	assert_false(actors.snapshot()[1].emotion.has("name_plate"), "演出开始立即隐藏已有提示")
	members[0].x = 5.0
	actors.update_position(members[0])
	actors.advance(0.3)
	members[0].x = 10.0
	actors.update_position(members[0])
	actors.advance(0.0)
	actors.advance(0.3)
	assert_false(actors.snapshot()[1].emotion.has("name_plate"), "无对话演出中靠近不显示提示")
	actors.set_dialogue_speaker(6)
	assert_eq(actors.snapshot()[1].emotion.get("path"), "obj/f_emoticon", "剧情对话气泡仍显示")
	actors.set_dialogue_speaker(-1)
	assert_false(actors.snapshot()[1].emotion.has("name_plate"), "对话间仍不显示提示")
	story.progress.cursor = 0
	story._pending = {"kind": "battle"}
	field._refresh()
	assert_false(actors.snapshot()[1].emotion.has("name_plate"), "剧情战交接等待中不闪现")
	story._pending.clear()
	field._refresh()
	assert_true(actors.snapshot()[1].emotion.has("name_plate"), "演出结束后提示恢复")
	story.progress.cursor = 1
	field._refresh()
	story.dispose()
	field._refresh()
	assert_true(actors.snapshot()[1].emotion.has("name_plate"), "演出中断后提示恢复")
	field.story = null
	field.free()


func test_vertical_moves_are_sorted_together_before_drawing() -> void:
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var actors := [
		{"id": 0, "x": 10.0, "y": 10.0, "action": 0, "direction": 32},
		{"id": 6, "x": 11.0, "y": 9.0, "action": 0, "direction": 32},
	]
	field.sync(actors, [{"record_index": 6, "field_sprite_id": 6}])
	assert_true(field.set_map_objects({"map_group": 0, "map_objects": [
		{"frame_id": 156, "tile_x": 10, "tile_y": 20},
		{"frame_id": 0, "tile_x": 10, "tile_y": 10},
	]}))
	var reorders := [0]
	field.child_order_changed.connect(func() -> void: reorders[0] += 1)
	actors[0].y = 8.0
	field.update_position(actors[0])
	actors[1].y = 10.0
	field.update_position(actors[1])
	assert_eq(reorders[0], 0, "先收集本帧全部位移")
	field.advance(0.0, false)
	var snapshot := field.snapshot()
	assert_lt(int(snapshot[0].order), int(snapshot[1].order), "绘制前按最终脚点排序")
	assert_eq(int(snapshot[0].order), 1, "普通地图物件脚点更靠下时仍可画在角色前面")
	actors[0].y = actors[1].y
	field.update_position(actors[0])
	field.advance(0.0, false)
	snapshot = field.snapshot()
	assert_gt(int(snapshot[0].order), int(snapshot[1].order), "同脚点仍将主角画在 NPC 之后")
	assert_eq(int(snapshot[1].order), 2, "背景绘制序优先，同脚点物件仍画在角色之前")


func test_airship_corner_shadow_draws_over_terrain() -> void:
	var screen := SubViewport.new()
	screen.size = Vector2i(416, 320)
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(screen)
	var world := Node2D.new()
	screen.add_child(world)
	var map: Dictionary = AssetCatalog.load_map(148)
	var map_scene := load(AssetCatalog.map_scene_path(148)) as PackedScene
	world.add_child(map_scene.instantiate())
	var field := FieldActors.new()
	world.add_child(field)
	field.configure(AssetCatalog)
	assert_true(field.set_map_objects(map.info))
	field.sync([{"id": 0, "x": 18.875, "y": 12.9375, "action": 0, "direction": 32}], [])
	field.advance(0.0, false)
	field.set_actor_visible(0, false)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var without_hero := screen.get_texture().get_image().get_pixel(310, 220)
	field.set_actor_visible(0, true)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var with_hero := screen.get_texture().get_image().get_pixel(310, 220)
	assert_lt(with_hero.get_luminance(), without_hero.get_luminance(),
		"飞艇最右下角的地形不能遮住角色脚底阴影")


func test_static_map_object_still_completes_its_one_shot_reaction() -> void:
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var tile := Vector2i(2, 2)
	assert_true(field.set_map_objects({"map_group": 0,
		"map_objects": [{"frame_id": 152, "tile_x": tile.x, "tile_y": tile.y}]}))
	field.advance(1.0)
	assert_true(field.react_at(tile, 152, 153), "静态矿石仍可切到一次性受击动作")
	field.advance(2.0)
	field.advance(0.0)
	assert_eq(field.object_action_at(tile), 152, "末帧回调仍将矿石收回静态动作")


func test_forest_initial_reaction_finishes_and_survives_reentry() -> void:
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var map: Dictionary = AssetCatalog.load_map(53)
	var tile := Vector2i(10, 18)
	for entry in 2:
		assert_true(field.set_map_objects(map.info), "地图物件重建")
		assert_eq(field.object_action_at(tile), 11, "原版地图初始动作")
		field.advance(0.35)
		field.advance(0.0)
		assert_eq(field.object_action_at(tile), 10, "初始动作完成后进入待机")
		field.advance(1.0)
		assert_eq(field.object_action_at(tile), 10, "无交互时保持待机")
		assert_true(field.react_at(tile, 10, 11), "待机树可触发一次反应")
		field.advance(0.35)
		field.advance(0.0)
		assert_eq(field.object_action_at(tile), 10, "反应后恢复待机")


func test_initial_tree_reactions_return_to_their_native_base() -> void:
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var records: Array = []
	for action in [1, 4, 6, 9, 11, 14]:
		records.append({"frame_id": action, "tile_x": action, "tile_y": 0})
	assert_true(field.set_map_objects({"map_group": 0, "map_objects": records}))
	field.advance(0.35)
	field.advance(0.0)
	for sample: Array in [[1, 0], [4, 0], [6, 5], [9, 5], [11, 10], [14, 10]]:
		assert_eq(field.object_action_at(Vector2i(sample[0], 0)), sample[1],
			"每组反应动作恢复原版基础动作")


func test_coast_objects_with_out_of_range_actions_do_not_block_rebuild() -> void:
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	for sample: Array in [[9, Vector2i(14, 21), 53, Vector2i(23, 12)],
			[10, Vector2i(0, 29), 49, Vector2i(23, 28)]]:
		var map: Dictionary = AssetCatalog.load_map(sample[0])
		assert_true(field.set_map_objects(map.info), "海岸物件可建立")
		assert_true(field.set_map_objects(map.info), "剧情触发重建仍可完成")
		field.advance(0.05)
		assert_eq(field.object_action_at(sample[1]), sample[2], "保留原始无帧物件")
		assert_true(field._map_object_at(sample[1]).body.is_empty(), "原版无帧物件不绘制")
		assert_true(field.object_at(field._map_object_at(sample[1]).group.position,
			FieldAction.Facing.DOWN, 1).is_empty(),
			"49／53 不属于原版物件交互动作")
		assert_eq(field.object_action_at(sample[3]), 152, "后续有效物件仍被建立")
		assert_false(field._map_object_at(sample[3]).body.is_empty(), "有效物件仍显示")
	assert_true(field.get_limits().is_empty(), "无帧动作不伪报资源错误")


func test_missing_map_object_resource_remains_an_error() -> void:
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	assert_false(field.set_map_objects({"map_group": 4,
		"map_objects": [{"frame_id": 1, "tile_x": 2, "tile_y": 2}]}))
	assert_push_error("Monster scene is unavailable:")
	assert_push_error("Cannot draw map object")
	assert_engine_error('Condition "err != OK"')
	assert_engine_error('Condition "found"')


## 表逐条对上反编译（`Field_Npc06_procNext` 的 case 用字符常量：'h'=104、'i'=105、'l'=108、
## 'n'=110、'q'=113、's'=115）。
func test_npc_special_callbacks_match_pseudocode() -> void:
	var bindings := _npc_bindings()
	var expected := {
		2: {105: 106, 110: FieldActors.NEXT_IDLE},
		3: {105: 106, 107: FieldActors.NEXT_IDLE},
		5: {104: 105, 106: 107},
		6: {104: FieldActors.NEXT_IDLE, 105: 106, 108: 109, 110: 111,
			113: FieldActors.NEXT_IDLE, 115: FieldActors.NEXT_REMOVE},
		7: {104: 104, 105: FieldActors.NEXT_HOLD},
		9: {104: FieldActors.NEXT_IDLE, 105: FieldActors.NEXT_IDLE, 106: FieldActors.NEXT_REMOVE},
	}
	for record_id: int in expected:
		for action: int in expected[record_id]:
			assert_eq(FieldActors.npc_next_action(bindings[record_id], action), int(expected[record_id][action]),
				"NPC %d 的动作 %d 末帧回调" % [record_id, action])


## 没有专用回调的动作（含所有「下一段」之后的动作）按通用 `Field_Npc_procNext` 重播。
func test_unregistered_actions_fall_back_to_repeat() -> void:
	var bindings := _npc_bindings()
	assert_eq(FieldActors.npc_next_action(bindings[6], 106), 0, "106 是 105 的下一段，自身没有回调")
	assert_eq(FieldActors.npc_next_action(bindings[6], 111), 0, "111 是 110 的下一段")
	assert_eq(FieldActors.npc_next_action(bindings[6], 112), 0, "112 没有专用回调")
	assert_eq(FieldActors.npc_next_action(bindings[4], 104), 0, "4 号 NPC 没有专用回调")
	assert_eq(FieldActors.npc_next_action({}, 104), 0, "主角没有 NPC 回调")


## 该不该循环：小丑的 104／113 回待机、105／110 接下一段，都必须「只播一遍」；
## 其余剧情动作（106／111／112）与 RESTART（1）都循环，HOLD（2）停末帧。
func test_one_shot_actions_do_not_repeat() -> void:
	var clown: Dictionary = _npc_bindings()[6]
	for action: int in [104, 105, 108, 110, 113]:
		var next := FieldActors.npc_next_action(clown, action)
		assert_true(not FieldActors.animation_repeats(next, Story.AnimationEndMode.CALLBACK_OR_RESTART),
			"小丑动作 %d 播一遍就交给回调" % action)
	for action: int in [106, 111, 112]:
		assert_true(FieldActors.animation_repeats(
			FieldActors.npc_next_action(clown, action), Story.AnimationEndMode.CALLBACK_OR_RESTART),
			"小丑动作 %d 没有回调，按通用规则重播" % action)
	assert_true(FieldActors.animation_repeats(0, Story.AnimationEndMode.RESTART),
		"RESTART 模式不查回调，直接重播")
	assert_true(not FieldActors.animation_repeats(0, Story.AnimationEndMode.HOLD_LAST_FRAME),
		"HOLD_LAST_FRAME 停末帧")


func test_replaced_npc_action_cancels_pending_removal() -> void:
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var actor := {"id": 6, "x": 10.0, "y": 10.0, "action": 115, "direction": 32}
	var bindings := _npc_bindings()
	var removed: Array[int] = []
	field.actor_removed.connect(func(id: int) -> void: removed.append(id))
	field.sync([actor], bindings)
	field._on_body_animation_finished(6)
	actor.action = 0
	field.sync([actor], bindings)
	field.advance(0.0, false)
	assert_true(removed.is_empty(), "旧退场动作的延迟回调不能移除已切换动作的演员")
	actor.action = 115
	field.sync([actor], bindings)
	field._on_body_animation_finished(6)
	actor.animationRevision = 1
	field.sync([actor], bindings)
	field.advance(0.0, false)
	assert_true(removed.is_empty(), "相同退场动作重新播放也必须撤销旧回调")
	field._on_body_animation_finished(6)
	field.remove(6)
	field.sync([actor], bindings)
	field.advance(0.0, false)
	assert_true(removed.is_empty(), "旧对象的延迟回调不能移除同编号的新对象")
	field._on_body_animation_finished(6)
	field.advance(0.0, false)
	assert_eq(removed, [6], "未被替换的退场动作仍正常移除演员")


func test_npc_animation_behavior_follows_content_binding() -> void:
	var bindings := _npc_bindings()
	var field := FieldActors.new()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var actor := {"id": 6, "x": 10.0, "y": 10.0, "action": 105, "direction": 32}
	bindings[6].animation_next[105] = 110
	field.sync([actor], bindings)
	field._on_body_animation_finished(6)
	field.advance(0.0, false)
	assert_eq(actor.action, 110, "动画结束后使用 NPC 内容定义的下一动作")
	assert_eq(FieldActors.npc_next_action(_npc_bindings()[6], 105), 106, "修改绑定不会污染内容缓存")
	actor.action = 105
	actor.animationEndMode = Story.AnimationEndMode.RESTART
	field.sync([actor], bindings)
	field._on_body_animation_finished(6)
	field.advance(0.0, false)
	assert_eq(actor.action, 105, "RESTART 模式不应用 NPC 专用行为")



## 演员场景的帧距必须等于原生主循环帧距（50 ms/帧 = 20 fps）：采集命中帧、受击反应都按
## `metadata/frame_index` 判定，帧距一变命中时机就偏。场景由解包仓库的
## `tools\export_monster_animations.py --group actors` 生成。
func test_actor_scenes_use_native_frame_spacing() -> void:
	for path: String in ["res://content/actors/hero/h_f_01/h_f_01.tscn",
			"res://content/actors/npc/n_f_06/n_f_06.tscn",
			"res://game/field/map/map_actor/obj_f_01/obj_f_01.tscn"]:
		var scene: Node = (load(path) as PackedScene).instantiate()
		var player: AnimationPlayer = scene.get_node("AnimationPlayer")
		var count := 0
		var worst := 0.0
		for clip: StringName in player.get_animation_list():
			if not String(clip).begins_with("action_"):
				continue
			count += 1
			worst = maxf(worst, absf(player.get_animation(clip).step - 0.05))
		assert_true(count > 0 and worst < 1e-4,
			"%s 的 %d 个动作片段都是 0.05 秒一帧（最大偏差 %.7f）" % [path, count, worst])
		scene.free()

## 移除回调走 `Object_objRemove`：只删该 id，删不到返回 false（不伪造对象）。
func test_remove_actor_removes_only_that_actor() -> void:
	var story = Story.new(Provider.new(), Story.initial_progress(0), StoryBattle)
	story.progress["actors"].append({"id": 6})
	assert_true(story.remove_actor(6), "6 号在场，可以移除")
	assert_eq(story.progress["actors"].size(), 1, "只少 6 号")
	assert_eq(int(story.progress["actors"][0]["id"]), 0, "主角还在")
	assert_true(not story.remove_actor(6), "已经不在场，空操作")
