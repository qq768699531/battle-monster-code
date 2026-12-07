extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 11
	scene = preload("res://content/monsters/species/monster_011/monster_011.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.11.name", "skill_name": "common/item_mon.dat:item_mon.group.11.entry.0.name"}
	data = {"attribute_group": 1, "attribute_entry": 2, "ability_inputs": [22, 27, 25, 24, 24, 23], "attribute_inputs": [20, 8, 26, 6, 9, 6], "prime_portrait_position": 733, "portrait_offset": [Vector2(0, 6), Vector2(0, 6)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [{"frame": 4, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 3, "id": 140}]}], "skill": [{"animation": 15, "hits": [{"frame": 16, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}], "clones": [{"frame": 13, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 12, "id": 140}]}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "battle_skill_0_clone_0": "battle/action_006_clone_b", "awakened_attack_0_clone_0": "awakened/action_005_clone_a", "awakened_skill_0_clone_0": "awakened/action_006_clone_b"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 4, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}, "battle_skill_0_clone_0": {"frame": 13, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}, "awakened_attack_0_clone_0": {"frame": 4, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}, "awakened_skill_0_clone_0": {"frame": 13, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 16, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 16, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}}
