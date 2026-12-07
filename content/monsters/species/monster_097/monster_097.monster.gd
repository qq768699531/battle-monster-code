extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 97
	scene = preload("res://content/monsters/species/monster_097/monster_097.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.97.name", "skill_name": "common/item_mon.dat:item_mon.group.97.entry.0.name"}
	data = {"kind": 1, "attribute_group": 5, "attribute_entry": 2, "ability_inputs": [22, 22, 26, 26, 25, 24], "attribute_inputs": [16, 3, 27, 7, 10, 4], "prime_portrait_position": 644, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 141, "miss_sound": true}], "clones": [{"frame": 7, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 5, "id": 134}]}], "skill": [{"animation": 15, "hits": [{"frame": 5, "percent": 100, "status": 15, "behind": false, "all": false, "skill_code": 15, "sound": 144, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 15, "skill_target_flags": 34}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 7, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}, "awakened_attack_0_clone_0": {"frame": 7, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 141, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 15, "behind": false, "all": false, "skill_code": 15, "sound": 144, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 141, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 15, "behind": false, "all": false, "skill_code": 15, "sound": 144, "miss_sound": true}}
