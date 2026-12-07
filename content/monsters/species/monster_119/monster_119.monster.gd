extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 119
	scene = preload("res://content/monsters/species/monster_119/monster_119.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.119.name", "skill_name": "common/item_mon.dat:item_mon.group.119.entry.0.name"}
	data = {"attribute_group": 6, "attribute_entry": 2, "ability_inputs": [24, 22, 22, 26, 26, 25], "attribute_inputs": [19, 4, 24, 8, 11, 5], "prime_portrait_position": 640, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}], "clones": [{"frame": 5, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 7, "percent": 100, "status": 42, "behind": false, "all": false, "skill_code": 42, "sound": 147, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 42, "draw": {"5": {"0": [{"x": 36, "y": 39, "height": 33, "colors": [2829106, 4802900, 6250348, 7500422, 9408429], "bands": [1, 1, 2, 3]}], "1": [{"x": 36, "y": 37, "height": 29, "colors": [2829106, 4802900, 6250348, 7500422, 9408429], "bands": [1, 1, 1, 3]}], "2": [{"x": 36, "y": 37, "height": 29, "colors": [2829106, 4802900, 6250348, 7500422, 9408429], "bands": [1, 1, 2, 3]}], "3": [{"x": 36, "y": 28, "height": 11, "colors": [4294967295, 2829106, 6250348, 7500422, 9408429], "bands": [0, 1, 1, 1]}], "4": [{"x": 35, "y": 25, "height": 5, "colors": [4294967295, 4294967295, 2829106, 4802900, 6250348], "bands": [0, 0, 1, 1]}]}}}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 5, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}, "awakened_attack_0_clone_0": {"frame": 5, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 42, "behind": false, "all": false, "skill_code": 42, "sound": 147, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 42, "behind": false, "all": false, "skill_code": 42, "sound": 147, "miss_sound": true}}
