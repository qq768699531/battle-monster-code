extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 40
	scene = preload("res://content/monsters/species/monster_040/monster_040.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.40.name", "skill_name": "common/item_mon.dat:item_mon.group.40.entry.0.name"}
	data = {"attribute_group": 2, "attribute_entry": 4, "ability_inputs": [47, 45, 45, 43, 42, 41], "attribute_inputs": [23, 9, 27, 7, 10, 9], "prime_portrait_position": 246, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 7, "percent": 100, "status": 13, "behind": false, "all": false, "skill_code": 13, "sound": 143, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 13, "skill_target_flags": 34}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 13, "behind": false, "all": false, "skill_code": 13, "sound": 143, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 13, "behind": false, "all": false, "skill_code": 13, "sound": 143, "miss_sound": true}}
