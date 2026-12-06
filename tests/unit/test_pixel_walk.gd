extends "res://tests/unit/gut_case.gd"

const PixelWalk = preload("res://game/field/runtime/pixel_walk/pixel_walk.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")


class MovementActors extends Node2D:
	func update_position(_actor: Dictionary) -> void:
		pass

	func advance_hero_motion(_distance: float) -> void:
		pass


class MovementField extends FieldRuntime:
	func _field_touch_style(_allow_service: bool = false) -> int:
		return 1

	func _sync_actors() -> void:
		pass

	func _position_camera(_delta: float = 0.0) -> void:
		pass

	func _follow_walk_tile(_hero: Dictionary) -> bool:
		return false


func test_hero_walk_ignores_npc_but_respects_terrain() -> void:
	var story := Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	story.map = {"terrain": {"width_tiles": 3, "height_tiles": 1, "cell_flags": [[0, 0, 7]]}}
	story.progress.actors = [{"id": 0, "x": 0, "y": 0}, {"id": 1, "x": 1, "y": 0}]
	var field := FieldRuntime.new()
	field.story = story
	assert_true(field._walk_rect_free(Vector2(24, 8)), "主角可走进 NPC 所在格")
	assert_false(field._walk_rect_free(Vector2(40, 8)), "地形仍然阻挡主角")
	field.story = null
	field.free()
	story.dispose()


func test_fractional_stick_position_uses_pixel_collision_in_one_tile_corridor() -> void:
	var story := Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	story.map = {"terrain": {"width_tiles": 3, "height_tiles": 3,
		"cell_flags": [[7, 0, 7], [7, 0, 7], [7, 0, 7]]}}
	var field := FieldRuntime.new()
	field.story = story
	var start := Vector2(24.5, 8.5)
	var result: Dictionary = PixelWalk.move_vector(start, Vector2.DOWN, 24, field._walk_rect_free)
	assert_true(result.position.is_equal_approx(start + Vector2(0, 24)),
		"小数像素位置和方向键一样能通过单格通道")
	assert_false(field._walk_rect_free(Vector2(25.0, 24.5)),
		"碰撞盒跨过下一个整数像素时仍受墙阻挡")
	story.map.terrain.cell_flags = [[7, 7, 7], [0, 0, 0], [7, 7, 7]]
	result = PixelWalk.move_vector(Vector2(8.5, 24.5), Vector2.RIGHT, 24, field._walk_rect_free)
	assert_true(result.position.is_equal_approx(Vector2(32.5, 24.5)),
		"横向单格通道也按相同粒度判定")
	field.story = null
	field.free()
	story.dispose()


## 原生 `Map_tileMove`：每 1px 判一次碰撞，被挡就停在最后一个可站像素。
func test_move_step_stops_at_wall() -> void:
	var free := func(foot: Vector2) -> bool: return foot.x < 10.0
	var result: Dictionary = PixelWalk.move_step(Vector2.ZERO, Vector2i.RIGHT, 20, free)
	assert_eq([result["position"], result["moved"]], [Vector2(9, 0), 9],
		"向右 20px 在 x=10 被挡，实际走 9px 并停在阻挡前")


func test_move_step_zero_distance() -> void:
	var free := func(_foot: Vector2) -> bool: return true
	var result: Dictionary = PixelWalk.move_step(Vector2(4, 4), Vector2i.DOWN, 0, free)
	assert_eq([result["position"], result["moved"]], [Vector2(4, 4), 0], "0px 不走")


func test_stick_vector_moves_at_constant_speed_and_slides_at_wall() -> void:
	var direction := Vector2(0.8, 0.4).normalized()
	var free := func(_foot: Vector2) -> bool: return true
	var result: Dictionary = PixelWalk.move_vector(Vector2.ZERO, direction, 10, free)
	assert_true(result.position.is_equal_approx(direction * 10.0) and \
		is_equal_approx(result.moved, 10.0), "任意角度按同一速度移动")
	var wall := func(foot: Vector2) -> bool: return foot.x < 2.0
	result = PixelWalk.move_vector(Vector2.ZERO, direction, 10, wall)
	assert_true(result.position.x < 2.0 and result.position.y > 4.0,
		"斜向碰墙不穿透，并沿未阻挡的方向滑动")


func test_stick_finds_one_tile_entrance_and_keeps_slide_facing() -> void:
	var story := Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	story.map = {"terrain": {"width_tiles": 3, "height_tiles": 4,
		"cell_flags": [[0, 0, 0], [0, 0, 0], [7, 0, 7], [7, 0, 7]]}}
	var field := MovementField.new()
	field.story = story
	var actors := MovementActors.new()
	field._actors = actors
	var hero := field._actor(0)
	hero.x = (26.3 - 8.0) / 16.0
	hero.y = (23.5 - 8.0) / 16.0
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.3
	field.handle_stick(event)
	event.axis = JOY_AXIS_LEFT_Y
	event.axis_value = 0.9
	field.handle_stick(event)
	field._advance_manual_walk(0.02)
	assert_eq(hero.lastDirection, FieldAction.Facing.LEFT, "寻找入口时朝侧移方向")
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.31
	field.handle_stick(event)
	assert_eq(hero.lastDirection, FieldAction.Facing.LEFT, "摇杆持续更新不能覆盖侧移朝向")
	for _index in range(25):
		field._advance_manual_walk(0.01)
	assert_true(float(hero.y) * 16.0 + 8.0 > 25.0, "小数像素位置能自动对齐并进入单格通道")
	field.story = null
	field.free()
	actors.free()
	story.dispose()


## 原生 `Field_Hero_procMOVE` 的侧滑：斜前方 1px 起、按 1..32px 交替试两侧。
func test_slide_direction_scans_perpendicular() -> void:
	# 右移被挡；只有向上 5px 的位置可站。
	var free := func(foot: Vector2) -> bool: return foot.y <= 95.0
	var slide: Dictionary = PixelWalk.slide_direction(Vector2(100, 100), Vector2i.RIGHT, 6, free)
	assert_eq([slide["direction"], slide["pixels"]], [Vector2i.UP, 5],
		"向右被挡时向上扫到第 5px 可站，侧滑距离夹到剩余 5px")
	var blocked := func(_foot: Vector2) -> bool: return false
	assert_true(PixelWalk.slide_direction(Vector2(100, 100), Vector2i.RIGHT, 6, blocked).is_empty(),
		"两侧 32px 都不可站时不侧滑")
	assert_true(PixelWalk.slide_direction(Vector2(100, 100), Vector2i.RIGHT, 0, free).is_empty(),
		"没有剩余距离时不侧滑")


func test_slide_prefers_up_then_down_for_horizontal() -> void:
	var both := func(foot: Vector2) -> bool: return foot.y <= 100.0 or foot.y >= 101.0
	var slide: Dictionary = PixelWalk.slide_direction(Vector2(100, 100), Vector2i.RIGHT, 4, both)
	assert_eq(slide["direction"], Vector2i.UP, "横向请求先试上方")
