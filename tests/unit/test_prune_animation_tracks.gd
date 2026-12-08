extends "res://tests/unit/gut_case.gd"

const Pruner = preload("res://tests/tools/prune_animation_tracks.gd")


func test_prune_removes_redundant_tracks_and_keeps_changed_values() -> void:
	var pruner := Pruner.new()
	var root := Node2D.new()
	var player := AnimationPlayer.new()
	root.add_child(player)
	var library := AnimationLibrary.new()
	var animation := Animation.new()
	var redundant := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(redundant, NodePath(".:visible"))
	animation.track_insert_key(redundant, 0.0, true)
	var changed := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(changed, NodePath(".:visible"))
	animation.track_insert_key(changed, 0.0, false)
	library.add_animation("sample", animation)
	player.add_animation_library("", library)
	assert_eq(pruner._prune(root), 1)
	assert_eq(animation.get_track_count(), 1)
	assert_eq(animation.track_get_key_value(0, 0), false)
	root.free()
	pruner.free()


func test_repack_dry_run_does_not_write() -> void:
	var pruner := Pruner.new()
	var root := Node2D.new()
	assert_eq(pruner._repack_scene(root, "res://missing/pruned.tscn", false, 42), 42)
	root.free()
	pruner.free()
