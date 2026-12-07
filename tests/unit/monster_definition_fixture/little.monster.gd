extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 42
	text_keys = {"name": "monster/little:name", "skill_description": "monster/little:skill_description"}
	scene = preload("res://tests/unit/monster_definition_fixture/little.tscn")
	data = {"power": 2}
	awakened = {"data": {"power": 4}}
	attack_clips = [&"battle_attack", &"attack_second_hit"]
	clone_clips = {"decoy": &"clone_decoy"}
	hit_events = {
		"first": {"percent": 50, "all": false, "behind": false},
		"second": {"percent": 50, "all": false, "behind": false},
		"clone_hit": {"percent": 25, "all": false, "behind": false},
	}
