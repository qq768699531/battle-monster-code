extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 108
	scene = preload("res://content/monsters/species/monster_108/monster_108.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.108.name", "skill_name": "common/item_mon.dat:item_mon.group.108.entry.0.name"}
	data = {"kind": 1, "attribute_group": 5, "attribute_entry": 5, "ability_inputs": [53, 52, 57, 55, 54, 53], "attribute_inputs": [19, 6, 30, 10, 13, 7], "prime_portrait_position": 758, "portrait_offset": [Vector2(0, -2), Vector2(0, -2)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 10, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, {"frame": 18, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [{"frame": 0, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 12, "percent": 100, "status": 17, "behind": false, "all": false, "skill_code": 17, "sound": 144, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 17, "skill_target_flags": 34}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "awakened_attack_0_clone_0": "awakened/action_005_clone_a"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 0, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}, "awakened_attack_0_clone_0": {"frame": 0, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 10, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_attack_0_hit_1": {"frame": 18, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 12, "percent": 100, "status": 17, "behind": false, "all": false, "skill_code": 17, "sound": 144, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 10, "percent": 50, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_attack_0_hit_1": {"frame": 18, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 12, "percent": 100, "status": 17, "behind": false, "all": false, "skill_code": 17, "sound": 144, "miss_sound": true}}
