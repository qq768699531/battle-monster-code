extends "res://tests/unit/gut_case.gd"

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const MOTION: int = -2


class MessageAssets extends Node:
	func text_message(_source: String, _message_id: int) -> String:
		return "temporarily unavailable"


class BlockedBar extends Control:
	var presentations := 0

	func present(_text: String, _source: int) -> void:
		presentations += 1


class WarpField extends FieldRuntime:
	var hero := {"id": 0, "x": 2.2, "y": 1.1}

	func _actor(_id: int) -> Dictionary:
		return hero


func test_blocked_warp_warns_on_entry_without_stopping_or_repeating_inside() -> void:
	var field := WarpField.new()
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"id": 41, "info": {"warps": [
		{"tile_x": 3, "tile_y": 1, "destination_map_id": 42,
			"destination_tile_x": 4, "destination_tile_y": 5},
	]}}
	field.story.progress.warpEnabled["42"] = false
	var assets := MessageAssets.new()
	var bar := BlockedBar.new()
	field._assets = assets
	field._warp_blocked_bar = bar
	field._walk_tile = Vector2i(2, 1)
	field._motions[MOTION] = {"actor": field.hero, "kind": "manual"}

	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_true(field._motions.has(MOTION), "A blocked transition must not cancel field movement")
	assert_eq(bar.presentations, 1, "Entering a blocked warp warns once")
	field.hero.x = 2.4
	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_true(field._motions.has(MOTION), "Remaining inside a blocked warp must not stop movement")
	assert_eq(bar.presentations, 1, "Remaining inside does not repeat the warning")
	field.hero.x = 1.0
	field._walk_tile = Vector2i(1, 1)
	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_eq(bar.presentations, 1, "Leaving the warp does not warn")
	field.hero.x = 2.2
	field._walk_tile = Vector2i(2, 1)
	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_true(field._motions.has(MOTION))
	assert_eq(bar.presentations, 2, "Re-entering the warp evaluates and warns again")
	field.story.dispose()
	assets.free()
	bar.free()
	field.free()
