extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 118
	scene = preload("res://content/monsters/species/monster_118/monster_118.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.118.name", "skill_name": "common/item_mon.dat:item_mon.group.118.entry.0.name"}
	data = {"attribute_group": 6, "attribute_entry": 1, "ability_inputs": [14, 13, 12, 16, 16, 15], "attribute_inputs": [18, 3, 23, 7, 10, 4], "prime_portrait_position": 526, "portrait_offset": [Vector2(0, 5), Vector2(0, 0)], "idle_frames": 6, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 142, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0, "draw": {"4": {"6": [{"x": 64, "y": 15, "height": 5, "colors": [4294967295, 4294967295, 2829106, 4802900, 6250348], "bands": [0, 0, 1, 1]}], "7": [{"x": 66, "y": 29, "height": 33, "colors": [2829106, 4802900, 6250348, 7500422, 9408429], "bands": [1, 1, 2, 3]}], "8": [{"x": 66, "y": 27, "height": 29, "colors": [2829106, 4802900, 6250348, 7500422, 9408429], "bands": [1, 1, 2, 3]}], "9": [{"x": 61, "y": 27, "height": 29, "colors": [2829106, 4802900, 6250348, 7500422, 9408429], "bands": [1, 1, 1, 3]}], "10": [{"x": 66, "y": 27, "height": 29, "colors": [2829106, 4802900, 6250348, 7500422, 9408429], "bands": [1, 1, 2, 3]}], "11": [{"x": 66, "y": 18, "height": 11, "colors": [4294967295, 2829106, 6250348, 7500422, 9408429], "bands": [0, 1, 1, 1]}], "12": [{"x": 64, "y": 15, "height": 5, "colors": [4294967295, 4294967295, 2829106, 4802900, 6250348], "bands": [0, 0, 1, 1]}]}}}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 142, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 142, "miss_sound": true}}
