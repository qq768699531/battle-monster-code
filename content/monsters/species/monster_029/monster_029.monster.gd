extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 29
	scene = preload("res://content/monsters/species/monster_029/monster_029.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.29.name", "skill_name": "common/item_mon.dat:item_mon.group.29.entry.0.name"}
	data = {"attribute_group": 2, "attribute_entry": 1, "ability_inputs": [16, 15, 14, 14, 13, 11], "attribute_inputs": [20, 6, 24, 4, 7, 6], "prime_portrait_position": 1231, "portrait_offset": [Vector2(0, 3), Vector2(0, 0)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 8, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 145, "miss_sound": true}], "clones": [{"frame": 5, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 146, "miss_sound": true}], "clones": [{"frame": 6, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "battle_skill_0_clone_0": "battle/action_006_clone_b", "awakened_attack_0_clone_0": "awakened/action_005_clone_a", "awakened_skill_0_clone_0": "awakened/action_006_clone_b"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 5, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}, "battle_skill_0_clone_0": {"frame": 6, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}, "awakened_attack_0_clone_0": {"frame": 5, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}, "awakened_skill_0_clone_0": {"frame": 6, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 8, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 145, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 146, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 8, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 145, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 146, "miss_sound": true}}
