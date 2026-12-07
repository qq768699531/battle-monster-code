extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 78
	scene = preload("res://content/monsters/species/monster_078/monster_078.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.78.name", "skill_name": "common/item_mon.dat:item_mon.group.78.entry.0.name"}
	data = {"attribute_group": 4, "attribute_entry": 2, "ability_inputs": [25, 25, 23, 22, 21, 27], "attribute_inputs": [18, 6, 22, 4, 7, 8], "prime_portrait_position": 138, "portrait_offset": [Vector2(0, 4), Vector2(0, 4)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 10, "percent": 100, "status": 0, "behind": true, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 7, "percent": 100, "status": 10, "behind": false, "all": false, "skill_code": 10, "sound": 133, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 10}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": true, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 10, "behind": false, "all": false, "skill_code": 10, "sound": 133, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": true, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 10, "behind": false, "all": false, "skill_code": 10, "sound": 133, "miss_sound": true}}
