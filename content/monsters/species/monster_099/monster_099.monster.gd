extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 99
	scene = preload("res://content/monsters/species/monster_099/monster_099.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.99.name", "skill_name": "common/item_mon.dat:item_mon.group.99.entry.0.name"}
	data = {"attribute_group": 5, "attribute_entry": 2, "ability_inputs": [23, 22, 27, 25, 24, 24], "attribute_inputs": [16, 3, 27, 7, 10, 4], "prime_portrait_position": 327, "portrait_offset": [Vector2(0, 4), Vector2(0, 4)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 4, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 130, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}, {"frame": 14, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 4, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 130, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}, "battle_skill_0_hit_1": {"frame": 14, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 4, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 130, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}, "awakened_skill_0_hit_1": {"frame": 14, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}}
