extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 32
	scene = preload("res://content/monsters/species/monster_032/monster_032.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.32.name", "skill_name": "common/item_mon.dat:item_mon.group.32.entry.0.name"}
	data = {"attribute_group": 2, "attribute_entry": 2, "ability_inputs": [26, 26, 24, 23, 23, 21], "attribute_inputs": [21, 7, 25, 5, 8, 7], "prime_portrait_position": 728, "portrait_offset": [Vector2(0, 5), Vector2(0, 5)], "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "skill": [{"animation": 15, "hits": [{"frame": 6, "percent": 100, "status": 12, "behind": false, "all": false, "skill_code": 12, "sound": 143, "miss_sound": true}], "clones": [], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 12, "skill_target_flags": 34}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {}
	clone_events = {}
	hit_events = {"battle_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 6, "percent": 100, "status": 12, "behind": false, "all": false, "skill_code": 12, "sound": 143, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 7, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 135, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 6, "percent": 100, "status": 12, "behind": false, "all": false, "skill_code": 12, "sound": 143, "miss_sound": true}}
