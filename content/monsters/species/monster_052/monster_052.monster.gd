extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 52
	scene = preload("res://content/monsters/species/monster_052/monster_052.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.52.name", "skill_name": "common/item_mon.dat:item_mon.group.52.entry.0.name"}
	data = {"attribute_group": 3, "attribute_entry": 1, "ability_inputs": [15, 14, 13, 12, 16, 16], "attribute_inputs": [16, 4, 22, 2, 11, 2], "prime_portrait_position": 926, "portrait_offset": [Vector2(0, 4), Vector2(0, 0)], "idle_frames": 6, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}], "clones": [{"frame": 4, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 3, "id": 140}]}], "skill": [{"animation": 15, "hits": [{"frame": 5, "percent": 100, "status": 36, "behind": false, "all": false, "skill_code": 36, "sound": 136, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 36, "skill_target_flags": 34}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 4, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}, "awakened_attack_0_clone_0": {"frame": 4, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 36, "behind": false, "all": false, "skill_code": 36, "sound": 136, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 36, "behind": false, "all": false, "skill_code": 36, "sound": 136, "miss_sound": true}}
