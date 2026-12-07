extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 106
	scene = preload("res://content/monsters/species/monster_106/monster_106.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.106.name", "skill_name": "common/item_mon.dat:item_mon.group.106.entry.0.name"}
	data = {"attribute_group": 5, "attribute_entry": 4, "ability_inputs": [42, 41, 47, 45, 45, 43], "attribute_inputs": [18, 5, 29, 9, 12, 6], "prime_portrait_position": 249, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 139, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [], "clones": [{"frame": 0, "animation": 22, "dash": 0, "dash_addend": 0, "all": true, "skip_first": true}], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 21, "hits": [{"frame": 8, "percent": 50, "status": 0, "behind": false, "all": true, "skill_code": 0, "sound": 142, "miss_sound": true}, {"frame": 11, "percent": 100, "status": 0, "behind": false, "all": true, "skill_code": 0}], "clones": [{"frame": 7, "animation": 23, "dash": 0, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0, "skill_target_flags": 65, "draw": {}}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0", "battle_skill_1"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0", "awakened_skill_1"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 139, "miss_sound": true}, "battle_skill_1_hit_0": {"frame": 8, "percent": 50, "status": 0, "behind": false, "all": true, "skill_code": 0, "sound": 142, "miss_sound": true}, "battle_skill_1_hit_1": {"frame": 11, "percent": 100, "status": 0, "behind": false, "all": true, "skill_code": 0}, "awakened_attack_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 139, "miss_sound": true}, "awakened_skill_1_hit_0": {"frame": 8, "percent": 50, "status": 0, "behind": false, "all": true, "skill_code": 0, "sound": 142, "miss_sound": true}, "awakened_skill_1_hit_1": {"frame": 11, "percent": 100, "status": 0, "behind": false, "all": true, "skill_code": 0}}
