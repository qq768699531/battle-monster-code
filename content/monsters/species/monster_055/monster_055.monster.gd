extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 55
	scene = preload("res://content/monsters/species/monster_055/monster_055.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.55.name", "skill_name": "common/item_mon.dat:item_mon.group.55.entry.0.name"}
	data = {"attribute_group": 3, "attribute_entry": 2, "ability_inputs": [24, 24, 23, 22, 27, 25], "attribute_inputs": [17, 5, 23, 3, 12, 3], "prime_portrait_position": 1131, "portrait_offset": [Vector2(0, 5), Vector2(0, 5)], "idle_frames": 6, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}], "clones": [{"frame": 6, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 5, "id": 140}]}], "skill": [{"animation": 15, "hits": [{"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}], "clones": [{"frame": 7, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 6, "id": 140}]}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "battle_skill_0_clone_0": "battle/action_006_clone_b", "awakened_attack_0_clone_0": "awakened/action_005_clone_a", "awakened_skill_0_clone_0": "awakened/action_006_clone_b"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 6, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}, "battle_skill_0_clone_0": {"frame": 7, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}, "awakened_attack_0_clone_0": {"frame": 6, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}, "awakened_skill_0_clone_0": {"frame": 7, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 10, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}}
