extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 85
	scene = preload("res://content/monsters/species/monster_085/monster_085.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.85.name", "skill_name": "common/item_mon.dat:item_mon.group.85.entry.0.name"}
	data = {"kind": 1, "attribute_group": 4, "attribute_entry": 4, "ability_inputs": [46, 44, 44, 42, 42, 46], "attribute_inputs": [20, 8, 24, 6, 9, 10], "prime_portrait_position": 148, "portrait_offset": [Vector2(-4, 0), Vector2(-4, 0)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 11, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 11, "percent": 50, "status": 0, "behind": false, "all": true, "skill_code": 0, "sound": 129, "miss_sound": true}, {"frame": 17, "percent": 100, "status": 0, "behind": false, "all": true, "skill_code": 0, "sound": 130, "miss_sound": true}], "clones": [{"frame": 8, "animation": 21, "dash": 0, "dash_addend": 0, "all": true}], "hold_until_clones": true, "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0, "skill_target_flags": 65}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_skill_0_clone_0": "battle/action_006_clone_b", "awakened_skill_0_clone_0": "awakened/action_006_clone_b"}
	clone_events = {"battle_skill_0_clone_0": {"frame": 8, "animation": 21, "dash": 0, "dash_addend": 0, "all": true}, "awakened_skill_0_clone_0": {"frame": 8, "animation": 21, "dash": 0, "dash_addend": 0, "all": true}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 11, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 11, "percent": 50, "status": 0, "behind": false, "all": true, "skill_code": 0, "sound": 129, "miss_sound": true}, "battle_skill_0_hit_1": {"frame": 17, "percent": 100, "status": 0, "behind": false, "all": true, "skill_code": 0, "sound": 130, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 11, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 11, "percent": 50, "status": 0, "behind": false, "all": true, "skill_code": 0, "sound": 129, "miss_sound": true}, "awakened_skill_0_hit_1": {"frame": 17, "percent": 100, "status": 0, "behind": false, "all": true, "skill_code": 0, "sound": 130, "miss_sound": true}}
