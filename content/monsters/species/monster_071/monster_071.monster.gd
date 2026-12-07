extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 71
	scene = preload("res://content/monsters/species/monster_071/monster_071.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.71.name", "skill_name": "common/item_mon.dat:item_mon.group.71.entry.0.name"}
	data = {"attribute_group": 4, "attribute_entry": 1, "ability_inputs": [16, 14, 13, 12, 11, 17], "attribute_inputs": [17, 5, 21, 3, 6, 7], "prime_portrait_position": 626, "portrait_offset": [Vector2(0, 5), Vector2(0, 0)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 20, "hits": [{"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 32, "dash_addend": 1, "sounds": []}], "skill": [{"animation": 15, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 21, "hits": [{"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}], "clones": [], "dash": 32, "dash_addend": 1, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0", "battle_attack_1"]
	skill_clips = ["battle_skill_0", "battle_skill_1"]
	awakened_attack_clips = ["awakened_attack_0", "awakened_attack_1"]
	awakened_skill_clips = ["awakened_skill_0", "awakened_skill_1"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_1_hit_0": {"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_1_hit_0": {"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}, "awakened_attack_1_hit_0": {"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_1_hit_0": {"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 135, "miss_sound": true}}
