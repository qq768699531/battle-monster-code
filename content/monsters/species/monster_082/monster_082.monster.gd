extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 82
	scene = preload("res://content/monsters/species/monster_082/monster_082.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.82.name", "skill_name": "common/item_mon.dat:item_mon.group.82.entry.0.name"}
	data = {"attribute_group": 4, "attribute_entry": 3, "ability_inputs": [36, 34, 34, 32, 31, 36], "attribute_inputs": [19, 7, 23, 5, 8, 9], "prime_portrait_position": 638, "portrait_offset": [Vector2(0, 3), Vector2(0, 3)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}], "clones": [{"frame": 6, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 7, "percent": 100, "status": 11, "behind": false, "all": false, "skill_code": 11, "sound": 133, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 11, "draw": {"5": {"0": [{"x": 71, "y": 24, "height": 3, "colors": [4294967295, 4294967295, 4294967295, 3197176, 16316664], "bands": [0, 0, 0, 1]}], "1": [{"x": 71, "y": 28, "height": 11, "colors": [4294967295, 4294967295, 7395576, 12118264, 16316664], "bands": [0, 0, 1, 1]}], "2": [{"x": 71, "y": 28, "height": 11, "colors": [4294967295, 4294967295, 7395576, 12118264, 16316664], "bands": [0, 0, 1, 1]}], "3": [{"x": 71, "y": 26, "height": 7, "colors": [4294967295, 2138360, 3197176, 12118264, 16316664], "bands": [0, 1, 1, 1]}], "4": [{"x": 71, "y": 24, "height": 3, "colors": [4294967295, 4294967295, 4294967295, 3197176, 16316664], "bands": [0, 0, 0, 1]}]}}}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 6, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}, "awakened_attack_0_clone_0": {"frame": 6, "animation": 20, "dash": 0, "dash_addend": 0, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 11, "behind": false, "all": false, "skill_code": 11, "sound": 133, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 142, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 11, "behind": false, "all": false, "skill_code": 11, "sound": 133, "miss_sound": true}}
