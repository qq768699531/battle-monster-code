extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 88
	scene = preload("res://content/monsters/species/monster_088/monster_088.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.88.name", "skill_name": "common/item_mon.dat:item_mon.group.88.entry.0.name"}
	data = {"attribute_group": 5, "ability_inputs": [3, 2, 6, 5, 4, 3], "attribute_inputs": [14, 1, 25, 5, 8, 2], "prime_portrait_position": 1136, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 20, "hits": [{"frame": 3, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 150, "miss_sound": true}], "clones": [], "dash": 32, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 8, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 150, "miss_sound": true}, {"frame": 13, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "sound": 150, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0", "battle_attack_1"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0", "awakened_attack_1"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_1_hit_0": {"frame": 3, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 150, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 8, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 150, "miss_sound": true}, "battle_skill_0_hit_1": {"frame": 13, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "sound": 150, "miss_sound": true}, "awakened_attack_1_hit_0": {"frame": 3, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 150, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 8, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 150, "miss_sound": true}, "awakened_skill_0_hit_1": {"frame": 13, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "sound": 150, "miss_sound": true}}
