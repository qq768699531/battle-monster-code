extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 120
	scene = preload("res://content/monsters/species/monster_120/monster_120.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.120.name", "skill_name": "common/item_mon.dat:item_mon.group.120.entry.0.name"}
	data = {"kind": 1, "attribute_group": 6, "attribute_entry": 2, "ability_inputs": [23, 23, 21, 26, 26, 24], "attribute_inputs": [19, 4, 24, 8, 11, 5], "prime_portrait_position": 942, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 8, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, {"frame": 13, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 8, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_1": {"frame": 13, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "sound": 135, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 8, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_1": {"frame": 13, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "sound": 135, "miss_sound": true}}
