extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 33
	scene = preload("res://content/monsters/species/monster_033/monster_033.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.33.name", "skill_name": "common/item_mon.dat:item_mon.group.33.entry.0.name"}
	data = {"attribute_group": 2, "attribute_entry": 2, "ability_inputs": [27, 25, 24, 24, 23, 22], "attribute_inputs": [21, 7, 25, 5, 8, 7], "prime_portrait_position": 238, "portrait_offset": [Vector2(0, 4), Vector2(0, 4)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}, {"animation": 20, "hits": [{"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 32, "dash_addend": 1, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 6, "percent": 100, "status": 46, "behind": false, "all": false, "skill_code": 46, "sound": 147, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 46}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0", "battle_attack_1"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0", "awakened_attack_1"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_1_hit_0": {"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 6, "percent": 100, "status": 46, "behind": false, "all": false, "skill_code": 46, "sound": 147, "miss_sound": true}, "awakened_attack_1_hit_0": {"frame": 2, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 6, "percent": 100, "status": 46, "behind": false, "all": false, "skill_code": 46, "sound": 147, "miss_sound": true}}
