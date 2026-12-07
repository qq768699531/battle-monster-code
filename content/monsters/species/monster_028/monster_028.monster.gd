extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 28
	scene = preload("res://content/monsters/species/monster_028/monster_028.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.28.name", "skill_name": "common/item_mon.dat:item_mon.group.28.entry.0.name"}
	data = {"kind": 1, "attribute_group": 2, "attribute_entry": 1, "ability_inputs": [17, 15, 15, 13, 12, 12], "attribute_inputs": [20, 6, 24, 4, 7, 6], "prime_portrait_position": 1437, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 5, "percent": 100, "status": 22, "behind": false, "all": false, "skill_code": 22, "sound": 144, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 22}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 22, "behind": false, "all": false, "skill_code": 22, "sound": 144, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 5, "percent": 100, "status": 22, "behind": false, "all": false, "skill_code": 22, "sound": 144, "miss_sound": true}}
