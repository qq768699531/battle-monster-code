extends "res://tests/unit/monster_definition_fixture/little.monster.gd"


func _init() -> void:
	super()
	text_keys = {"name": "monster/fixture_local:name"}
	var translation := Translation.new()
	translation.locale = "zh_CN"
	translation.add_message("monster/fixture_local:name", "Local monster")
	translations = [translation]
