extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 51
	scene = preload("res://content/monsters/species/monster_051/monster_051.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.51.name", "skill_name": "common/item_mon.dat:item_mon.group.51.entry.0.name"}
	data = {"kind": 1, "attribute_group": 3, "attribute_entry": 1, "ability_inputs": [14, 14, 13, 11, 16, 15], "attribute_inputs": [16, 4, 22, 2, 11, 2], "prime_portrait_position": 1232, "portrait_offset": [Vector2(0, 2), Vector2(0, 0)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 5, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 5, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 129, "miss_sound": true}, {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 5, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 5, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 129, "miss_sound": true}, "battle_skill_0_hit_1": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 5, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 5, "percent": 50, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 129, "miss_sound": true}, "awakened_skill_0_hit_1": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}}
