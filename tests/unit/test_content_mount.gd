extends "res://tests/unit/gut_case.gd"

const DetailListRowScene = preload("res://engine/ui/detail_list_row/detail_list_row.tscn")
const LabeledFieldScene = preload("res://engine/ui/labeled_field/labeled_field.tscn")


func test_replacing_content_detaches_owned_nodes_and_preserves_external_parent() -> void:
	var row: Control = DetailListRowScene.instantiate()
	add_child_autofree(row)
	var first := Control.new()
	row.call("set_content", first)
	var row_content: Control = row.get_node("Content")
	assert_eq(first.get_parent(), row_content)
	assert_eq(first.position, Vector2.ZERO)

	var replacement := Control.new()
	row.call("set_content", replacement)
	assert_null(first.get_parent())
	assert_eq(replacement.get_parent(), row_content)
	first.free()

	var field: Control = LabeledFieldScene.instantiate()
	add_child_autofree(field)
	var external_parent := Control.new()
	add_child_autofree(external_parent)
	var external := Control.new()
	external_parent.add_child(external)
	field.call("set_content", external)
	var field_content: Control = field.get_node("Content")
	assert_eq(external.get_parent(), external_parent)
	assert_eq(external.global_position, field_content.global_position)

	field.call("set_content", null)
	assert_false(external.visible)
