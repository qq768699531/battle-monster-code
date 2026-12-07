extends "res://engine/data/monster_content/monster_content.gd"


func _init() -> void:
	id = 104
	scene = preload("res://content/monsters/species/monster_104/monster_104.tscn")
	text_keys = {"name": "common/item_mon.dat:item_mon.group.104.name", "skill_name": "common/item_mon.dat:item_mon.group.104.entry.0.name"}
	data = {"kind": 1, "attribute_group": 5, "attribute_entry": 3, "ability_inputs": [32, 31, 36, 36, 34, 34], "attribute_inputs": [17, 4, 28, 8, 11, 5], "prime_portrait_position": 1241, "idle_frames": 8, "battle_profile": {"attack": [{"animation": 14, "hits": [{"frame": 11, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}], "clones": [{"frame": 9, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": [{"frame": 3, "id": 134}]}], "skill": [{"animation": 15, "hits": [{"frame": 12, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}], "clones": [{"frame": 10, "animation": 21, "dash": 32, "dash_addend": 0, "all": false}], "dash": 0, "dash_addend": 0, "sounds": []}], "status": 0}}
	awakened = {"enabled": true}
	attack_clips = ["battle_attack_0"]
	skill_clips = ["battle_skill_0"]
	awakened_attack_clips = ["awakened_attack_0"]
	awakened_skill_clips = ["awakened_skill_0"]
	follow_clips = {"down": &"field/action_000_down", "up": &"field/action_001_up", "side": &"field/action_002_side"}
	clone_clips = {"battle_attack_0_clone_0": "battle/action_005_clone_a", "battle_skill_0_clone_0": "battle/action_006_clone_b", "awakened_attack_0_clone_0": "awakened/action_005_clone_a", "awakened_skill_0_clone_0": "awakened/action_006_clone_b"}
	clone_events = {"battle_attack_0_clone_0": {"frame": 9, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}, "battle_skill_0_clone_0": {"frame": 10, "animation": 21, "dash": 32, "dash_addend": 0, "all": false}, "awakened_attack_0_clone_0": {"frame": 9, "animation": 20, "dash": 32, "dash_addend": 0, "all": false}, "awakened_skill_0_clone_0": {"frame": 10, "animation": 21, "dash": 32, "dash_addend": 0, "all": false}}
	hit_events = {"battle_attack_0_hit_0": {"frame": 11, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "battle_skill_0_hit_0": {"frame": 12, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}, "awakened_attack_0_hit_0": {"frame": 11, "percent": 100, "status": 0, "behind": false, "all": false, "sound": 129, "miss_sound": true}, "awakened_skill_0_hit_0": {"frame": 12, "percent": 100, "status": 0, "behind": false, "all": false, "skill_code": 0, "sound": 130, "miss_sound": true}}
