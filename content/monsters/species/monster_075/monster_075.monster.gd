extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 75
	scene = preload("res://content/monsters/species/monster_075/monster_075.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.75.name", "skill_name": "common/item_mon.dat:item_mon.group.75.entry.0.name"}
	data = {"kind": 1, "attribute_group": 4, "attribute_entry": 2, "ability_inputs": [26, 25, 24, 22, 22, 26], "attribute_inputs": [18, 6, 22, 4, 7, 8], "prime_portrait_position": 1040, "portrait_offset": [Vector2(0, 3), Vector2(0, 3)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 5, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 139, "miss_sound": true}], "clones": [{"frame": 6, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_skill_0_clone_0": "battle/action_006_clone_b", "awakened_skill_0_clone_0": "awakened/action_006_clone_b"}
	clone_events = {"battle_skill_0_clone_0": {"frame": 6, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}, "awakened_skill_0_clone_0": {"frame": 6, "animation": 21, "dash": 32, "dash_addend": 1, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 5, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 139, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 5, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 9, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 139, "miss_sound": true}}
