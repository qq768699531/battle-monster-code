extends "res://tests/unit/gut_case.gd"

const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const FieldAction = preload("res://game/field/runtime/field_action/field_action.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryMusic = preload("res://game/field/runtime/story_runtime/story_music.gd")

class FieldSlot extends RefCounted:
	var map_id := 148
	var tile := Vector2i(8, 9)
	var saved_track := 0

	func load_slot(_slot: int) -> Dictionary:
		var progress := Story.initial_progress(0, 2)
		Story.place_hero(progress, map_id, tile)
		progress.eventId = 9999
		progress.music = saved_track
		progress.monsters = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
			"nickname": 0, "experience": 0, "hp": 100, "sp": 100}]
		progress.partyOrder = [0]
		return {"status": "ready", "progress": progress}


class GuildEvent extends WorldResources:
	func has_event(id: int) -> bool:
		return id == 9999

	func load_event(_id: int) -> Variant:
		return {"trigger": {"kind": "INTERACT_LATCH", "arguments": [46, 0, 0, 0, 0]},
			"actions": [
				{"kind": "MUSIC", "arguments": [12, 0, 0, 0, 0]},
				{"kind": "DIALOGUE", "arguments": [0, 0, 0, 0, 0]},
				{"kind": "MUSIC", "arguments": [0, 0, 0, 0, 0]},
				{"kind": "DIALOGUE", "arguments": [0, 0, 0, 0, 0]},
			]}

	func load_dialogue(_source: String) -> Variant:
		return dialogue("npc/npc0046.cht")


class ResumedEvent extends GuildEvent:
	func load_event(_id: int) -> Variant:
		return {"trigger": {"kind": "INTERACT_LATCH", "arguments": [46, 0, 0, 0, 0]},
			"actions": [{"kind": "MUSIC", "arguments": [14, 0, 0, 0, 0]},
				{"kind": "WAIT", "arguments": [16, 0, 0, 0, 0]}]}


class GuildFight extends GuildEvent:
	func load_event(_id: int) -> Variant:
		return {"trigger": {"kind": "INTERACT_LATCH", "arguments": [46, 0, 0, 0, 0]},
			"actions": [{"kind": "BATTLE", "arguments": [60, 0, 0, 0, 0]}]}


class ScoredFight extends GuildEvent:
	func load_event(_id: int) -> Variant:
		return {"trigger": {"kind": "INTERACT_LATCH", "arguments": [46, 0, 0, 0, 0]},
			"actions": [
				{"kind": "MUSIC", "arguments": [13, 0, 0, 0, 0]},
				{"kind": "DIALOGUE", "arguments": [0, 0, 0, 0, 0]},
				{"kind": "BATTLE", "arguments": [60, 0, 0, 0, 0]},
				{"kind": "DIALOGUE", "arguments": [0, 0, 0, 0, 0]},
			]}


func _start_field(resources: WorldResources, tracks: Array[int], slot := FieldSlot.new()) -> Node:
	assert_true(resources.initialize(AssetCatalog))
	var field := FieldScene.instantiate()
	add_child_autofree(field)
	field.music_requested.connect(func(track: int) -> void: tracks.append(track))
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	for actor: Dictionary in field.story.progress.actors:
		if actor.id == 0:
			actor.lastDirection = FieldAction.Facing.RIGHT
	return field


func test_guild_dialogue_keeps_airship_service_music_until_back_on_map() -> void:
	var tracks: Array[int] = []
	var field := _start_field(WorldResources.new(), tracks)
	assert_eq(tracks, [110])
	assert_true(field.interact_npc())
	assert_eq(field.dialogue.get("npc_id"), 46)
	assert_eq(tracks, [110, 111])
	assert_true(field.cancel_dialogue())
	assert_eq(field.service_page, field.ServicePage.GUILD)
	assert_eq(tracks, [110, 111], "对话接公会页不能短暂切回行走曲")
	field.close_service_page()
	assert_eq(tracks, [110, 111, 110])


func test_same_guild_npc_with_event_music_resumes_dialogue_then_map() -> void:
	var tracks: Array[int] = []
	var field := _start_field(GuildEvent.new(), tracks)
	assert_true(field.interact_npc())
	assert_eq(tracks, [110, 112], "剧情指定曲优先于飞艇对话曲")
	assert_true(field.cancel_dialogue())
	assert_eq(tracks, [110, 112, 111], "事件曲清除后仍在对话")
	assert_true(field.cancel_dialogue())
	assert_eq(tracks, [110, 112, 111, 110])


func test_trigger_reactivates_saved_music_even_when_opcode_repeats_the_same_id() -> void:
	var slot := FieldSlot.new()
	slot.saved_track = 14
	var tracks: Array[int] = []
	var field := _start_field(ResumedEvent.new(), tracks, slot)
	assert_eq(tracks, [110], "存档停在触发器时忽略旧曲")
	assert_true(field.interact_npc())
	assert_eq(tracks, [110, 114], "从触发器进入执行态时重新判断事件曲")


func test_music_rules_choose_without_changing_inputs() -> void:
	var progress := {"mapId": 38, "cursor": 1, "music": 7}
	var map := {"info": {"map_group": 0}}
	var original := progress.duplicate(true)
	var original_map := map.duplicate(true)
	assert_eq([StoryMusic.current_music_id(progress, map, false, AssetCatalog.music_rules),
		StoryMusic.current_music_id(progress, map, true, AssetCatalog.music_rules)], [107, 104],
		"执行中播放事件曲，链结束即使保留事件曲也回地图曲")
	assert_eq([progress, map], [original, original_map], "选择曲目不修改输入")
	progress["cursor"] = 0
	assert_eq(StoryMusic.current_music_id(progress, map, false, AssetCatalog.music_rules), 104,
		"等待触发时回地图曲")


func test_music_rules_handle_absent_map_and_cleared_track() -> void:
	var progress := {"mapId": 38, "cursor": 1, "music": -1}
	assert_eq(StoryMusic.current_music_id(progress, {}, false, AssetCatalog.music_rules), 0,
		"没有地图曲时不请求播放")
	progress["mapId"] = 36
	assert_eq(StoryMusic.current_music_id(progress, {}, false, AssetCatalog.music_rules), 102,
		"城镇曲不依赖地图组")


func test_music_rules_are_content_driven_and_reject_invalid_data() -> void:
	var rules := AssetCatalog.music_rules.duplicate(true) as StoryMusic.MusicRules
	rules.town_track = 120
	rules.battle_track = 121
	rules.interaction_track = 122
	rules.guild_battle_track = 123
	var progress := {"mapId": 36}
	assert_eq(StoryMusic.default_music_id(progress, {}, rules), 120)
	assert_eq(StoryMusic.battle_music_id(BattleModel.Kind.WILD, rules), 121)
	assert_eq(StoryMusic.default_music_id(progress, {}, rules, StoryMusic.Context.MONSTER_OFFICE), 122)
	assert_eq(StoryMusic.battle_music_id(BattleModel.Kind.GUILD, rules), 123)
	rules.interaction_track = 0
	assert_eq(StoryMusic.default_music_id(progress, {}, rules), 0)
	assert_push_error("地图音乐配置不完整")
	rules.interaction_track = 122
	rules.town_track = 0
	assert_eq(StoryMusic.default_music_id(progress, {}, rules), 0)
	assert_push_error("地图音乐配置不完整")


func test_map_group_and_dialogue_music_for_all_native_groups() -> void:
	var rules := AssetCatalog.music_rules
	var progress := {"mapId": 38, "cursor": 0, "music": 14}
	var walking := [104, 106, 107, 105, 106, 103, 110]
	var talking := [104, 106, 107, 105, 106, 103, 111]
	for group in walking.size():
		var map := {"info": {"map_group": group}}
		assert_eq(StoryMusic.current_music_id(progress, map, false, rules), walking[group])
		assert_eq(StoryMusic.current_music_id(progress, map, false, rules,
			StoryMusic.Context.INTERACTION), talking[group])
	for town in [6, 36, 66]:
		progress.mapId = town
		assert_eq(StoryMusic.default_music_id(progress, {"info": {"map_group": 6}}, rules,
			StoryMusic.Context.INTERACTION), 102)
		assert_eq(StoryMusic.default_music_id(progress, {}, rules, StoryMusic.Context.MONSTER_OFFICE), 111)


func test_warp_reselects_music_but_same_track_and_town_shop_do_not_restart_it() -> void:
	var resources := WorldResources.new()
	var tracks: Array[int] = []
	var field := _start_field(resources, tracks)
	for id in [6, 36, 36]:
		assert_true(field.story.after_move(resources.load_map(id), {"x": 20, "y": 6}, true))
		field.advance(0.05)
	assert_eq(tracks, [110, 102])
	for actor: Dictionary in field.story.progress.actors:
		if actor.id == 0:
			actor.lastDirection = FieldAction.Facing.RIGHT
	assert_true(field.interact_npc())
	assert_eq(field.dialogue.get("npc_id"), 47)
	assert_true(field.cancel_dialogue())
	assert_eq(field.service_page, field.ServicePage.SHOP)
	field.close_service_page()
	assert_eq(tracks, [110, 102])
	assert_true(field.story.after_move(resources.load_map(148), {"x": 8, "y": 9}, true))
	field.advance(0.05)
	assert_eq(tracks, [110, 102, 110])


func test_script_tracks_override_all_field_contexts_only_while_running() -> void:
	var rules := AssetCatalog.music_rules
	var map := {"info": {"map_group": 6}}
	for track in [7, 12, 13, 14]:
		var progress := {"mapId": 148, "cursor": 1, "music": track}
		for context in StoryMusic.Context.values():
			assert_eq(StoryMusic.current_music_id(progress, map, false, rules, context), 100 + track)
		assert_eq(StoryMusic.current_music_id(progress, map, true, rules, StoryMusic.Context.INTERACTION), 111)
		progress.cursor = 0
		assert_eq(StoryMusic.current_music_id(progress, map, false, rules), 110)


## 原版 GameCanvas_mdaPlay 仅在类型 2、10 播放 08_battle。
func test_battle_music_matches_the_battle_mode() -> void:
	var rules := AssetCatalog.music_rules
	for kind in [BattleModel.Kind.WILD, BattleModel.Kind.ISLAND]:
		assert_eq(StoryMusic.battle_music_id(kind, rules), 108)
	for kind in [BattleModel.Kind.GUILD, BattleModel.Kind.GUILD_EVENT, BattleModel.Kind.QUICK,
			BattleModel.Kind.RANKED, BattleModel.Kind.FRIENDLY, BattleModel.Kind.CHALLENGE,
			BattleModel.Kind.REMATCH]:
		assert_eq(StoryMusic.battle_music_id(kind, rules), 109)


func _wait_for_battle(field: Node) -> bool:
	for frame in 240:
		if field.battle_view != null and field.encounter_view == null:
			break
		await get_tree().physics_frame
	assert_not_null(field.battle_view)
	assert_null(field.encounter_view)
	return field.battle_view != null and field.encounter_view == null


func test_guild_event_uses_rank_music_on_entry_and_resumes_map_after_win() -> void:
	var tracks: Array[int] = []
	var field := _start_field(GuildFight.new(), tracks)
	assert_true(field.interact_npc())
	assert_eq(tracks, [110], "转场准备期间保留原曲")
	if not await _wait_for_battle(field):
		return
	assert_eq(tracks, [110, 109])
	field.battle_view.battle_music_requested.emit()
	assert_eq(tracks.back(), 109, "中断后恢复同一场公会战的曲目")
	field.story.combat.result = "won"
	field.battle_view.completed.emit({"result": "won"})
	assert_eq(tracks.back(), 110)


func test_rank_challenge_switches_directly_from_guild_to_rank_then_airship() -> void:
	var tracks: Array[int] = []
	var field := _start_field(WorldResources.new(), tracks)
	assert_true(field.interact_npc())
	assert_true(field.cancel_dialogue())
	for frame in 90:
		if not field.guild_menu_view.window.is_transitioning():
			break
		await get_tree().physics_frame
	field.press(KEY_ENTER)
	for frame in 90:
		if field.guild_challenge_view != null:
			break
		await get_tree().physics_frame
	assert_not_null(field.guild_challenge_view)
	if field.guild_challenge_view == null:
		return
	var opponents := preload("res://game/field/guild/guild_battle/guild_battle.gd").enemy_constructors(
		AssetCatalog.load_gameplay_catalog(), 99)
	field.guild_challenge_view.started.emit(opponents.constructors)
	assert_eq(tracks, [110, 111], "确认挑战后，战斗画布打开前不切回行走曲")
	if not await _wait_for_battle(field):
		return
	assert_eq(tracks, [110, 111, 109])
	field.story.combat.result = "won"
	field.battle_view.completed.emit({"result": "won"})
	assert_eq(tracks, [110, 111, 109, 110])


func test_active_event_music_has_priority_when_battle_stays_in_same_event() -> void:
	var tracks: Array[int] = []
	var field := _start_field(ScoredFight.new(), tracks)
	assert_true(field.interact_npc())
	assert_eq(tracks, [110, 113])
	assert_true(field.cancel_dialogue())
	if not await _wait_for_battle(field):
		return
	assert_eq(tracks.back(), 113, "事件步号仍大于零，指定曲优先于战斗默认曲")
	field.story.combat.result = "won"
	field.battle_view.completed.emit({"result": "won"})
	assert_eq(tracks.back(), 113)
	assert_true(field.cancel_dialogue())
	assert_eq(tracks.back(), 110)


## 保留精灵专家的真实交互，将地图组与飞艇分开，避免用飞艇对话分支误通过管理所测试。
class IndoorOffice extends WorldResources:
	func load_music_rules() -> Resource:
		var rules := super.load_music_rules().duplicate(true) as StoryMusic.MusicRules
		rules.airship_map_group = 7
		rules.tracks_by_map_group[6] = 103
		return rules


func test_monster_office_and_both_workshops_share_their_own_music() -> void:
	var slot := FieldSlot.new()
	slot.tile = Vector2i(15, 8)
	var tracks: Array[int] = []
	var field := _start_field(IndoorOffice.new(), tracks, slot)
	assert_true(field.interact_npc())
	assert_eq(field.dialogue.get("npc_id"), 50)
	assert_eq(tracks, [103])
	assert_true(field.cancel_dialogue())
	assert_eq(field.service_page, field.ServicePage.MONSTER_MENU)
	assert_eq(tracks, [103, 111])
	field.press(KEY_ENTER)
	assert_eq(field.service_page, field.ServicePage.MONSTER_MIX)
	field.close_service_page()
	field.press(KEY_DOWN)
	field.press(KEY_ENTER)
	assert_eq(field.service_page, field.ServicePage.MONSTER_ENCHANT)
	field.close_service_page()
	assert_eq(tracks, [103, 111])
	field.close_service_page()
	assert_eq(tracks, [103, 111, 103])


func test_airship_expert_dialogue_flows_into_office_without_restarting() -> void:
	var slot := FieldSlot.new()
	slot.tile = Vector2i(15, 8)
	var tracks: Array[int] = []
	var field := _start_field(WorldResources.new(), tracks, slot)
	assert_true(field.interact_npc())
	assert_eq(tracks, [110, 111])
	for press in 32:
		if field.dialogue.is_empty():
			break
		assert_true(field.confirm_dialogue())
	assert_eq(field.service_page, field.ServicePage.MONSTER_MENU)
	assert_eq(tracks, [110, 111])
	field.press(KEY_ESCAPE)
	assert_eq(tracks, [110, 111, 110])


class WorkshopSlot extends FieldSlot:
	func load_slot(slot: int) -> Dictionary:
		var loaded := super.load_slot(slot)
		var progress: Dictionary = loaded.progress
		progress.parameter.moneyBalance = 1000
		for id in [1, 2]:
			progress.monsters.append({"species": id, "level": 5, "brainCurrent": 1, "brainLimit": 99,
				"nickname": 0, "nativeArguments": [id, 5, 0, -1, 0], "experience": 0})
		progress.monsters[0].brainCurrent = 1
		progress.monsters[0].brainLimit = 99
		var species := AssetCatalog.load_gameplay_catalog().monster(49)
		var item := MonsterGrowth.attribute_enhancer_id(species, AssetCatalog.default_enhancer_item_indexes())
		progress.inventory[str(item)] = 10
		return loaded

	func save(_slot: int, _state: Dictionary) -> int:
		return OK


func test_mix_success_and_failure_play_over_uninterrupted_music() -> void:
	_check_workshop_audio(false, 0, 119)
	_check_workshop_audio(false, 99, 120)


func test_enchant_success_and_failure_play_over_uninterrupted_music() -> void:
	_check_workshop_audio(true, 0, 121)
	_check_workshop_audio(true, 99, 120)


func _check_workshop_audio(enchant: bool, roll: int, expected: int) -> void:
	var slot := WorkshopSlot.new()
	slot.tile = Vector2i(15, 8)
	var tracks: Array[int] = []
	var field := _start_field(WorldResources.new(), tracks, slot)
	AudioManager.activate(field)
	AudioManager.apply_settings(field, {"volume": 2, "sound_mode": AudioManager.SoundMode.ALL})
	AudioManager.play_music(field, tracks.back())
	field.music_requested.connect(func(id: int): AudioManager.play_music(field, id))
	var sounds: Array[int] = []
	field.effect_requested.connect(func(id: int):
		sounds.append(id)
		AudioManager.play_effect(field, id))
	var music: AudioStreamPlayer = AudioManager.find_child("Music", false, false)
	assert_true(field.interact_npc())
	assert_true(field.cancel_dialogue())
	assert_eq(music.stream.resource_path.get_file(), "11_air2.ogg")
	var playback := music.get_stream_playback()
	if enchant:
		field.press(KEY_DOWN)
	field.press(KEY_ENTER)
	var page: Control = field.monster_service_view
	page.stop_transition()
	page.random_roll = func() -> int: return roll
	assert_same(music.get_stream_playback(), playback)
	if not enchant:
		for key in ["Enter", "ArrowRight", "Enter", "Space"]:
			assert_true(page.handle_key(key))
	else:
		assert_true(page.handle_key("Enter"))
	for key in ["ArrowDown", "Enter"]:
		assert_true(page.handle_key(key))
	assert_eq(page.sub_state, page.Phase.RUNNING)
	page.run_player.advance(1.2)
	assert_eq(sounds, [], "第 24 帧不提前播结果音")
	page.run_player.advance(0.051)
	assert_eq(page.sub_state, page.Phase.FAILED if roll == 99 else page.Phase.SUCCEEDED)
	assert_eq(sounds, [expected])
	assert_true(AudioManager.is_effect_playing(expected))
	assert_same(music.get_stream_playback(), playback)
	assert_true(music.playing and not music.stream_paused)
	page.run_player.advance(0.5)
	assert_eq(sounds, [expected], "结果停留期间不重复播放")
	field.close_service_page()
	assert_same(music.get_stream_playback(), playback)
	field.close_service_page()
	assert_eq(tracks, [110, 111, 110])
	assert_eq(music.stream.resource_path.get_file(), "10_air1.ogg")
	AudioManager.stop_all(field)


func test_forest_encounter_and_escape_restore_forest_music() -> void:
	var tracks: Array[int] = []
	var slot := FieldSlot.new()
	slot.map_id = 38
	slot.tile = Vector2i(32, 5)
	var field := _start_field(WorldResources.new(), tracks, slot)
	field.advance(0.05)
	assert_eq(tracks, [104])
	if not await _wait_for_battle(field):
		return
	assert_eq(field.story.combat.kind, BattleModel.Kind.WILD)
	assert_eq(tracks, [104, 108])
	field.battle_view.battle_music_requested.emit()
	assert_eq(tracks.back(), 108)
	field.story.combat.result = "escaped"
	field.battle_view.completed.emit({"result": "escaped"})
	assert_eq(tracks.back(), 104)
