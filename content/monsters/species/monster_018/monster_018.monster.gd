extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 18
	scene = preload("res://content/monsters/species/monster_018/monster_018.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.18.name", "skill_name": "common/item_mon.dat:item_mon.group.18.entry.0.name"}
	data = {"attribute_group": 1, "attribute_entry": 4, "ability_inputs": [41, 47, 45, 45, 43, 42], "attribute_inputs": [22, 10, 28, 8, 11, 8], "prime_portrait_position": -236, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, {"frame": 9, "percent": 100, "status": 0, "behind": true, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 21, "hits": [{"frame": 0, "percent": 30, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, {"frame": 3, "percent": 50, "status": 0, "behind": true, "all": false, "skill_code": 49, "miss_sound": true}, {"frame": 9, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 3, "id": 135}, {"frame": 9, "id": 135}]}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0", "battle_skill_1"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0", "awakened_skill_1"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_attack_0_hit_1": {"frame": 9, "percent": 100, "status": 0, "behind": true, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_1_hit_0": {"frame": 0, "percent": 30, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "battle_skill_1_hit_1": {"frame": 3, "percent": 50, "status": 0, "behind": true, "all": false, "skill_code": 49, "miss_sound": true}, "battle_skill_1_hit_2": {"frame": 9, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_attack_0_hit_1": {"frame": 9, "percent": 100, "status": 0, "behind": true, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_1_hit_0": {"frame": 0, "percent": 30, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "awakened_skill_1_hit_1": {"frame": 3, "percent": 50, "status": 0, "behind": true, "all": false, "skill_code": 49, "miss_sound": true}, "awakened_skill_1_hit_2": {"frame": 9, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "miss_sound": true}}
