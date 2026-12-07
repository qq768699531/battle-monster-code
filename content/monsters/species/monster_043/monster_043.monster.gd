extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 43
	scene = preload("res://content/monsters/species/monster_043/monster_043.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.43.name", "skill_name": "common/item_mon.dat:item_mon.group.43.entry.0.name"}
	data = {"attribute_group": 2, "attribute_entry": 5, "ability_inputs": [56, 56, 55, 54, 52, 51], "attribute_inputs": [24, 10, 28, 8, 11, 10], "prime_portrait_position": -156, "portrait_offset": [Vector2(0, -2), Vector2(0, -2)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 8, "percent": 30, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, {"frame": 17, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, {"frame": 28, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 137, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 9, "percent": 100, "status": 48, "behind": false, "all": false, "skill_code": 48, "sound": 147, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 48}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 8, "percent": 30, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_attack_0_hit_1": {"frame": 17, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_attack_0_hit_2": {"frame": 28, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 137, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 9, "percent": 100, "status": 48, "behind": false, "all": false, "skill_code": 48, "sound": 147, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 8, "percent": 30, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_attack_0_hit_1": {"frame": 17, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_attack_0_hit_2": {"frame": 28, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 137, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 9, "percent": 100, "status": 48, "behind": false, "all": false, "skill_code": 48, "sound": 147, "miss_sound": true}}
