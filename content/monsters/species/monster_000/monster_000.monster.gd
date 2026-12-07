extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 0
	scene = preload("res://content/monsters/species/monster_000/monster_000.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.0.name", "skill_name": "common/item_mon.dat:item_mon.group.0.entry.0.name"}
	data = {"attribute_group": 1, "ability_inputs": [2, 6, 5, 4, 3, 3], "attribute_inputs": [18, 6, 24, 4, 7, 4], "prime_portrait_position": 1231, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 20, "hits": [{"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}], "clones": [], "dash": 16, "dash_addend": 1, "sounds": []}], "skill": [{"animation": 15, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 21, "hits": [{"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}], "clones": [], "dash": 16, "dash_addend": 1, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0", "battle_attack_1"]
	skill_clips = ["battle_skill_0", "battle_skill_1"]
	awakened_attack_clips = ["awakened_attack_0", "awakened_attack_1"]
	awakened_skill_clips = ["awakened_skill_0", "awakened_skill_1"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_1_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_skill_1_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}, "awakened_attack_1_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_skill_1_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}}
