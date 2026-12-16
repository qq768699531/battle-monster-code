@tool
extends Control


func _get_minimum_size() -> Vector2:
	var size: Vector2 = get_parent().call("minimum_window_size")
	return size
