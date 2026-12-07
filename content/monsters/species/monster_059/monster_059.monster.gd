extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 59
	scene = preload("res://content/monsters/species/monster_059/monster_059.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.59.name", "skill_name": "common/item_mon.dat:item_mon.group.59.entry.0.name"}
	data = {"attribute_group": 3, "attribute_entry": 3, "ability_inputs": [35, 33, 33, 32, 36, 36], "attribute_inputs": [18, 6, 24, 4, 13, 4], "prime_portrait_position": -627, "portrait_offset": [Vector2(-3, 4), Vector2(-3, 4)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 20, "hits": [{"frame": 0, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 7, "percent": 100, "status": 36, "behind": false, "all": false, "skill_code": 36, "sound": 136, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 36, "skill_target_flags": 34}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0", "battle_attack_1"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0", "awakened_attack_1"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_1_hit_0": {"frame": 0, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 36, "behind": false, "all": false, "skill_code": 36, "sound": 136, "miss_sound": true}, "awakened_attack_1_hit_0": {"frame": 0, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 36, "behind": false, "all": false, "skill_code": 36, "sound": 136, "miss_sound": true}}
