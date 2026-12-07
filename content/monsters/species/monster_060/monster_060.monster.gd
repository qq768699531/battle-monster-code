extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 60
	scene = preload("res://content/monsters/species/monster_060/monster_060.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.60.name", "skill_name": "common/item_mon.dat:item_mon.group.60.entry.0.name"}
	data = {"kind": 1, "attribute_group": 3, "attribute_entry": 3, "ability_inputs": [34, 34, 32, 31, 36, 36], "attribute_inputs": [18, 6, 24, 4, 13, 4], "prime_portrait_position": 1140, "portrait_offset": [Vector2(0, 3), Vector2(0, 3)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [{"frame": 7, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 6, "id": 140}]}], "skill": [{"animation": 15, "hits": [{"frame": 7, "percent": 100, "status": 20, "behind": false, "all": false, "skill_code": 20, "sound": 144, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 20, "skill_target_flags": 34}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 7, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}, "awakened_attack_0_clone_0": {"frame": 7, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 20, "behind": false, "all": false, "skill_code": 20, "sound": 144, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 20, "behind": false, "all": false, "skill_code": 20, "sound": 144, "miss_sound": true}}
