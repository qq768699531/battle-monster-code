extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 92
	scene = preload("res://content/monsters/species/monster_092/monster_092.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.92.name", "skill_name": "common/item_mon.dat:item_mon.group.92.entry.0.name"}
	data = {"kind": 1, "attribute_group": 5, "attribute_entry": 1, "ability_inputs": [12, 12, 16, 16, 15, 14], "attribute_inputs": [15, 2, 26, 6, 9, 3], "prime_portrait_position": 1331, "portrait_offset": [Vector2(0, 3), Vector2(0, 0)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 8, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 141, "miss_sound": true}], "clones": [{"frame": 5, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 4, "id": 140}]}], "skill": [{"animation": 15, "hits": [{"frame": 6, "percent": 100, "status": 7, "behind": false, "all": false, "skill_code": 7, "sound": 144, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 7}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 5, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}, "awakened_attack_0_clone_0": {"frame": 5, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 8, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 141, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 6, "percent": 100, "status": 7, "behind": false, "all": false, "skill_code": 7, "sound": 144, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 8, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 141, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 6, "percent": 100, "status": 7, "behind": false, "all": false, "skill_code": 7, "sound": 144, "miss_sound": true}}
