extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 73
	scene = preload("res://content/monsters/species/monster_073/monster_073.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.73.name", "skill_name": "common/item_mon.dat:item_mon.group.73.entry.0.name"}
	data = {"attribute_group": 4, "attribute_entry": 1, "ability_inputs": [15, 14, 14, 13, 11, 16], "attribute_inputs": [17, 5, 21, 3, 6, 7], "prime_portrait_position": 546, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 20, "hits": [{"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 32, "dash_addend": 1, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 10, "percent": 100, "status": 30, "behind": false, "all": false, "skill_code": 30, "sound": 149, "miss_sound": true}], "clones": [{"frame": 7, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 30}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0", "battle_attack_1"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0", "awakened_attack_1"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_skill_0_clone_0": "battle/action_006_clone_b", "awakened_skill_0_clone_0": "awakened/action_006_clone_b"}
	clone_events = {"battle_skill_0_clone_0": {"frame": 7, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}, "awakened_skill_0_clone_0": {"frame": 7, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}}
	hit_events = {"battle_attack_1_hit_0": {"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 10, "percent": 100, "status": 30, "behind": false, "all": false, "skill_code": 30, "sound": 149, "miss_sound": true}, "awakened_attack_1_hit_0": {"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 10, "percent": 100, "status": 30, "behind": false, "all": false, "skill_code": 30, "sound": 149, "miss_sound": true}}
