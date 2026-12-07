extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 116
	scene = preload("res://content/monsters/species/monster_116/monster_116.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.116.name", "skill_name": "common/item_mon.dat:item_mon.group.116.entry.0.name"}
	data = {"attribute_group": 6, "attribute_entry": 1, "ability_inputs": [13, 12, 12, 17, 15, 15], "attribute_inputs": [18, 3, 23, 7, 10, 4], "prime_portrait_position": 1133, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 5, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 11, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, {"frame": 15, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 5, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 11, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_1": {"frame": 15, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 5, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 11, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_1": {"frame": 15, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}}
