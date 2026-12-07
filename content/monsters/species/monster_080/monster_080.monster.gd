extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 80
	scene = preload("res://content/monsters/species/monster_080/monster_080.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.80.name", "skill_name": "common/item_mon.dat:item_mon.group.80.entry.0.name"}
	data = {"kind": 1, "attribute_group": 4, "attribute_entry": 3, "ability_inputs": [35, 34, 33, 32, 31, 37], "attribute_inputs": [19, 7, 23, 5, 8, 9], "prime_portrait_position": 745, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 21, "hits": [{"frame": 2, "percent": 30, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, {"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "miss_sound": true}, {"frame": 10, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 6, "id": 135}, {"frame": 10, "id": 135}]}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0", "battle_skill_1"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0", "awakened_skill_1"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_1_hit_0": {"frame": 2, "percent": 30, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "battle_skill_1_hit_1": {"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "miss_sound": true}, "battle_skill_1_hit_2": {"frame": 10, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_1_hit_0": {"frame": 2, "percent": 30, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "awakened_skill_1_hit_1": {"frame": 6, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "miss_sound": true}, "awakened_skill_1_hit_2": {"frame": 10, "percent": 100, "status": 0, "behind": true, "all": false, "skill_code": 49, "miss_sound": true}}
