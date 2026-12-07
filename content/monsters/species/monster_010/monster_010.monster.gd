extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 10
	scene = preload("res://content/monsters/species/monster_010/monster_010.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.10.name", "skill_name": "common/item_mon.dat:item_mon.group.10.entry.0.name"}
	data = {"attribute_group": 1, "attribute_entry": 2, "ability_inputs": [21, 26, 26, 24, 23, 23], "attribute_inputs": [20, 8, 26, 6, 9, 6], "prime_portrait_position": 1028, "portrait_offset": [Vector2(0, 5), Vector2(0, 5)], "idle_frames": 6, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 5, "percent": 100, "status": 35, "behind": false, "all": true, "skill_code": 35, "sound": 136, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 35, "skill_target_flags": 66}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_attack_0_hit_1": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 35, "behind": false, "all": true, "skill_code": 35, "sound": 136, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_attack_0_hit_1": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 35, "behind": false, "all": true, "skill_code": 35, "sound": 136, "miss_sound": true}}
