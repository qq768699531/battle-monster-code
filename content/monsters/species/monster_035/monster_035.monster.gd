extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 35
	scene = preload("res://content/monsters/species/monster_035/monster_035.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.35.name", "skill_name": "common/item_mon.dat:item_mon.group.35.entry.0.name"}
	data = {"kind": 1, "attribute_group": 2, "attribute_entry": 3, "ability_inputs": [37, 35, 35, 34, 33, 32], "attribute_inputs": [22, 8, 26, 6, 9, 8], "prime_portrait_position": 1145, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 3, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}], "clones": [{"frame": 2, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 7, "percent": 100, "status": 23, "behind": false, "all": false, "skill_code": 23, "sound": 144, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 23, "draw": {"5": {"0": [{"x": 70, "y": 19, "height": 3, "colors": [4294967295, 4294967295, 4294967295, 3197176, 16316664], "bands": [0, 0, 0, 1]}], "1": [{"x": 70, "y": 23, "height": 11, "colors": [4294967295, 4294967295, 7395576, 12118264, 16316664], "bands": [0, 0, 1, 1]}], "2": [{"x": 70, "y": 21, "height": 7, "colors": [4294967295, 2138360, 3197176, 12118264, 16316664], "bands": [0, 1, 1, 1]}], "3": [{"x": 70, "y": 19, "height": 3, "colors": [4294967295, 4294967295, 4294967295, 3197176, 16316664], "bands": [0, 0, 0, 1]}]}}}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 2, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}, "awakened_attack_0_clone_0": {"frame": 2, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 3, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 23, "behind": false, "all": false, "skill_code": 23, "sound": 144, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 3, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 23, "behind": false, "all": false, "skill_code": 23, "sound": 144, "miss_sound": true}}
