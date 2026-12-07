extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 57
	scene = preload("res://content/monsters/species/monster_057/monster_057.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.57.name", "skill_name": "common/item_mon.dat:item_mon.group.57.entry.0.name"}
	data = {"attribute_group": 3, "attribute_entry": 3, "ability_inputs": [35, 34, 33, 32, 37, 35], "attribute_inputs": [18, 6, 24, 4, 13, 4], "prime_portrait_position": 1144, "portrait_offset": [Vector2(0, 2), Vector2(0, 1)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 8, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 12, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}], "clones": [{"frame": 9, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_skill_0_clone_0": "battle/action_006_clone_b", "awakened_skill_0_clone_0": "awakened/action_006_clone_b"}
	clone_events = {"battle_skill_0_clone_0": {"frame": 9, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}, "awakened_skill_0_clone_0": {"frame": 9, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 8, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 12, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 8, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 12, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}}
