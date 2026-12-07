extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 2
	scene = preload("res://content/monsters/species/monster_002/monster_002.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.2.name", "skill_name": "common/item_mon.dat:item_mon.group.2.entry.0.name"}
	data = {"attribute_group": 1, "ability_inputs": [2, 6, 5, 4, 3, 2], "attribute_inputs": [18, 6, 24, 4, 7, 4], "prime_portrait_position": 1238, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 132, "miss_sound": true}], "clones": [{"frame": 4, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 4, "percent": 100, "status": 1, "behind": false, "all": false, "skill_code": 1, "sound": 133, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 1}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 4, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}, "awakened_attack_0_clone_0": {"frame": 4, "animation": 20, "dash": 32, "dash_addend": 1, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 132, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 4, "percent": 100, "status": 1, "behind": false, "all": false, "skill_code": 1, "sound": 133, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 6, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 132, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 4, "percent": 100, "status": 1, "behind": false, "all": false, "skill_code": 1, "sound": 133, "miss_sound": true}}
