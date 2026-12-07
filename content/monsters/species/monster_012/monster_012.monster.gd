extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 12
	scene = preload("res://content/monsters/species/monster_012/monster_012.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.12.name", "skill_name": "common/item_mon.dat:item_mon.group.12.entry.0.name"}
	data = {"attribute_group": 1, "attribute_entry": 2, "ability_inputs": [21, 27, 25, 25, 23, 22], "attribute_inputs": [20, 8, 26, 6, 9, 6], "prime_portrait_position": 936, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}], "clones": [{"frame": 5, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 5, "percent": 100, "status": 1, "behind": false, "all": false, "skill_code": 1, "sound": 133, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 1, "draw": {"5": {"0": [{"x": 62, "y": 20, "height": 3, "colors": [4294967295, 4294967295, 4294967295, 3197176, 16316664], "bands": [0, 0, 0, 1]}], "1": [{"x": 62, "y": 24, "height": 11, "colors": [4294967295, 4294967295, 4294967295, 4294967295, 16316664], "bands": [0, 0, 0, 0]}], "2": [{"x": 62, "y": 22, "height": 7, "colors": [4294967295, 2138360, 3197176, 12118264, 16316664], "bands": [0, 1, 1, 1]}], "3": [{"x": 62, "y": 20, "height": 3, "colors": [4294967295, 4294967295, 4294967295, 3197176, 16316664], "bands": [0, 0, 0, 1]}]}}}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 5, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}, "awakened_attack_0_clone_0": {"frame": 5, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 1, "behind": false, "all": false, "skill_code": 1, "sound": 133, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 1, "behind": false, "all": false, "skill_code": 1, "sound": 133, "miss_sound": true}}
