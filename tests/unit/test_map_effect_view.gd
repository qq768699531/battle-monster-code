extends "res://tests/unit/gut_case.gd"

const MapEffect = preload("res://game/field/map/map_effect.tscn")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const Catalog = preload("res://game/field/map/map_effect_catalog/map_effect_catalog.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")


class EffectField extends "res://game/field/runtime/field_runtime/field_runtime.gd":
	var completed: Array[int] = []

	func _ready() -> void:
		_map_effect = $WorldViewport/World/MapEffect

	func _exit_tree() -> void:
		pass

	func _on_map_effect_settled(id: int) -> void:
		completed.append(id)


func test_static_effect_reports_completion_without_emitting() -> void:
	var view := MapEffect.instantiate()
	add_child_autofree(view)
	watch_signals(view)
	assert_true(view.present({"id": 7, "tier": Catalog.Kind.BLACK}))
	assert_signal_not_emitted(view, "settled")


func test_graded_effect_reports_completion_after_animation() -> void:
	var view := MapEffect.instantiate()
	add_child_autofree(view)
	watch_signals(view)
	assert_false(view.present({"id": 8, "tier": Catalog.Kind.GRADE_BLACK}))
	assert_signal_not_emitted(view, "settled")
	view._player.advance(1.0)
	assert_signal_emit_count(view, "settled", 1)
	assert_eq(get_signal_parameters(view, "settled"), [8])


func test_field_completes_static_effect_after_presenting_it() -> void:
	var field := FieldScene.instantiate()
	field.set_script(EffectField)
	add_child_autofree(field)
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	var id: int = field.story._emit("map-effect", {"tier": Catalog.Kind.BLACK})
	field._drain_effects()
	assert_eq(field.completed, [id])
	field.story.dispose()
	field.story = null
