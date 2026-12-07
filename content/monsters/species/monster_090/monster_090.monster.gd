extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 90
	scene = preload("res://content/monsters/species/monster_090/monster_090.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.90.name", "skill_name": "common/item_mon.dat:item_mon.group.90.entry.0.name"}
	data = {"kind": 1, "attribute_group": 5, "ability_inputs": [2, 2, 6, 5, 4, 3], "attribute_inputs": [14, 1, 25, 5, 8, 2], "prime_portrait_position": 1434, "portrait_offset": [Vector2(0, 2), Vector2(0, 0)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 4, "percent": 100, "status": 6, "behind": false, "all": false, "skill_code": 6, "sound": 151, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 6}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 4, "percent": 100, "status": 6, "behind": false, "all": false, "skill_code": 6, "sound": 151, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 4, "percent": 100, "status": 6, "behind": false, "all": false, "skill_code": 6, "sound": 151, "miss_sound": true}}
