extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 123
	scene = preload("res://content/monsters/species/monster_123/monster_123.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.123.name", "skill_name": "common/item_mon.dat:item_mon.group.123.entry.0.name"}
	data = {"attribute_group": 6, "attribute_entry": 3, "ability_inputs": [34, 33, 32, 37, 35, 35], "attribute_inputs": [20, 5, 25, 9, 12, 6], "prime_portrait_position": 228, "portrait_offset": [Vector2(1, 4), Vector2(0, 4)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 139, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 7, "percent": 100, "status": 43, "behind": false, "all": false, "skill_code": 43, "sound": 147, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 43}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 139, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 43, "behind": false, "all": false, "skill_code": 43, "sound": 147, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 139, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 7, "percent": 100, "status": 43, "behind": false, "all": false, "skill_code": 43, "sound": 147, "miss_sound": true}}
