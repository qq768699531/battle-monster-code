extends "res://tests/unit/gut_case.gd"

const Followers = preload("res://game/field/actors/party_followers/party_followers.gd")


func test_followers_retain_history_and_facing_at_walk_and_run_steps() -> void:
	var state := {}
	Followers._anchor(state, [[0, 1]], {"x": 0.0, "y": 0.0})
	Followers.advance(state, Vector2.ZERO, Vector2(1.875, 0), false, true)
	assert_eq(state.step, 6.0)
	assert_eq(state.histories[0].size(), Followers.TRAIL_LENGTH)
	assert_eq(state.actors[0].x, 0.375)
	assert_eq(state.actors[0].direction, FieldAction.Facing.RIGHT)
	Followers.advance(state, Vector2(1.875, 0), Vector2(2.375, 0), true, true)
	assert_eq(state.step, 8.0)
	assert_eq(state.actors[0].direction, FieldAction.Facing.RIGHT)
