extends "res://tests/unit/gut_case.gd"

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const FieldMap = preload("res://game/field/map/map.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const StoryMusic = preload("res://game/field/runtime/story_runtime/story_music.gd")
const IslandRulesConfig = preload(
	"res://game/field/runtime/story_runtime/island_rules/island_rules.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const FieldActors = preload("res://game/field/runtime/field_actors/field_actors.gd")
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")
const FieldCamera = preload("res://game/field/runtime/field_camera/field_camera.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const BattleView = preload("res://game/battle/presentation/battle_view/battle_view.gd")
const BattleScene = preload("res://game/battle/combat/battle.tscn")
const Settlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")
const QuestReward = preload("res://game/field/quests/quest_reward/quest_reward.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const ExperienceProgress = preload("res://game/growth/experience_progress/experience_progress.gd")
const Book = preload("res://game/menu/book/book_model/book_model.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
const MapEffectCatalog = preload("res://game/field/map/map_effect_catalog/map_effect_catalog.gd")
const QuestMarkModel = preload("res://game/field/quests/quest_mark/quest_mark.gd")
const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const MessageStackScene = preload("res://engine/ui/message_stack/message_stack.tscn")
const MonsterAttribute = preload("res://game/monsters/monster_attribute/monster_attribute.gd")
## `item_basic.dat` 第 1 组第 3 号在原生表里的 `ui_item` 帧号（记录第 133 字节，`gameplay.tres` 同值）。
const CONSUMABLE_ICON_FRAME := 3


func _complete_scene_timeline(story: StoryRuntime) -> void:
	if story._pending.get("kind") != "timeline":
		return
	story.complete_scene_segment(int(story._pending.get("id", -1)))


class NoticeStack extends Control:
	var messages: Array[String] = []
	var _previous: Node

	func _enter_tree() -> void:
		_previous = MessageStack.active
		MessageStack.active = self

	func _exit_tree() -> void:
		MessageStack.active = _previous

	func push(_icon: int, text: String) -> void:
		messages.append(text)


class ErrorCaptureField extends FieldRuntime:
	var input_cleared: bool = false

	func _clear_walk_input() -> void:
		input_cleared = true


class SaveFailureField extends ErrorCaptureField:
	func _persist_state(_state: Dictionary, _save_location: bool = true) -> int:
		return ERR_CANT_CREATE


class FieldInputEntry extends "res://game/prime/entry/entry.gd":
	func _ready() -> void:
		set_process(false)
		set_process_input(true)


class CaptureField extends Node:
	func capture_frame(_stage: int, _frame: int) -> void:
		pass

class CaptureView extends BattleView:
	var notice := ""
	func _set_note(text: String) -> void:
		notice = text

class SettlementField extends FieldRuntime:
	func _drain_effects() -> bool:
		return true


class SettlementBattleView extends BattleView:
	@onready var result_page: Control = $Result


class IslandStoryBattleField extends SettlementField:
	func _refresh() -> void:
		pass

class FixtureProvider extends RefCounted:
	var events: Dictionary = {}
	var maps: Dictionary = {
		0: {"id": 0, "info": {"name_text": "起点地图", "npcs": [], "monster_spawns": []}},
	}
	var gameplay: GameplayData = Fixtures.battle_catalog()
	var dialogue: Dictionary = {"groups": [{"records": [{"text": "原对话 fixture"}]}]}

	func _resource(payload: Dictionary) -> Resource:
		var resource := Resource.new()
		resource.set_meta("payload", payload)
		return resource

	func load_map(id: int) -> Resource:
		return _resource(maps.get(id, {}))

	func load_event(id: int) -> Resource:
		if not events.has(id):
			return _resource({})
		var records: Array = events[id]["records"]
		if records.is_empty():
			return _resource({"trigger": null, "actions": []})
		var actions: Array = []
		for record: Dictionary in records.slice(1):
			actions.append(_fixture_step(record, Story.Op))
		return _resource({"trigger": _fixture_step(records[0], Story.Trigger),
			"actions": actions, "preserved_data": ""})

	func _fixture_step(record: Dictionary, kinds: Dictionary) -> Dictionary:
		return {"kind": kinds.find_key(record["kind"]), "arguments": record["arguments"]}

	func has_event(id: int) -> bool:
		return events.has(id)

	func load_dialogue(_id: String) -> Resource:
		return _resource(dialogue)

	func load_gameplay() -> GameplayData:
		return gameplay

	func load_box_drops() -> Resource:
		return AssetCatalog.box_drop_tables

	func load_music_rules() -> Resource:
		return AssetCatalog.music_rules


class FakeSettlement extends RefCounted:
	var applied := false
	var rows: Array = [{"experience_gain": 120}]
	var money := 300
	var items: Array = []

	func apply(progress: Dictionary, _add_item: Callable, emit_gain: Callable) -> Dictionary:
		applied = true
		Story.RewardGrant.experience(progress, 120, emit_gain)
		Story.RewardGrant.money(progress, 300, emit_gain)
		return {"items": [], "full": []}


class FakeBattleDriver extends RefCounted:
	var story: Object

	func _init(host: Object) -> void:
		story = host

	func make_ball(_catalog: GameplayData, _args: Array, _nickname: int, _slots: Array = []) -> Dictionary:
		return {"max_hp": 100, "max_sp": 20}

	func release() -> void:
		story = null


class BoxActors extends Node2D:
	var opened := false

	func set_monster_running(_value: bool) -> void:
		pass

	func has_unopened_box(_tile: Vector2i) -> bool:
		return not opened

	func open_box_at(_tile: Vector2i) -> bool:
		opened = true
		return true


class BoxField extends FieldRuntime:
	func _refresh() -> void:
		pass


class BoxHud extends Control:
	func set_animation_active(_active: bool) -> void:
		pass

	func set_pulse_active(_active: bool) -> void:
		pass


class SaveResultField extends BoxField:
	var saved_message := -1

	func _open_save_result(message_id: int) -> void:
		saved_message = message_id


class WarpFailureField extends FieldRuntime:
	var walk_cleared: bool = false

	func _refresh() -> void:
		pass

	func _sync_actors() -> void:
		pass

	func _position_camera(_delta: float = 0.0) -> void:
		pass

	func _clear_walk_input() -> void:
		walk_cleared = true


class WarpContactField extends WarpFailureField:
	var cancelled: bool = false

	func _drain_effects() -> bool:
		return true

	func _cancel_field_motion(_effect_id: int, _commit_position: bool = true) -> void:
		cancelled = true


class WarpMapView extends Node2D:
	var last_error: String = "地图测试资源缺失"
	var render_ok: bool = false
	var rules: BattleMap = BattleMap.new()

	func _init() -> void:
		add_child(rules)

	func render_map(_map: Dictionary, _assets: Node) -> bool:
		return render_ok

	func set_move_rects(_rects: Array) -> bool:
		return true

	func collision_rules() -> BattleMap:
		return rules


class WarpMapActors extends Node2D:
	var rules: BattleMap

	func set_collision_map(map: BattleMap) -> void:
		rules = map

	func set_map_objects(_info: Dictionary, _extras: Array, _state: Dictionary) -> bool:
		return false


class BoardField extends FieldRuntime:
	var destination := Vector3i.ZERO

	func _begin_pending_warp(map_id: int, tile_x: int, tile_y: int) -> void:
		destination = Vector3i(map_id, tile_x, tile_y)


class FailedBattleField extends FieldRuntime:
	func _refresh() -> void:
		pass

	func _close_battle() -> void:
		pass

	func _restore_field_pause() -> void:
		pass

class FinishedCombat extends RefCounted:
	var result := "won"


class IslandVictoryField extends FailedBattleField:
	func _return_from_wild_battle() -> void:
		pass

	func _back_to_title() -> void:
		pass


class AppliedBattleSettlement extends RefCounted:
	var applied := true


class FinishedChat extends Control:
	func is_text_page_complete() -> bool:
		return true

	func advance_text_page() -> bool:
		return false


class FinishedNarration extends Control:
	var cleared: bool = false

	func finished() -> bool:
		return true

	func clear() -> void:
		cleared = true


class SelectedMastery extends Control:
	var cleared: bool = false

	func selected() -> int:
		return 0

	func clear() -> void:
		cleared = true


class CaptureStore extends RefCounted:
	var progress := {}

	func save(_slot: int, state: Dictionary) -> int:
		progress = state.duplicate(true)
		return OK


class StorySlot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}


func _record(kind: int, arguments: Array = [0, 0, 0, 0, 0]) -> Dictionary:
	return {"kind": kind, "arguments": arguments}


func _provider(instructions: Array) -> FixtureProvider:
	var provider := FixtureProvider.new()
	provider.events[0] = {"records": [_record(0)] + instructions}
	provider.events[1] = {"records": [_record(1, [99, 0, 0, 0, 0]), _record(21, [777, 0, 0, 0, 0])]}
	return provider


func _story(provider: FixtureProvider, state: Dictionary = {}) -> Story:
	if state.is_empty():
		state = Story.initial_progress(0, 2)
	var story = Story.new(provider, state, StoryBattle, func(_limit: int) -> int: return 0)
	story.notice_sink = Callable(story, "_emit")
	story.initialize()
	return story


## 用等待指令作为触发后的可观察停点，避免同一轮跨入下一事件。
func _trigger_story(kind: int, argument := 0, quantity := 0) -> Story:
	var provider := _provider([])
	provider.events[0] = {"records": [_record(kind, [argument, quantity, 0, 0, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	return _story(provider)


## W001 Evt_stdIsPROC:13–14,37–39。
func test_native_trigger_always_starts_on_first_poll() -> void:
	var story := _trigger_story(Story.Trigger.ALWAYS)
	assert_eq(story.progress.cursor, 1)
	story.dispose()


## W002 Evt_stdIsPROC:15–20。
func test_native_trigger_map_requires_exact_destination() -> void:
	for sample in [[96, 0], [97, 1], [98, 0]]:
		var story := _trigger_story(Story.Trigger.MAP, 97)
		story.progress.mapId = sample[0]
		story.pump()
		assert_eq(story.progress.cursor, sample[1], "地图 %d" % sample[0])
		story.dispose()


## W003 Evt_stdIsPROC:21–25。
func test_native_trigger_clear_requires_target_map_and_last_monster_gone() -> void:
	var story := _trigger_story(Story.Trigger.MAP_WITHOUT_MONSTER, 9)
	story.progress.mapId = 8
	story.pump()
	assert_eq(story.progress.cursor, 0)
	story.progress.mapId = 9
	story.progress.actors.append({"species": 49, "x": 2, "y": 3})
	story.pump()
	assert_eq(story.progress.cursor, 0)
	story.progress.actors.pop_back()
	story.pump()
	assert_eq(story.progress.cursor, 1)
	story.dispose()


## W004 Evt_stdIsPROC:26–31。离开野外与野外保存页均保留上次轮询的进度。
func test_native_trigger_item_requires_basic_field_state() -> void:
	var scene: PackedScene = load("res://game/field/runtime/field_runtime/field_runtime.tscn")
	var field: FieldRuntime = scene.instantiate()
	add_child_autofree(field)
	var story := _trigger_story(Story.Trigger.ITEM_COUNT, 1007, 3)
	field.story = story
	story.quest_progress = 1
	story.progress.inventory["1007"] = 3
	field.set_focused(false)
	story.pump()
	assert_eq([story.progress.cursor, story.quest_progress], [0, 1])
	field.save_open = true
	field.set_focused(true)
	story.pump()
	assert_eq([story.progress.cursor, story.quest_progress], [0, 1])
	field.save_open = false
	field.set_focused(true)
	story.pump()
	assert_eq([story.progress.cursor, story.quest_progress], [1, 3])
	field.story = null
	story.dispose()


## W005 Evt_stdIsPROC:26–39。数量不足也刷新进度，足量或超量都只记到需求数。
func test_native_trigger_item_count_caps_without_consuming_inventory() -> void:
	for sample in [[2, 0, 2], [3, 1, 3], [4, 1, 3]]:
		var story := _trigger_story(Story.Trigger.ITEM_COUNT, 1007, 3)
		story.progress.inventory["1007"] = sample[0]
		story.pump()
		assert_eq([story.progress.cursor, story.quest_progress], [sample[1], sample[2]])
		assert_eq(story.progress.inventory["1007"], sample[0])
		story.dispose()


## W006 Evt_stdIsPROC:40–43。交互和两种战后触发都必须先收到对应事件。
func test_native_trigger_latches_require_interaction_or_battle_return() -> void:
	var interaction := _trigger_story(Story.Trigger.INTERACT_LATCH, 15)
	assert_eq(interaction.progress.cursor, 0)
	assert_true(interaction.trigger_interaction(15))
	assert_eq(interaction.progress.cursor, 1)
	interaction.dispose()
	for trigger in [Story.Trigger.BATTLE_RETURNED, Story.Trigger.BATTLE_RETURNED_ALT]:
		var idle := _trigger_story(trigger)
		assert_eq(idle.progress.cursor, 0)
		idle.dispose()
		var enemy := [49, 10, 0, 0, 0, 0, 0, 0, -1, -1]
		var provider := _provider([_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0]),
			_record(Story.Op.BATTLE, [9, 0, 0, 0, 0])])
		provider.events[1] = {"records": [_record(trigger), _record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
		provider.gameplay = Fixtures.battle_catalog()
		provider.gameplay.script_battles.append(Fixtures.script_battle(9,
			{"constructors": [enemy, enemy, enemy]}))
		var story := _story(provider)
		var battles := story.take_effects().filter(func(effect: Dictionary) -> bool:
			return effect.kind == "battle")
		assert_eq(battles.size(), 1)
		if battles.size() == 1:
			story.combat.result = "won"
			assert_true(story.complete_battle(battles[0].id, FakeSettlement.new()))
			assert_eq([story.progress.eventId, story.progress.cursor], [1, 1])
		story.dispose()


## W010 Evt_stdIsPROC:90–92。
func test_native_trigger_level_includes_threshold() -> void:
	for sample in [[19, 0], [20, 1], [21, 1]]:
		var story := _trigger_story(Story.Trigger.LEVEL, 20)
		story.progress.parameter.level = sample[0]
		story.pump()
		assert_eq(story.progress.cursor, sample[1], "主角等级 %d" % sample[0])
		story.dispose()


func test_missing_event_records_do_not_advance_the_story() -> void:
	var provider := _provider([])
	var story := _story(provider)
	provider.events[0] = {"records": []}
	story.progress.eventId = 0
	story.progress.cursor = 0
	story.pump()
	assert_push_error("剧情事件缺少触发条件或动作")
	assert_eq([story.progress.eventId, story.progress.cursor], [0, 0],
		"当前事件损坏时不能跳到后继")
	provider.events[1] = {"records": []}
	assert_false(story._events._next_event())
	assert_push_error("剧情事件缺少触发条件或动作")
	assert_false(story._events._jump_event(1))
	assert_push_error("剧情事件缺少触发条件或动作")
	assert_eq([story.progress.eventId, story.progress.cursor], [0, 0],
		"后继或跳转目标损坏时保留当前位置")
	story.dispose()


func test_invalid_story_steps_report_each_error() -> void:
	var story: Story = _story(_provider([]))
	story.take_effects()
	assert_true(story._events._decode_step(
		{"kind": "NOT_SUPPORTED", "arguments": [0, 0, 0, 0, 0]}, Story.Op).is_empty())
	assert_push_error("剧情事件包含不支持或损坏的步骤")
	assert_true(story._events._decode_step(
		{"kind": "WAIT", "arguments": [1, 0]}, Story.Op).is_empty())
	assert_push_error("剧情事件包含不支持或损坏的步骤")
	story.dispose()


func test_failed_story_instruction_reports_and_stops() -> void:
	var story: Story = _story(_provider([_record(Story.Op.WAIT, [-1, 0, 0, 0, 0])]))
	assert_push_error("原指令 %d 的空等待：原生会一直停在此处且不响应按键" % Story.Op.WAIT)
	assert_push_error("剧情指令执行失败：事件 0、步骤 1")
	assert_eq(story.progress.cursor, 1)
	story.dispose()


func test_old_timeline_completion_cannot_advance_next_wait() -> void:
	var story: Story = _story(_provider([
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0]),
		_record(Story.Op.WAIT, [2, 0, 0, 0, 0]),
		_record(Story.Op.SET_QUEST, [7, 0, 0, 0, 0])]))
	var first_id: int = story._pending.id
	assert_true(story.complete_scene_segment(first_id))
	var second_id: int = story._pending.id
	assert_ne(first_id, second_id)
	assert_false(story.complete_scene_segment(first_id), "旧完成信号不能结束新等待")
	assert_eq([story._pending.id, story.progress.quest], [second_id, 0])
	assert_true(story.complete_scene_segment(second_id))
	assert_eq(story.progress.quest, 7)
	story.dispose()


func test_missing_destination_map_does_not_replace_live_state() -> void:
	var story := _story(_provider([]))
	var before: Dictionary = story.progress.duplicate(true)
	var original_map: Dictionary = story.map.duplicate(true)
	story.take_effects()
	assert_false(story._instructions._op_load_map([999, 1, 0, 0, 0]))
	assert_push_error("原资源缺失: load_map 999")
	assert_eq(story.progress, before, "地图加载失败时不移动主角或更改进度")
	assert_eq(story.map, original_map, "地图加载失败时保留当前地图")
	assert_true(story.take_effects().is_empty(), "失败时不能通知表现层换图")
	story.dispose()


func test_failed_destination_population_keeps_live_state() -> void:
	var provider := _provider([])
	provider.maps[1] = {"id": 1, "info": {"name_text": "目标地图", "npcs": [], "monster_spawns": []}}
	var story := _story(provider)
	provider.gameplay = Fixtures.data({"encounters": {1: {"mode": "native-dynamic-unimplemented"}}})
	var before: Dictionary = story.progress.duplicate(true)
	var original_map: Dictionary = story.map.duplicate(true)
	var original_pool: Array = story.encounter_pool.duplicate()
	var original_level: int = story.encounter_level
	story.take_effects()
	assert_false(story._instructions._op_load_map([1, 1, 0, 0, 0]))
	assert_push_error("原动态地图怪物池无法生成")
	assert_false(story.after_move(provider.maps[1], {"x": 4, "y": 5}, true))
	assert_push_error("原动态地图怪物池无法生成")
	assert_eq(story.progress, before, "无法生成遭遇时不改变进度")
	assert_eq(story.map, original_map, "无法生成遭遇时不替换地图")
	assert_eq([story.encounter_pool, story.encounter_level], [original_pool, original_level])
	assert_true(story.take_effects().is_empty(), "失败时不能通知表现层换图")
	story.dispose()


func test_warp_enable_waits_for_portal_refresh_without_rebuilding_other_objects() -> void:
	var story := _story(_provider([]))
	story.map.info = {
		"map_group": 2,
		"map_objects": [
			{"frame_id": 164, "tile_x": 3, "tile_y": 1},
			{"frame_id": 164, "tile_x": 29, "tile_y": 39},
			{"frame_id": 166, "tile_x": 5, "tile_y": 5},
		],
		"warps": [
			{"tile_x": 3, "tile_y": 1, "destination_map_id": 42},
			{"tile_x": 29, "tile_y": 39, "destination_map_id": 38},
		],
	}
	story.take_effects()
	var field := FieldRuntime.new()
	field.story = story
	var actors := FieldActors.new()
	add_child_autofree(actors)
	actors.configure(AssetCatalog)
	field._actors = actors
	assert_true(actors.set_map_objects(story.map.info, [], field._map_object_state(41)))
	assert_true(actors.switch_object_at(Vector2i(5, 5), 166, 167))
	assert_eq(actors.object_action_at(Vector2i(3, 1)), 165)
	assert_true(story._instructions._op_warp_enable([42, 1]))
	field._drain_effects()
	assert_eq(actors.object_action_at(Vector2i(3, 1)), 165, "开关状态不直接刷新门图像")
	assert_true(story._instructions._op_refresh([]))
	field._drain_effects()
	assert_eq(actors.object_action_at(Vector2i(3, 1)), 164, "开放目标后更新门的显示")
	assert_eq(actors.object_action_at(Vector2i(29, 39)), 165, "其他目标保持关闭")
	assert_eq(actors.object_action_at(Vector2i(5, 5)), 167, "其他物件状态不重置")
	assert_true(story._instructions._op_warp_enable([42, 0]))
	field._drain_effects()
	assert_eq(actors.object_action_at(Vector2i(3, 1)), 164, "关闭开关后保持旧图像直到刷新")
	assert_true(story._instructions._op_refresh([]))
	field._drain_effects()
	assert_eq(actors.object_action_at(Vector2i(3, 1)), 165, "关闭目标后恢复灰色")
	field.free()
	story.dispose()


func test_story_portal_refresh_adds_and_removes_without_interrupting_objects() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.events[0] = {"records": [
		_record(Story.Trigger.INTERACT_LATCH, [7, 0, 0, 0, 0]),
		_record(Story.Op.EVENT_OBJECTS, [0, 505, 164, 0, 0]),
		_record(Story.Op.REFRESH),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0]),
		_record(Story.Op.EVENT_OBJECTS, [0, 405, 164, 1, 0]),
		_record(Story.Op.EVENT_OBJECTS, [0, 505, 164, 1, 0]),
		_record(Story.Op.REFRESH),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	var story: Story = _story(provider)
	story.map.info = {"map_group": 2, "map_objects": [],
		"warps": [{"tile_x": 5, "tile_y": 5, "destination_map_id": 42}]}
	story.progress.warpEnabled["42"] = true
	assert_true(story._instructions._op_event_objects([0, 405, 164, 0, 0]))
	assert_true(story._instructions._op_event_objects([0, 202, 152, 0, 0]))
	story.take_effects()
	var field: FieldRuntime = FieldRuntime.new()
	field.story = story
	var actors: FieldActors = FieldActors.new()
	add_child_autofree(actors)
	actors.configure(AssetCatalog)
	field._actors = actors
	assert_true(actors.set_map_objects(story.map.info, story.event_map_objects(),
		field._map_object_state(0)))
	var ore: Dictionary = actors.object_at(Vector2(32, 40), FieldActorState.Facing.RIGHT)
	var ore_group: Node2D = ore.group
	assert_true(actors.react_at(Vector2i(2, 2), 152, 153))
	assert_true(story.trigger_interaction(7))
	var timeline_id: int = int(story._pending.id)
	story._effects = story._effects.filter(func(effect: Dictionary) -> bool:
		return effect.kind == "portals-refresh")
	assert_true(field._drain_effects())
	assert_eq(actors.object_action_at(Vector2i(5, 5)), 164, "剧情刷新显示已启用的新门")
	assert_eq(actors.object_action_at(Vector2i(4, 5)), 165, "已有关闭的门仍在")
	assert_true(story.complete_scene_segment(timeline_id))
	story._effects = story._effects.filter(func(effect: Dictionary) -> bool:
		return effect.kind == "portals-refresh")
	assert_true(field._drain_effects())
	assert_eq(actors.object_action_at(Vector2i(4, 5)), -1, "剧情刷新移除旧门")
	assert_eq(actors.object_action_at(Vector2i(5, 5)), -1, "剧情刷新移除新增的门")
	actors.advance(2.0)
	actors.advance(0.0)
	assert_eq(actors.object_action_at(Vector2i(2, 2)), 152, "门移除后矿石动画回调仍作用于原物件")
	ore = actors.object_at(Vector2(32, 40), FieldActorState.Facing.RIGHT)
	assert_true(is_same(ore.group, ore_group), "刷新不能替换其他物件")
	field.free()
	story.dispose()


func test_queued_portal_refreshes_keep_their_own_records() -> void:
	var story: Story = _story(_provider([
		_record(Story.Op.EVENT_OBJECTS, [0, 505, 164, 0, 0]),
		_record(Story.Op.WARP_ENABLE, [42, 1, 0, 0, 0]),
		_record(Story.Op.REFRESH),
		_record(Story.Op.EVENT_OBJECTS, [0, 505, 164, 1, 0]),
		_record(Story.Op.WARP_ENABLE, [42, 0, 0, 0, 0]),
		_record(Story.Op.REFRESH),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]))
	var snapshots: Array = []
	var warp_states: Array = []
	for effect: Dictionary in story.take_effects():
		if effect.kind == "portals-refresh":
			snapshots.append(effect.objects)
			warp_states.append(effect.state.warps["42"])
	assert_eq(snapshots, [[{"frame_id": 164, "tile_x": 5, "tile_y": 5}], []],
		"连续刷新应分别保留执行时的记录")
	assert_eq(warp_states, [true, false], "连续刷新应分别保留执行时的门开关")
	story.dispose()


func test_real_story_refresh_updates_current_map_portal() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var event: Dictionary = resources.event(0)
	var actions: Array = event.actions
	var start: int = -1
	for index: int in actions.size():
		if actions[index].kind == "WARP_ENABLE" and actions[index].arguments == [42, 1, 0, 0, 0]:
			start = index
			break
	assert_gte(start, 0, "真实剧情中应存在传送门开启记录")
	assert_eq(actions[start + 2].kind, "REFRESH", "真实剧情紧接着刷新传送门")
	var progress: Dictionary = Story.initial_progress(0, 2)
	Story.place_hero(progress, 41, Vector2i(3, 1))
	progress.eventId = 0
	progress.cursor = start + 1
	var story: Story = Story.new(resources, progress, StoryBattle, func(_limit: int) -> int: return 0)
	story.notice_sink = Callable(story, "_emit")
	story.initialize()
	var field: FieldRuntime = FieldRuntime.new()
	field.story = story
	var actors: FieldActors = FieldActors.new()
	add_child_autofree(actors)
	actors.configure(AssetCatalog)
	field._actors = actors
	assert_true(actors.set_map_objects(story.map.info, [], {"map_id": 41, "warps": {}}))
	assert_eq(actors.object_action_at(Vector2i(3, 1)), 165)
	story._effects = story._effects.filter(func(effect: Dictionary) -> bool:
		return effect.kind == "portals-refresh")
	assert_true(field._drain_effects())
	assert_eq(actors.object_action_at(Vector2i(3, 1)), 164,
		"实际剧情片段应按刷新时的开启状态更新当前地图的门")
	field.free()
	story.dispose()


func test_coco_story_refreshes_portal_before_next_event() -> void:
	var field := _actor_timing_scene(4, 1, Vector2i(19, 38))
	var actions: Array = field._resources.event(3).actions
	var first_warp := -1
	for index: int in actions.size():
		if actions[index].kind == "WARP_ENABLE" and actions[index].arguments[0] == 0:
			first_warp = index
			break
	assert_gte(first_warp, 0)
	if first_warp < 0:
		return
	assert_eq(field._actors.object_action_at(Vector2i(20, 39)), 165)
	field.story.progress.eventId = 3
	field.story.progress.cursor = first_warp + 1
	field.story.pump()
	assert_true(field.story.progress.warpEnabled["2"])
	assert_eq(field._actors.object_action_at(Vector2i(20, 39)), 165,
		"效果尚未交给表现层")
	assert_true(field._drain_effects())
	assert_eq(field._actors.object_action_at(Vector2i(20, 39)), 164,
		"剧情指令刷新当前地图的门")
	assert_true(field.story.complete_scene_segment(int(field.story._pending.id)))
	assert_true(field._drain_effects())
	assert_eq(int(field.story.progress.eventId), 4)
	var warp: Dictionary = field.story.map.info.warps.filter(
		func(record: Dictionary) -> bool:
			return int(record.tile_x) == 20 and int(record.tile_y) == 39)[0]
	assert_true(field._enter_warp(warp), "刷新后仍可进入已开放的传送点")
	assert_eq(int(field.story.map.id), 2)


func test_failed_warp_population_does_not_mark_destination_passed() -> void:
	var provider := _provider([])
	provider.maps[1] = {
		"id": 1, "info": {"name_text": "目标地图", "npcs": [], "monster_spawns": []},
		"terrain": {"width_tiles": 20, "height_tiles": 20}, "sheets": [],
	}
	var story := _story(provider)
	provider.gameplay = Fixtures.data({"encounters": {1: {"mode": "native-dynamic-unimplemented"}}})
	story.progress.warpEnabled["1"] = true
	var field := WarpFailureField.new()
	field.story = story
	field._resources = provider
	var before: Dictionary = story.progress.duplicate(true)
	var warp := {"destination_map_id": 1, "destination_tile_x": 4, "destination_tile_y": 5}
	assert_false(field._enter_warp(warp))
	assert_push_error("原动态地图怪物池无法生成")
	assert_eq(story.progress, before, "普通传送失败不记录已通过或改变主角")
	field._pending_warp = {"map_id": 1, "tile_x": 4, "tile_y": 5}
	field._apply_pending_warp()
	assert_push_error("原动态地图怪物池无法生成")
	assert_eq(story.progress, before, "飞艇传送失败不记录已通过或换图")
	assert_eq(field._pending_warp.map_id, 1, "失败时保留传送请求")
	field.free()
	story.dispose()


func test_warp_contact_loads_destination_before_actor_crosses_tile() -> void:
	var provider := _provider([])
	provider.maps[1] = {
		"id": 1, "info": {"name_text": "目标地图", "npcs": [], "monster_spawns": []},
		"terrain": {"width_tiles": 20, "height_tiles": 20}, "sheets": [],
	}
	var story := _story(provider)
	story.map.info["warps"] = [
		{"tile_x": 3, "tile_y": 1, "destination_map_id": 1,
			"destination_tile_x": 4, "destination_tile_y": 5},
	]
	story.progress.warpEnabled["1"] = true
	var field := WarpContactField.new()
	field.story = story
	field._resources = provider
	var hero := field._actor(0)
	hero.x = 2.2
	hero.y = 1.0
	field._walk_tile = Vector2i(2, 1)
	field._motions[42] = {"actor": hero, "kind": "manual"}
	field._follow_walk_tile(hero, 42)
	assert_eq(story.progress.mapId, 0, "物理位置回调不直接换图")
	await wait_process_frames(2)
	assert_eq([story.progress.mapId, hero.x, hero.y], [1, 4, 5],
		"接触传送格即载入目标地图并将角色放到目标格")
	assert_true(field.cancelled, "成功完成后才取消原移动")
	field.free()
	story.dispose()


func test_failed_warp_contact_reports_once_without_cancelling_motion() -> void:
	var provider: FixtureProvider = _provider([])
	provider.maps[1] = {
		"id": 1, "info": {"name_text": "目标地图", "npcs": [], "monster_spawns": []},
		"terrain": {"width_tiles": 20, "height_tiles": 20}, "sheets": [],
	}
	var story: Story = _story(provider)
	provider.gameplay = Fixtures.data({"encounters": {1: {"mode": "native-dynamic-unimplemented"}}})
	story.progress.warpEnabled["1"] = true
	story.map.info["warps"] = [
		{"tile_x": 3, "tile_y": 1, "destination_map_id": 1,
			"destination_tile_x": 4, "destination_tile_y": 5},
	]
	var field: WarpFailureField = WarpFailureField.new()
	field.story = story
	field._resources = provider
	var hero: Dictionary = field._actor(0)
	hero.x = 2.2
	hero.y = 1.0
	field._walk_tile = Vector2i(2, 1)
	field._motions[42] = {"actor": hero, "kind": "manual"}
	field._follow_walk_tile(hero, 42)
	field._follow_walk_tile(hero, 42)
	await wait_process_frames(2)
	assert_push_error("原动态地图怪物池无法生成")
	field._follow_walk_tile(hero, 42)
	await wait_process_frames(2)
	assert_eq(story.progress.mapId, 0)
	assert_true(field._motions.has(42), "失败不能取消正在运行的移动")
	assert_false(field.walk_cleared, "失败不能清除移动输入")
	field.free()
	story.dispose()


func test_failed_warp_contact_from_physics_reports_once() -> void:
	var provider: FixtureProvider = _provider([])
	provider.maps[1] = {
		"id": 1, "info": {"name_text": "目标地图", "npcs": [], "monster_spawns": []},
		"terrain": {"width_tiles": 20, "height_tiles": 20}, "sheets": [],
	}
	var story: Story = _story(provider)
	provider.gameplay = Fixtures.data({"encounters": {1: {"mode": "native-dynamic-unimplemented"}}})
	story.progress.warpEnabled["1"] = true
	story.map.info["warps"] = [
		{"tile_x": 3, "tile_y": 1, "destination_map_id": 1,
			"destination_tile_x": 4, "destination_tile_y": 5},
	]
	var field: WarpFailureField = WarpFailureField.new()
	field.story = story
	field._resources = provider
	var hero: Dictionary = field._actor(0)
	hero.x = 2.0
	hero.y = 1.0
	field._walk_tile = Vector2i(2, 1)
	var actors: FieldActors = _attach_motion_actors(field, [0])
	field._motions[42] = {"actor": hero, "kind": "manual"}
	assert_true(actors.start_continuous_motion(0, 42, field._point(hero), Vector2.RIGHT, 40.0,
		FieldActorState.Action.WALK))
	await wait_physics_frames(24)
	assert_push_error("原动态地图怪物池无法生成")
	assert_gt(float(hero.x), 2.0, "错误后原有物理移动没有被取消")
	assert_true(field._motions.has(42))
	assert_false(field.walk_cleared)
	assert_true(actors.cancel_motion(0, 42))
	actors.clear()
	field.story = null
	field.free()
	story.dispose()


func test_failed_warp_map_views_do_not_cancel_motion() -> void:
	var story: Story = _story(_provider([]))
	var field: WarpContactField = WarpContactField.new()
	field.story = story
	var map_view: WarpMapView = WarpMapView.new()
	var actors: WarpMapActors = WarpMapActors.new()
	field._map_view = map_view
	field._actors = actors
	field._motions[42] = {"actor": field._actor(0), "kind": "manual"}
	var effect: Dictionary = {"mapId": 0, "map": story.map}
	assert_false(field._apply_map_effect(effect))
	assert_push_error("地图无法显示：地图测试资源缺失")
	assert_false(field.cancelled)
	map_view.render_ok = true
	assert_false(field._apply_map_effect(effect))
	assert_push_error("地图物件绘制失败")
	assert_eq(actors.rules, map_view.rules)
	assert_false(field.cancelled)
	map_view.free()
	actors.free()
	field.free()
	story.dispose()


func test_warp_contact_from_physics_finishes_before_clearing_input() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map: Dictionary = resources.load_map(17)
	var tile: Vector2i = _free_horizontal_run(map.terrain)
	assert_ne(tile, Vector2i(-1, -1))
	var field: FieldRuntime = _actor_timing_scene(9999, 17, tile)
	field.story.map.info.warps = [{
		"tile_x": tile.x + 1, "tile_y": tile.y, "destination_map_id": 17,
		"destination_tile_x": tile.x + 4, "destination_tile_y": tile.y,
	}]
	field.story.progress.warpEnabled["17"] = true
	field._push_walk_direction(Vector2i.RIGHT)
	await wait_physics_frames(30)
	var hero: Dictionary = field.story._actor(0)
	assert_eq([hero.x, hero.y], [tile.x + 4, tile.y])
	assert_eq(field._walk_direction, Vector2i.ZERO)
	assert_eq(field._hero_motion_id, -1)


func test_legacy_mastery_experience_is_migrated_before_rewards() -> void:
	var progress := Story.initial_progress(0, 2)
	progress.parameter.development.erase("masteryExperience")
	var story := _story(_provider([]), progress)
	var development: Dictionary = story.progress.parameter.development
	assert_eq(development.masteryExperience, [0, 0, 0, 0, 0, 0])
	ExperienceProgress.add_mastery_experience(development, [120, 0, 0, 0, 0, 0], 0)
	assert_eq([development.growth[0], development.masteryExperience[0]], [2, 0])
	story.dispose()


func test_airship_boarding_records_current_map_and_player_tile() -> void:
	var field := BoardField.new()
	field.story = Story.new(FixtureProvider.new(), Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"id": 14}
	field.story.progress.player = {"x": 9, "y": 5}
	field._board_airship()
	var parameter: Dictionary = field.story.progress.parameter
	assert_eq([parameter.warp_saved_map_id, parameter.warp_saved_tile_x, parameter.warp_saved_tile_y],
		[14, 9, 5])
	assert_eq(field.destination, Vector3i(148, 7, 12))
	field.free()


func test_party_healing_uses_injected_battle_driver() -> void:
	var story = Story.new(FixtureProvider.new(), Story.initial_progress(0, 2), FakeBattleDriver)
	story.progress["monsters"] = [{"nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "brainCurrent": 0, "hp": 20, "sp": 4}]
	story.progress["partyOrder"] = [0]
	assert_true(story._party._heal_party(50, 50))
	assert_eq([story.progress.monsters[0].hp, story.progress.monsters[0].sp], [70, 14])
	var driver: RefCounted = story._battle
	story.dispose()
	assert_null(driver.story)


func test_party_healing_uses_passive_hp_and_sp_limits() -> void:
	var provider := FixtureProvider.new()
	provider.gameplay.passives.append(Fixtures.passive({"id": 180, "effect": 20, "base": 50}))
	provider.gameplay.passives.append(Fixtures.passive({"id": 181, "effect": 22, "base": 10}))
	var story := Story.new(provider, Story.initial_progress(0, 2), StoryBattle)
	story.progress.monsters = [{"species": 49, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "brainCurrent": 12, "hp": 1, "sp": 0,
		"passiveSlots": [[180, 1], [181, 1], [0, 0], [0, 0], [0, 0], [0, 0]]}]
	story.progress.partyOrder = [0]
	var expected := Battle.make_ball(provider.gameplay, [49, 10, -1, 12, 0, 0, 0, 0, -1, -1],
		0, story.progress.monsters[0].passiveSlots)
	assert_true(story._party._heal_party(100, 100))
	assert_eq([story.progress.monsters[0].hp, story.progress.monsters[0].sp],
		[expected.max_hp, expected.max_sp], "剧情回复使用带被动的上限")
	var legacy := story.progress.duplicate(true)
	legacy.monsters[0].erase("brainCurrent")
	var old_details := Menu.native_member_details(legacy, provider.gameplay, 0)
	var initial := Battle.make_ball(provider.gameplay, [49, 10, -1, 0, 0, 0, 0, 0, -1, -1],
		0, legacy.monsters[0].passiveSlots)
	assert_eq(old_details.ball.stats, initial.stats, "旧记录按原生初值计算")
	assert_false(legacy.monsters[0].has("brainCurrent"), "查看旧记录不修改存档")
	story.dispose()


func test_story_and_map_share_terrain_and_event_rect_rules() -> void:
	var story = Story.new(FixtureProvider.new(), Story.initial_progress(0, 2), FakeBattleDriver)
	var terrain := {"width_tiles": 2, "height_tiles": 1, "cell_flags": [[0, 7]]}
	story.map = {"terrain": terrain}
	story._move_rects = [[0, 1, 0, 1, 1], [0, 2, 0, 1, 1]]
	var map := FieldMap.new()
	assert_true(map.setup_terrain(terrain))
	map.map_id = 0
	map.set_move_rects(story._move_rects)
	assert_false(story._map_state.tile_blocked(0, 0))
	assert_false(story._map_state.tile_blocked(1, 0))
	assert_false(map.terrain_blocked(Vector2i(1, 0)))
	assert_false(story._map_state.tile_blocked(2, 0), "剧情事件矩形优先于越界")
	assert_true(map.terrain_blocked(Vector2i(2, 0)), "地图视图原先先判越界")
	assert_true(story._map_state.tile_blocked(3, 0))
	map.free()
	story.dispose()


func test_legacy_suite() -> void:
	var initial := Story.initial_progress(0)
	assert_true(Story.validate_progress(initial, 0) and not Story.validate_progress(initial, 1),
		"initial progress validates only for its own slot")
	# 公会码：初值是原生 `Param_stdInit(0, 1, 0x63)` 的 99（最差名次），落在 Story 的 1..99 里。
	var guild_code = initial.get("guildCode", null)
	assert_true(guild_code is int and guild_code >= 1 and guild_code <= 99 and
		Story.validate_progress(initial, 0), "初始进度带合法公会码 99")
	var bad_guild := initial.duplicate(true)
	bad_guild["guildCode"] = 100
	assert_true(not Story.validate_progress(bad_guild, 0), "越界的公会码被拒绝")
	# 老存档只在 `parameter.rank` 里记过公会码：initialize() 迁到唯一键 `guildCode` 并删旧键。
	var legacy_guild := initial.duplicate(true)
	legacy_guild.erase("guildCode")
	legacy_guild["parameter"]["rank"] = 42
	var migrated = _story(_provider([]), legacy_guild)
	assert_true(migrated.progress["guildCode"] == 42 and
		not migrated.progress["parameter"].has("rank"),
		"老存档的 parameter.rank 迁到 guildCode 后只剩一处")
	# 主角流派同理：原生只有一个 `preferred_mastery_index`，老存档把建档初值记在
	# `parameter.trait`。启动页的存档预览读盘上原样的字典（还没 `initialize()`），靠
	# `Story.preferred_mastery()` 回落旧键；`initialize()` 迁到 `preferredMastery` 后删旧键，
	# 存档槽图标与状态页因此读的是同一个值。
	assert_true(initial["parameter"].has(Story.PREFERRED_MASTERY_KEY) and
		not initial["parameter"].has(Story.LEGACY_TRAIT_KEY), "新档只写唯一的流派键")
	var legacy_mastery := initial.duplicate(true)
	legacy_mastery["parameter"].erase(Story.PREFERRED_MASTERY_KEY)
	legacy_mastery["parameter"][Story.LEGACY_TRAIT_KEY] = 4
	assert_eq(Story.preferred_mastery(legacy_mastery), 4, "存档预览回落旧键 trait")
	var mastery_migrated = _story(_provider([]), legacy_mastery)
	assert_eq([int(mastery_migrated.progress["parameter"][Story.PREFERRED_MASTERY_KEY]),
		mastery_migrated.progress["parameter"].has(Story.LEGACY_TRAIT_KEY)],
		[4, false], "老存档的 parameter.trait 迁到 preferredMastery 后只剩一处")
	# 上船位置：新档只剩 `Param_saveINIT` 的 memset 0（`Param_stdInit` 不碰三项），
	# 唯一写入点是 `Field_Warp1_mKeyPressed` 的 −5 分支。
	var parameter: Dictionary = initial["parameter"]
	assert_eq([int(parameter["warp_saved_map_id"]), int(parameter["warp_saved_tile_x"]),
		int(parameter["warp_saved_tile_y"])], [0, 0, 0], "新档上船位置与原生 memset 0 同源")
	var story = _story(_provider([_record(21, [12, 0, 0, 0, 0]), _record(21, [13, 0, 0, 0, 0])]))
	assert_true(story.progress["quest"] == 13 and story.progress["eventId"] == 1 and
		story.progress["cursor"] == 0,
		"sequential instructions run to the event end before the next trigger")
	var invalid := initial.duplicate(true)
	invalid["monsterCapacity"] = -1
	assert_true(not Story.validate_progress(invalid, 0), "malformed native state is rejected")
	# 经验加成窗口（`ParamData.standard_progress + 7`）随存档保存：过一遍 JSON 序列化
	# （存档文件的写法）后仍是同一个毫秒数，`validate_progress` 也放行。
	var saved := initial.duplicate(true)
	saved["parameter"][Story.EXP_BONUS_KEY] = Story.EXP_BONUS_MILLISECONDS
	var restored: Dictionary = Story.normalize_integer_types(
		JSON.parse_string(JSON.stringify(saved)))
	assert_eq([Story.validate_progress(restored, 0),
		int(restored["parameter"][Story.EXP_BONUS_KEY])],
		[true, Story.EXP_BONUS_MILLISECONDS], "经验加成窗口随存档往返并保留剩余毫秒")


## 怪物栏上限跟着存档走：原生 `ItemData.monster_slot_capacity` 是运行时全局值
## （`Ball_bagList` 直接返回它），`Ball_bagPlus` 每次 +20 并夹到 100。所以精灵包扩容后
## 第 21 只起的进度仍然合法；只有「条目数 > 存档上限」或「上限 > 100」才算损坏。
## 这里以前写死 20，导致扩容后的合法记录无法通过存档校验。
func test_monster_capacity_follows_the_save() -> void:
	var progress := Story.initial_progress(0)
	progress["monsterCapacity"] = 40
	progress["monsters"] = []
	for index in 21:
		progress["monsters"].append({"species": 1, "level": 5,
			"nativeArguments": [1, 5, 0, -1, 0], "nickname": index % 6, "hp": 5, "sp": 5})
	progress["partyOrder"] = [0]
	assert_true(Story.validate_progress(progress, 0), "精灵包扩容后第 21 只仍是合法进度")
	var over_capacity := progress.duplicate(true)
	over_capacity["monsterCapacity"] = 20
	assert_false(Story.validate_progress(over_capacity, 0), "条目数超过存档上限被拒绝")
	var over_max := progress.duplicate(true)
	over_max["monsterCapacity"] = SaveData.MONSTER_CAPACITY_MAX + 1
	assert_false(Story.validate_progress(over_max, 0), "上限超过原生 100 被拒绝")


## 本轮补齐的事件执行器分支：触发器 4 锁存、opcode 28 删除、opcode 29 回复、opcode 4 字幕门。
func test_event_instruction_gaps() -> void:
	var provider := FixtureProvider.new()
	provider.events[0] = {"records": [_record(4, [7, 0, 0, 0, 0]),
		_record(28, [42, 1212, 2, 1, 0]), _record(28, [42, 1212, 2, 1, 1]),
		_record(21, [5, 0, 0, 0, 0])]}
	provider.events[1] = {"records": [_record(Story.Trigger.MAP, [99, 0, 0, 0, 0])]}
	var story = _story(provider)
	assert_true(story.progress["quest"] == 0 and story.trigger_interaction(6) == false,
		"trigger 4 only latches on the recorded interaction id")
	assert_true(story.trigger_interaction(7) and story.progress["quest"] == 5 and
		story.progress["extraNpcs"].is_empty(),
		"matching interaction starts the event and opcode 28 deletes the NPC record")

	var healed: Dictionary = Story.initial_progress(0, 2)
	healed["monsters"] = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 0}]
	healed["partyOrder"] = [0]
	var heal_story = _story(_provider([_record(29, [100, 100, 0, 0, 0])]), healed)
	var ball := Battle.make_ball(heal_story._gameplay(),
		[49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	assert_eq([heal_story.progress["monsters"][0].get("hp"),
		heal_story.progress["monsters"][0].get("sp")], [int(ball.max_hp), int(ball.max_sp)],
		"opcode 29 restores party HP/SP by percentage of the maximum")

	# 触发器 3 的事件掉落：击杀对应物种时把条件物品当战利品。
	var drop_provider := FixtureProvider.new()
	drop_provider.events[0] = {"records": [_record(3, [6004, 5, 112, 100, 0]),
		_record(21, [9, 0, 0, 0, 0])]}
	var drop_story = _story(drop_provider)
	assert_eq([drop_story.event_drop_for(112), drop_story.event_drop_for(7),
		drop_story.event_drop_for(1112)], [6004, -1, -1],
		"trigger 3 drops its required item only for the recorded species")
	drop_provider.events[0]["records"][0]["arguments"][2] = 1112
	assert_eq([drop_story.event_drop_for(112), drop_story.event_drop_for(1112)], [-1, 6004],
		"事件掉落必须匹配完整物种号")


## 任务图标码 5（`Qst_icoGET:15-17`）：判的是事件步的两个字段，不是事件号。
func test_event_step_state() -> void:
	var provider := FixtureProvider.new()
	provider.events[0] = {"records": [_record(Story.Trigger.INTERACT_LATCH, [7, 0, 0, 0, 0])]}
	var story = _story(provider)
	var step: Dictionary = story.event_step()
	assert_eq([step["index"], step["kind"], step["parameter"]],
		[Story.STEP_INDEX_TRIGGER, Story.Trigger.INTERACT_LATCH, 7],
		"event_step 读首记录的 step_kind 与交互号")
	assert_eq([QuestMarkModel.event_step_code(step, 7), QuestMarkModel.event_step_code(step, 8)],
		[QuestMarkModel.Code.EVENT, QuestMarkModel.Code.NONE],
		"只有被等的那一个对象拿事件任务码 5")
	var running = _story(_provider([_record(Story.Op.DIALOGUE, [0, 0, 0, 0, 0])]))
	var busy: Dictionary = running.event_step()
	assert_true(busy["index"] > Story.STEP_INDEX_TRIGGER and QuestMarkModel.suppresses_marks(busy) and
		QuestMarkModel.event_step_code(busy, 0) == QuestMarkModel.Code.NONE,
		"执行记录中不产任何任务图标")
	var ended := FixtureProvider.new()
	ended.events[0] = {"records": [_record(Story.Trigger.ALWAYS)]}
	var done = _story(ended)
	assert_eq(done.event_step()["index"], Story.STEP_INDEX_ENDED, "事件链结束按原生 step_index = -1")


func test_real_story_map_records_survive_between_events() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var story: Story = Story.new(resources, Story.initial_progress(0, 2), StoryBattle)
	var first: Array = story._events._records(10)
	var later: Array = story._events._records(20)
	assert_eq(first[24].kind, Story.Op.MOVE_RECTS)
	assert_eq(later[55].kind, Story.Op.MOVE_RECTS)
	assert_eq(later[56].kind, Story.Op.EVENT_OBJECTS)
	assert_true(story._instructions._op_move_rects(first[24].arguments))
	var reloaded: Story = Story.new(resources, story.save_snapshot(), StoryBattle)
	assert_eq(reloaded._move_rects, [[8, 13, 17, 2, 1]])
	assert_true(reloaded._instructions._op_move_rects(later[55].arguments))
	assert_true(reloaded._instructions._op_event_objects(later[56].arguments))
	assert_true(reloaded._move_rects.is_empty())
	assert_eq(reloaded._event_objects, [[8, 13, 17, 161]])
	story.dispose()
	reloaded.dispose()


func test_event_map_records_survive_save_and_legacy_load() -> void:
	var provider: FixtureProvider = _provider([])
	var story: Story = _story(provider)
	assert_true(story._instructions._op_event_objects([0, 204, 161, 0, 0]))
	assert_true(story._instructions._op_move_rects([0, 305, 102, 0, 0]))
	assert_true(story._instructions._op_npc_records([0, 407, 2, 1, 0]))
	story.quest_progress = 3
	var saved: Dictionary = story.stable_state()
	var directory: String = "user://story-map-record-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory)), OK)
	var store: SaveStore = SaveStore.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.save(0, saved), OK)
	var result: Dictionary = store.load_slot(0)
	assert_eq(result.status, "ready")
	var reloaded: Story = _story(provider, result.progress)
	assert_eq(reloaded._event_objects, [[0, 2, 4, 161]])
	assert_eq(reloaded._move_rects, [[0, 3, 5, 1, 2]])
	assert_eq(reloaded.progress.extraNpcs, [[0, 4, 7, 2, 1]])
	assert_eq(reloaded.quest_progress, 3)
	assert_true(reloaded._instructions._op_event_objects([0, 204, 161, 1, 0]))
	assert_true(reloaded._instructions._op_move_rects([0, 305, 102, 1, 0]))
	assert_true(reloaded._event_objects.is_empty() and reloaded._move_rects.is_empty())
	assert_eq(saved.eventObjects.size(), 1, "读取后修改不能改变原存档快照")
	var legacy: Dictionary = saved.duplicate(true)
	legacy.erase("eventObjects")
	legacy.erase("moveRects")
	var migrated: Story = _story(provider, legacy)
	assert_true(migrated._event_objects.is_empty() and migrated._move_rects.is_empty())
	saved.eventObjects = [[0, 2, 4, 256]]
	assert_false(Story.validate_progress(saved, 0))
	saved.eventObjects = []
	saved.moveRects = [[0, 3, 5, 1]]
	assert_false(Story.validate_progress(saved, 0))
	assert_eq(store.delete_slot(0), OK)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(directory)), OK)
	story.dispose()
	reloaded.dispose()
	migrated.dispose()


func test_event_quest_progress_survives_save_and_legacy_load() -> void:
	var provider: FixtureProvider = _provider([])
	var story: Story = _story(provider)
	story.progress.quest = 7
	story.quest_progress = 3
	var saved: Dictionary = story.stable_state()
	assert_eq(int(saved.questProgress), 3)
	var reloaded: Story = _story(provider, saved)
	assert_eq(reloaded.quest_progress, 3)
	assert_eq(reloaded._quests.main_quest_count(), 3)
	var legacy: Dictionary = saved.duplicate(true)
	legacy.erase("questProgress")
	var migrated: Story = _story(provider, legacy)
	assert_eq(migrated.quest_progress, 0)
	assert_true(Story.validate_progress(migrated.progress, 0))
	saved.questProgress = -1
	assert_false(Story.validate_progress(saved, 0))
	saved.questProgress = 1.5
	assert_false(Story.validate_progress(saved, 0))
	story.dispose()
	reloaded.dispose()
	migrated.dispose()


func test_item_trigger_updates_progress_and_quest_change_resets_it() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.events[0] = {"records": [_record(Story.Trigger.ITEM_COUNT, [3000, 3, 0, 0, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0]),
		_record(Story.Op.SET_QUEST, [-1, 0, 0, 0, 0])]}
	var story: Story = _story(provider)
	story.progress.inventory["3000"] = 2
	story.pump()
	assert_eq(story.quest_progress, 2, "数量不足时也要记录实际持有量")
	assert_eq(story.progress.cursor, 0, "数量不足不能触发事件")
	story.progress.inventory["3000"] = 5
	story.pump()
	assert_eq(story.quest_progress, 3, "达到条件时进度按需求量封顶")
	assert_eq(story.progress.cursor, 1, "达到条件后执行原有等待")
	var timeline: Dictionary = {}
	for effect: Dictionary in story.take_effects():
		if effect.get("kind") == "timeline":
			timeline = effect
	assert_true(story.complete_scene_segment(int(timeline.id)))
	assert_eq(story.quest_progress, 0, "更换任务时重置上一个任务的计数")
	story.dispose()


func test_rect_trigger_uses_live_hero_position() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.events[0] = {"records": [_record(Story.Trigger.RECT, [0, 202, 101, 0, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	var story: Story = _story(provider)
	var hero: Dictionary = story._actor(0)
	hero["x"] = 2.49
	hero["y"] = 2.0
	assert_true(story._events._trigger(Story.Trigger.RECT, [0, 202, 101, 0, 0]))
	hero["x"] = 2.5
	assert_false(story._events._trigger(Story.Trigger.RECT, [0, 202, 101, 0, 0]),
		"脚点到达右边界即离开区域")
	hero["x"] = 1.49
	story.pump()
	assert_eq(story.progress.cursor, 0, "脚点尚未进入时不能触发")
	hero["x"] = 1.5
	story.pump()
	assert_eq(story.progress.cursor, 1, "脚点进入时无需等待存档格坐标更新")
	story.dispose()


## 触发 6（区域调查）：主角在矩形里做出动作 3／4 后锁存，动作回到 0 才让事件开跑。
## 采集自身的掉落独立于这条事件触发。
func test_area_action_trigger() -> void:
	var provider := FixtureProvider.new()
	provider.events[0] = {"records": [_record(Story.Trigger.AREA_ACTION, [0, 808, 101, 0, 0]),
		_record(21, [9, 0, 0, 0, 0])]}
	provider.events[1] = {"records": [_record(Story.Trigger.MAP, [99, 0, 0, 0, 0])]}
	var story = _story(provider)
	var hero: Dictionary = story.progress["actors"][0]
	hero["action"] = 3
	story.pump()
	assert_eq(story.progress["quest"], 0, "调查动作播放期间只锁存，不提前开事件")
	hero["action"] = 0
	story.pump()
	assert_eq(story.progress["quest"], 9, "动作结束后的下一帧才跑 opcode 21")


func test_snowball_defeat_quest_counts_each_matching_enemy_once() -> void:
	var story := _story(_provider([]))
	var log := story.quest_log()
	assert_true(log.accept(AssetCatalog.load_quest_table(), 39))
	var catalog := AssetCatalog.load_gameplay_catalog()
	var snowball := Battle.make_ball(catalog, [1, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var other := Battle.make_ball(catalog, [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	for expected in [2, 4, 5]:
		var enemies := [snowball.duplicate(true), other.duplicate(true), snowball.duplicate(true)]
		var battle := Battle.new(enemies, [other.duplicate(true), {}, {}])
		for enemy: Dictionary in enemies:
			enemy.hp = 0
		battle.select_actor()
		assert_eq(battle.result, "won")
		story.combat = battle
		var settlement := FakeSettlement.new()
		story.apply_battle_settlement(settlement)
		var granted: Dictionary = story.progress.duplicate(true)
		story.apply_battle_settlement(settlement)
		assert_eq(story.progress, granted, "同一场胜利不能重复发奖或推进击倒任务")
		assert_eq(log.progress_of(39), expected)
	story.dispose()


## 战斗结算 / 任务奖励：经验与金币用组 23／24 伪道具各推一条 fxt415（无图标）。
func test_settlement_gain_messages() -> void:
	var story = _story(_provider([]))
	story.take_effects()
	story.apply_battle_settlement(FakeSettlement.new())
	var obtained: Array = story.take_effects().filter(func(effect: Dictionary) -> bool:
		return effect.kind == "item-obtained")
	assert_eq(obtained.map(func(effect: Dictionary) -> Array:
		return [int(effect.itemId), int(effect.count), int(effect.iconFrame)]),
		[[23000, 120, -1], [24000, 300, -1]],
		"经验与金币按原版各推一条「获得经验值／金币」提示")


func test_quest_reward_grants_item_and_messages_only_once() -> void:
	var provider := _provider([])
	provider.gameplay = Fixtures.data({"items": [{"id": 1003, "type": 1, "index": 3}]})
	var story = _story(provider)
	story.take_effects()
	var reward := QuestReward.new({"reward_experience": 65, "reward_money": 20,
		"reward_item": 1003, "reward_item_count": 2}, story.progress)
	story.grant_quest_reward(reward)
	var first: Dictionary = story.progress.duplicate(true)
	var effects: Array = story.take_effects().filter(func(effect: Dictionary) -> bool:
		return effect.kind == "item-obtained")
	assert_eq(effects.size(), 3)
	assert_eq(first.inventory.get("1003", 0), 2)
	story.grant_quest_reward(reward)
	assert_eq(story.progress, first)
	assert_true(story.take_effects().is_empty())
	story.dispose()


## 通用采集入口使用同一条物品入包口径。
func test_gather_item() -> void:
	var story = _story(_provider([]))
	var result: int = story.gather_item(1000, 2)
	assert_eq(result, RewardGrant.ItemStatus.SUCCESS, "采集材料入包成功")
	assert_eq(int(story.progress["inventory"].get("1000", 0)), 2, "材料数量写进背包")
	assert_eq(story.gather_item(0, 1), RewardGrant.ItemStatus.ERROR, "非法道具号被拒绝")
	assert_push_error("采集失败：采集参数非法")


func test_gather_runs_during_area_event_without_auto_save() -> void:
	var provider: FixtureProvider = _provider([])
	provider.events[0] = {"records": [_record(Story.Trigger.AREA_ACTION, [0, 808, 101, 0, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	provider.gameplay = Fixtures.data({"items": [{"id": 3024, "type": 3, "index": 24}]})
	var story: Story = _story(provider)
	var field: FieldRuntime = FieldRuntime.new()
	field.story = story
	assert_eq(story.progress.cursor, 0)
	assert_true(field._gather_map_item(MapItemInteraction.Kind.ORE))
	assert_eq(int(story.progress.inventory.get("3024", 0)), 1)
	assert_eq(story.progress.cursor, 0, "采集掉落不替代区域事件")
	story.progress.inventory["3024"] = 65535
	assert_true(field._gather_map_item(MapItemInteraction.Kind.ORE), "满包仍完成本次采集")
	assert_push_warning("原物品数量超出可保存范围")
	assert_eq(int(story.progress.inventory["3024"]), 65535, "满包不增加物品")
	field.free()
	story.dispose()


## P1-3 的商店与旅店数值：`Field_Item_Buy_Price`（购买价 × 数量）、
## `Field_Item_Sell_Price`（第 2／4 组每件 100，其余购买价 / 2）、
## `Field_Inn_mKeyPressed`（钱 > 49 时扣 50 并把出战三人 HP／SP 回满）。
func test_shop_and_inn() -> void:
	var catalog := Fixtures.battle_catalog()
	catalog.items.append(Fixtures.item({"id": 1001, "type": 1, "index": 1,
		"purchase_price": 120}))
	var provider := _provider([])
	provider.gameplay = catalog
	var state := Story.initial_progress(0, 2)
	state["monsters"] = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 0}]
	state["partyOrder"] = [0]
	state["parameter"]["moneyBalance"] = 1000
	var story = _story(provider, state)
	var bought: String = story.buy_item(1001, 2)
	var after_buy := int(story.progress["parameter"]["moneyBalance"])
	var sold: String = story.sell_item(1001, 1)
	assert_eq([bought, after_buy, sold, int(story.progress["parameter"]["moneyBalance"]),
		int(story.progress["inventory"].get("1001", 0))], ["", 760, "", 820, 1],
		"buying charges the record price per unit and selling refunds half")
	var rested: String = story.inn_rest()
	var ball := Battle.make_ball(story._gameplay(), [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	assert_eq([rested, int(story.progress["parameter"]["moneyBalance"]),
		int(story.progress["monsters"][0].get("hp"))], ["", 770, int(ball.max_hp)],
		"an inn stay costs 50 and refills the party")


## 捕获入包（原生 `Ball_stdAdd`：进怪物背包 + `Param_bookSetMonster` 登记图鉴），
## 以及捕获球的扣除（`Item_stdDel`）。
func test_capture_party_add() -> void:
	var story = _story(_provider([]))
	story.progress["inventory"] = {"5001": 1}
	var record := {"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "experience": 0}
	assert_true(story.capture_monster(record) == MonsterAcquisition.Outcome.OBTAINED and
		story.progress["monsters"].size() == 1 and
		story.progress["book"][Book.BOOK_MONSTERS].has(49) and
		story.consume_item(5001, 1) and story.progress["inventory"].is_empty(),
		"a captured individual joins the box, is recorded in the book and consumes its ball")


func test_capture_uses_live_story_inventory() -> void:
	var story = _story(_provider([]))
	story.progress["inventory"] = {"5001": 2}
	var args := [49, 10, -1, 0, 0, 0, 0, 0, -1, -1]
	var enemy := Battle.make_ball(story._gameplay(), args, 0)
	var ally := Battle.make_ball(story._gameplay(), args, 0)
	var battle := Battle.new([enemy, {}, {}], [ally, {}, {}], func(_limit: int) -> int: return 0)
	battle.allow_flee = true
	battle.actor = 3
	var result: Dictionary = battle.capture({"id": 5001, "type": 5, "index": 1}, 0, story.consume_item)
	assert_true(result.ok and result.caught and story.progress.inventory["5001"] == 1,
		"捕获判定直接扣减内存存档，不等战斗结束")
	var rows := ItemInventoryRules.rows_for_bag(story.progress, story._gameplay(),
		ItemInventoryRules.Bag.CAPTURE_BALLS)
	assert_true(rows.size() == 1 and rows[0].quantity == 1, "重新打开背包时读取已扣减的数量")


func test_capture_obtained_frame_updates_live_story() -> void:
	var story = _story(_provider([]))
	var view := CaptureView.new()
	var field := CaptureField.new()
	field.name = "Field"
	view.add_child(field)
	view._capture_monster = story.capture_monster
	view.battle = Battle.new([{"species": 49}, {}, {}], [{}, {}, {}])
	view._display_balls = view.battle.balls.duplicate(true)
	view._capture_record = {"species": 49, "level": 10,
		"nativeArguments": [49, 10, 0, -1, 0], "nickname": 0, "experience": 0}
	view._show_capture_stage(Battle.CaptureStage.RESULT, 20, 0)
	assert_eq(story.progress.monsters.size(), 0, "获得帧之前尚未入包")
	view._show_capture_stage(Battle.CaptureStage.OBTAINED, 21, 0)
	view._show_capture_stage(Battle.CaptureStage.OBTAINED, 21, 0)
	assert_true(story.progress.monsters.size() == 1 and
		story.progress.book[Book.BOOK_MONSTERS].has(49),
		"获得帧立即入包并登记图鉴，重复回调不重复入包")
	story.progress.monsterCapacity = 1
	view._capture_record = {"species": 49, "level": 10}
	view._show_capture_stage(Battle.CaptureStage.OBTAINED, 21, 0)
	assert_true(story.progress.monsters.size() == 1 and not view.notice.is_empty(),
		"背包已满时不伪造获得结果")
	view.free()


## 原生 `FieldCanvas_load`：进入野外画布时 HP 归 0 的个体恢复 1 HP（只改 HP，不动 SP；
## 记录里没有 `hp` 键的个体按「未记录当前值＝满血」处理，不碰）。
func test_downed_monsters_restore_to_one_hp() -> void:
	var story = _story(_provider([]))
	story.progress["monsters"] = [
		{"species": 49, "hp": 0, "sp": 7, "nativeArguments": [49, 10, 0, -1, 0]},
		{"species": 62, "hp": 3, "sp": 2, "nativeArguments": [62, 10, 0, -1, 0]},
		{"species": 86, "nativeArguments": [86, 10, 0, -1, 0]},
	]
	var restored: int = story.restore_downed_monsters()
	assert_eq([restored, int(story.progress["monsters"][0]["hp"]),
		int(story.progress["monsters"][0]["sp"]),
		int(story.progress["monsters"][1]["hp"]),
		story.progress["monsters"][2].has("hp")], [1, 1, 7, 3, false],
		"field load restores downed monsters to 1 HP, leaves SP and unknown HP alone")


## 宝箱（原生 `Field_Box_mRun` 的相位 4→6：记已开、抽 `Battle_Drop_BOX`、入包）。
func test_map_box_open() -> void:
	var provider := _provider([])
	provider.gameplay = Fixtures.data({"items": [{"id": 1003, "type": 1, "index": 3}]})
	var story = _story(provider)
	var first: Dictionary = story.open_box(7, false)
	assert_true(first.get("ok", false) and int(first.item.id) == 1003 and
		int(first.item.count) == 5 and first.get("added", false) and story.box_opened(7) and
		int(story.progress["inventory"].get("1003", 0)) == 5,
		"a chest hands out its table drop once and records the map as opened")
	assert_true(not story.open_box(7, false).get("ok", false) and
		Story.validate_progress(story.progress, 0),
		"the same chest cannot be opened twice and the opened list stays valid")
	var original: Resource = AssetCatalog.box_drop_tables
	var changed := original.duplicate(true)
	changed.interior[0] = [1003, 2]
	AssetCatalog.box_drop_tables = changed
	var custom: Dictionary = story.open_box(8, true)
	assert_eq([custom.item.id, custom.item.count], [1003, 2], "室内宝箱使用内容配置")
	changed.outdoor.clear()
	var before: Dictionary = story.progress.duplicate(true)
	assert_eq(story.open_box(9, false), {"ok": false, "error": "宝箱奖励表为空"})
	assert_push_error("宝箱奖励表为空")
	assert_eq(story.progress, before, "奖励表无效时不记录开启或发奖")
	AssetCatalog.box_drop_tables = original


func test_map_box_uses_world_resource_provider() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var story = Story.new(resources, Story.initial_progress(0, 2), StoryBattle,
		func(_limit: int) -> int: return 0)
	var result: Dictionary = story.open_box(7, false)
	assert_true(result.ok and result.item.id == 1003 and result.item.count == 5)
	story.dispose()


func test_island_box_preview_preserves_home_location_and_live_progress() -> void:
	var provider := _provider([])
	provider.gameplay = Fixtures.data({"items": [{"id": 1003, "type": 1, "index": 3}]})
	var saved: Dictionary = Story.initial_progress(0, 2)
	saved.openedBoxes = [97]
	var story = _story(provider, saved)
	story.progress.mapId = 97
	story.progress.player = {"x": 5, "y": 6}
	story.progress.openedBoxes = []
	story.progress.inventory["1003"] = 1
	story.map = {"id": 97}
	var field := BoxField.new()
	field.story = story
	field._resources = provider
	field._map_name_view = BoxHud.new()
	field._warp_blocked_bar = BoxHud.new()
	field._minimap = BoxHud.new()
	field.add_child(field._map_name_view)
	field.add_child(field._warp_blocked_bar)
	field.add_child(field._minimap)
	var actors := BoxActors.new()
	field._actors = actors
	story.progress.parameter[Story.EXP_BONUS_KEY] = 10000
	field.set_island_box_pending(true)
	field.advance(1.0)
	assert_eq(story.progress.parameter[Story.EXP_BONUS_KEY], 10000)
	var result: Dictionary = field.prepare_island_box(saved, 97, Vector2i.ZERO, false)
	assert_true(result.ok)
	assert_eq(result.base.mapId, saved.mapId)
	assert_eq(result.base.player, saved.player)
	assert_eq(result.base.inventory["1003"], 1)
	assert_eq(result.base.openedBoxes, [])
	assert_eq(result.rewarded.inventory["1003"], 6)
	assert_eq(result.rewarded.openedBoxes, saved.openedBoxes)
	assert_eq(story.progress.inventory["1003"], 1)
	assert_false(actors.opened)
	field.set_island_box_pending(false)
	assert_true(field.finish_island_box(97, Vector2i.ZERO, result.item, result.added))
	assert_eq(story.progress.inventory, result.rewarded.inventory)
	assert_true(actors.opened)
	story.progress.itemCapacity = [0, 0, 0, 0, 0, 0]
	story.progress.inventory = {}
	story.progress.openedBoxes = []
	actors.opened = false
	var full: Dictionary = field.prepare_island_box(saved, 97, Vector2i.ZERO, false)
	assert_true(full.ok)
	assert_false(full.added)
	assert_true(full.rewarded.inventory.is_empty())
	assert_eq(full.rewarded.openedBoxes, [97])
	story.dispose()
	actors.free()
	field.story = null
	field.free()


func test_island_progress_snapshot_keeps_live_rewards_and_saved_location() -> void:
	var saved: Dictionary = Story.initial_progress(0, 2)
	var story = _story(_provider([]), saved)
	story.progress.mapId = 109
	story.progress.cursor = 1
	story.progress.inventory["1003"] = 1
	var field := BoxField.new()
	field.story = story
	var snapshot: Dictionary = field.island_progress_snapshot(saved)
	assert_eq(snapshot.mapId, saved.mapId)
	assert_eq(snapshot.inventory["1003"], 1)
	assert_eq(snapshot.cursor, 1)
	assert_eq(story.progress.mapId, 109)
	story.dispose()
	field.story = null
	field.free()


func test_failed_story_battle_completion_stops_field() -> void:
	var story = _story(_provider([]))
	story.combat = FinishedCombat.new()
	var field := FailedBattleField.new()
	field.story = story
	field._battle_id = 123
	field._battle_completed({})
	assert_push_error("剧情战结算")
	story.dispose()
	field.story = null
	field.free()


func test_only_island_victories_request_progress_settlement() -> void:
	var story = _story(_provider([]))
	var battle := FinishedCombat.new()
	story.combat = battle
	var field := IslandVictoryField.new()
	field.story = story
	field._battle_id = -2
	var requests: Array[int] = []
	field.island_progress_requested.connect(func(map_id: int) -> void: requests.append(map_id))
	var outcome := {"settlement": AppliedBattleSettlement.new()}
	story.progress.mapId = 109
	field._battle_completed(outcome)
	battle.result = "lost"
	field._battle_completed(outcome)
	battle.result = "won"
	story.progress.mapId = 96
	field._battle_completed(outcome)
	assert_eq(requests, [109])
	story.dispose()
	field.story = null
	field.free()


func test_island_scripted_battle_requests_progress_settlement() -> void:
	var story = _battle_story("won", Story.Trigger.MAP)
	story.progress.mapId = 109
	var field := IslandStoryBattleField.new()
	field.story = story
	field._battle_id = story._battle_effect
	var requests: Array[int] = []
	field.island_progress_requested.connect(func(map_id: int) -> void: requests.append(map_id))
	field._finish_story_battle({})
	assert_eq(requests, [109])
	story.dispose()
	field.story = null
	field.free()


func test_dialogue_group_selection_uses_event_specific_mapping() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	for index: int in range(43):
		provider.dialogue.groups.append({"records": [{"text": str(index)}]})
	for test_case: Array in [[2, 41, 42], [2, 40, 40], [3, 41, 41]]:
		var event_id: int = test_case[0]
		provider.events[event_id] = {"records": [_record(Story.Trigger.ALWAYS),
			_record(Story.Op.DIALOGUE, [test_case[1], 0, 0, 0, 0])]}
		var progress: Dictionary = Story.initial_progress(0, 2)
		progress.eventId = event_id
		var story: Story = _story(provider, progress)
		var dialogues: Array = story.take_effects().filter(
			func(effect: Dictionary) -> bool: return effect.kind == "dialogue")
		assert_eq(dialogues.size(), 1)
		if dialogues.size() == 1:
			assert_eq(int(dialogues[0].group), test_case[2])
		story.dispose()


func test_failed_dialogue_completion_stops_field() -> void:
	var story = _story(_provider([]))
	var field: ErrorCaptureField = ErrorCaptureField.new()
	field.story = story
	var chat := FinishedChat.new()
	field._chat_view = chat
	field.dialogue = {"id": 123, "records": ["text"]}
	assert_false(field.confirm_dialogue())
	assert_push_error("对话结束")
	assert_eq(int(field.dialogue.id), 123, "失败时保留尚未完成的对白")
	assert_false(field.input_cleared)
	story.dispose()
	field.story = null
	chat.free()
	field.free()


func test_failed_camera_completion_stops_field() -> void:
	var story = _story(_provider([]))
	var field := FailedBattleField.new()
	field.story = story
	field._complete_camera_pan(123)
	assert_push_error("镜头到位")
	story.dispose()
	field.story = null
	field.free()


func test_story_technical_error_stops_without_scene_message() -> void:
	var story: Story = _story(_provider([]))
	story.take_effects()
	var stack := NoticeStack.new()
	add_child_autofree(stack)
	var field: ErrorCaptureField = ErrorCaptureField.new()
	field.story = story
	assert_false(field._apply_move_effect({"id": 123, "actor": {"id": 99}, "follow": false}))
	assert_push_error("移动角色不存在")
	assert_false(field.input_cleared, "剧情错误不能以清除输入兜底")
	assert_eq(stack.messages.size(), 0, "技术错误不能进入游戏画面的消息栈")
	story.dispose()
	field.story = null
	field.free()


func test_story_autosave_error_does_not_show_scene_message() -> void:
	var stack := NoticeStack.new()
	add_child_autofree(stack)
	var field: SaveFailureField = SaveFailureField.new()
	field._store = RefCounted.new()
	field._save_from_event({"mapId": 0})
	assert_push_error("剧情自动存档失败")
	assert_eq(field.note, "")
	assert_eq(stack.messages.size(), 0)
	field.free()


func test_unstable_autosave_does_not_write_live_progress() -> void:
	var story: Story = _story(_provider([]))
	var stack := NoticeStack.new()
	add_child_autofree(stack)
	var field: SaveFailureField = SaveFailureField.new()
	field.story = story
	field._store = RefCounted.new()
	story.running = true
	field._save_from_event()
	assert_push_error("剧情自动存档没有稳定快照")
	assert_eq(stack.messages.size(), 0)
	assert_false(field.input_cleared)
	field.story = null
	field.free()
	story.dispose()


func test_invalid_actor_camera_mode_stops_without_starting_motion() -> void:
	for camera_fields: Dictionary in [{}, {"camera_mode": 3}]:
		var story: Story = _story(_provider([]))
		var field: ErrorCaptureField = ErrorCaptureField.new()
		field.story = story
		var actor: Dictionary = story._actor(0)
		var effect: Dictionary = {"id": 123, "actor": actor, "follow": true}
		effect.merge(camera_fields)
		story._motions[123] = {"actor": actor}
		assert_false(field._apply_move_effect(effect))
		assert_push_error("演员跟随镜头模式缺失或无效")
		assert_true(story._motions.has(123), "失败时保留剧情移动现场")
		assert_true(field._motions.is_empty(), "无效模式不得启动场景移动")
		assert_false(field.input_cleared)
		field.story = null
		field.free()
		story.dispose()


func test_failed_narration_and_mastery_keep_their_pages() -> void:
	var story: Story = _story(_provider([]))
	var field: ErrorCaptureField = ErrorCaptureField.new()
	field.story = story
	var caption: FinishedNarration = FinishedNarration.new()
	var mastery_page: SelectedMastery = SelectedMastery.new()
	field._narration_view = caption
	field._mastery_view = mastery_page
	field.narration = {"id": 123}
	field.mastery = {"id": 124}
	field._advance_narration()
	assert_push_error("原叙事字幕结束未能完成")
	field._complete_mastery()
	assert_push_error("原流派选择结果未能写回")
	assert_eq(int(field.narration.id), 123)
	assert_eq(int(field.mastery.id), 124)
	assert_false(caption.cleared)
	assert_false(mastery_page.cleared)
	assert_false(field.input_cleared)
	field.story = null
	field.free()
	caption.free()
	mastery_page.free()
	story.dispose()


func test_interrupted_waiting_motion_preserves_pending_state() -> void:
	var story: Story = _story(_provider([]))
	story._motions[123] = {"actor": {"id": 1}}
	story._pending = {"id": 123, "kind": "motion"}
	assert_false(story._events.cancel_move(123))
	assert_push_error("剧情等待到达的演员移动被中断")
	assert_true(story._motions.has(123))
	assert_eq(int(story._pending.id), 123)
	story.dispose()


func test_motion_callback_errors_keep_the_failed_state() -> void:
	for missing_story_motion: bool in [false, true]:
		var story: Story = _story(_provider([]))
		var field: ErrorCaptureField = ErrorCaptureField.new()
		field.story = story
		var actor: Dictionary = story._actor(0)
		field._motions[123] = {"actor": actor, "kind": "story"}
		if not missing_story_motion:
			field._motions[123].actor = actor.duplicate()
		field._on_actor_motion_position_changed(0, 123, Vector2.ZERO)
		if missing_story_motion:
			assert_push_error("位置更新没有对应的剧情移动")
		else:
			assert_push_error("位置更新引用了已替换的移动对象")
		assert_true(field._motions.has(123))
		assert_false(field.input_cleared)
		field.story = null
		field.free()
		story.dispose()


func test_blocked_story_motion_keeps_wait_and_field_motion() -> void:
	var story: Story = _story(_provider([]))
	var field: ErrorCaptureField = ErrorCaptureField.new()
	field.story = story
	var actor: Dictionary = story._actor(0)
	story._motions[123] = {"actor": actor}
	story._pending = {"id": 123, "kind": "motion"}
	field._motions[123] = {"actor": actor, "kind": "story"}
	field._on_actor_motion_blocked(0, 123)
	assert_push_error("剧情演员移动被公共移动策略阻挡")
	assert_true(field._motions.has(123))
	assert_true(story._motions.has(123))
	assert_eq(int(story._pending.id), 123)
	field.story = null
	field.free()
	story.dispose()


func test_field_camera_prioritizes_actor_and_supports_explicit_reset() -> void:
	var camera := FieldCamera.new()
	var hero := {"x": 20, "y": 20, "direction": FieldAction.Facing.RIGHT}
	var actor := {"x": 30, "y": 20}
	var dimensions := Vector2(1000, 1000)
	camera.actor_id = 2
	camera.update(dimensions, false, {"x": 40, "y": 30}, actor, hero, 0.05)
	assert_eq(camera.center, Vector2(488, 328), "事件角色优先于事件瓦片")
	camera.update(dimensions, true, null, actor, hero, 0.05)
	assert_eq(camera.actor_id, -1, "事件结束解除角色锁定")
	camera.reset()
	camera.update(Vector2(100, 100), true, null, {}, hero, 0.05)
	assert_eq(camera.center, Vector2(50, 50), "显式重置后重新定位并清除旧镜头推进")


func test_field_camera_aligns_world_without_rounding_follow_state() -> void:
	var story = _story(_provider([]))
	var field := FieldRuntime.new()
	field.story = story
	field._world_viewport = SubViewport.new()
	add_child_autofree(field._world_viewport)
	field._map_view = preload("res://game/field/map/map_renderer.gd").new()
	field.add_child(field._map_view)
	field._map_view.map_size_tiles = Vector2i(64, 64)
	field._map_effect = Node2D.new()
	field._world_viewport.add_child(field._map_effect)
	field._actors = FieldActors.new()
	field._world_viewport.add_child(field._actors)
	var hero := {"id": 0, "x": 30.125, "y": 25.25,
		"direction": FieldAction.Facing.RIGHT, "lastDirection": FieldAction.Facing.RIGHT}
	story.progress.actors = [hero]
	story.progress.camera = null
	field._camera.initialized = true
	field._camera.center = Vector2(400.25, 300.75)
	var offsets: Array[Vector2] = []
	var expected_offsets: Array[Vector2] = []
	var effect_offsets: Array[Vector2] = []
	var fractional_center := false
	for direction in [FieldAction.Facing.RIGHT, FieldAction.Facing.DOWN,
			FieldAction.Facing.LEFT, FieldAction.Facing.UP]:
		hero.direction = direction
		hero.lastDirection = direction
		hero.x += 0.125
		hero.y += 0.0625
		field._shake = Vector2(-0.25, 0.75)
		field._position_camera(1.0 / 60.0)
		offsets.append(field._world_viewport.canvas_transform.origin)
		expected_offsets.append(
			(Vector2(200, 120) - field._camera.center + field._shake).round())
		effect_offsets.append(field._world_viewport.canvas_transform.origin + field._map_effect.position)
		fractional_center = fractional_center or \
			field._camera.center != field._camera.center.round()
	assert_eq(offsets, expected_offsets, "移动转向与震屏共用最终取整后的地图原点")
	assert_true(fractional_center, "绘制对齐不应量化镜头跟随状态")
	assert_eq(effect_offsets, [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO],
		"全屏特效使用同一绘制原点抵消镜头")
	story.dispose()
	field.story = null
	field.free()


func test_story_choice_jumps_then_saves_selected_branch() -> void:
	for index: int in [0, 1]:
		var provider: FixtureProvider = _provider([_record(Story.Op.CHOOSE_AND_SAVE, [2, 3, 0, 0, 0])])
		for target: int in [2, 3]:
			provider.events[target] = {"records": [_record(Story.Trigger.MAP, [99, 0, 0, 0, 0])]}
		var story: Story = _story(provider)
		story.progress.actors[0]["wild"] = {"spawn_index": 0}
		var effects: Array = story.take_effects()
		var choices: Array = effects.filter(func(effect: Dictionary) -> bool: return effect.kind == "story-choice")
		assert_eq(choices.size(), 1)
		assert_true(effects.filter(func(effect: Dictionary) -> bool: return effect.kind == "save").is_empty())
		var choice_id: int = choices[0].id
		assert_false(story.complete_story_choice(choice_id + 1, index))
		assert_false(story.complete_story_choice(choice_id, 2))
		assert_true(story.complete_story_choice(choice_id, index))
		effects = story.take_effects()
		var saves: Array = effects.filter(func(effect: Dictionary) -> bool: return effect.kind == "save")
		assert_eq(saves.size(), 1)
		assert_eq([story.progress.eventId, saves[0].progress.eventId, saves[0].progress.cursor],
			[2 + index, 2 + index, 0])
		assert_false(saves[0].progress.actors[0].has("wild"), "存档不包含临时野生状态")
		assert_true(story.progress.actors[0].has("wild"), "保存快照不能修改现场")
		assert_false(story.complete_story_choice(choice_id, index))
		story.dispose()


func test_box_drop_can_be_prepared_before_applying() -> void:
	var provider := _provider([])
	provider.gameplay = Fixtures.data({"items": [{"id": 1003, "type": 1, "index": 3}]})
	var story = _story(provider)
	var before: Dictionary = story.progress.duplicate(true)
	var prepared: Dictionary = story.draw_box_drop(false)
	assert_true(prepared.ok)
	assert_eq(story.progress, before, "抽取奖励不会提前开启宝箱或修改背包")
	var result: Dictionary = story.apply_box_drop(7, prepared.item)
	assert_true(result.ok and result.added and story.box_opened(7))
	assert_eq(int(story.progress.inventory["1003"]), 5)
	assert_false(story.apply_box_drop(7, prepared.item).ok, "同一宝箱不能重复结算")


## T-C2 任务槽：`ParamData.quests[11]`（槽 0 公会任务、1..10 普通任务）的接取／推进／完成，
## 判定照 `Qst_stdQuest`（前置／公会档／事件号区间）与 `Qst_stdEmpty` 的区间选择。
func test_quest_slots() -> void:
	var table: QuestTable = QuestSet.load_table()
	var context := {"guild_code": 0, "event_id": 0}
	var log: QuestLog = _story(_provider([])).quest_log()
	# NPC 33 的链上只有 46 号（goal_kind 0、目标物种 6、数量 5），接取后落在普通槽。
	assert_true(log.accept(table, 46) and log.is_active(46) and log.slot_of(46) >= QuestLog.SLOT_FIRST_NORMAL,
		"accept writes the quest into the 1..10 normal slots")
	# NPC 30 的 43 号两段前置都是「必须已完成」（39／40），都未完成时整条链都不给。
	assert_eq(log.available(table, 30, context), [], "unmet prerequisites keep the quest out of available")
	# 推进到 5 再完成：进完成位图、槽位释放，46 不可重复所以链头变空。
	log.advance(QuestTable.GOAL_PROGRESS, 6, 5)
	log.complete(46)
	assert_true(log.is_completed(46) and not log.is_active(46) and
		log.available(table, 33, context).is_empty(),
		"completing records the bit, frees the slot and empties a non-repeatable chain")


## 任务进度提示：原生 `Item_stdAddEx@0x85BE4:73-78` 先推 416 入手提示，再按素材袋清点
## （`Qst_stdCHECK(2, 道具号)`），最后按事件步条件清点（`Evt_stdCHECK(3, 道具号)`）。
## 战斗掉落走同一个背包入口，所以也带这两条提示。
func test_quest_progress_prompt() -> void:
	var provider := FixtureProvider.new()
	provider.events[0] = {"records": [_record(Story.Trigger.ITEM_COUNT, [3000, 2, 0, 0, 0])]}
	provider.gameplay = Fixtures.data({"items": [{"id": 3000, "type": 3, "index": 0}]})
	var story = _story(provider)
	story.take_effects()
	story.progress["quest"] = 7
	story.progress["quests"]["slots"][QuestLog.SLOT_FIRST_NORMAL] = {
		"marker": QuestLog.CONTEXT_NPC, "npc": 1, "quest": 46,
		"goal_kind": QuestTable.GOAL_MATERIAL, "goal_target": 0, "goal_count": 3, "progress": 0}
	story._add_battle_drop(3000, 1)
	var first: Array = story.take_effects()
	assert_eq(first.map(func(effect: Dictionary) -> String: return effect.kind),
		["item-obtained", "quest-progress", "quest-progress"],
		"an item entering the bag pushes the obtain notice, then the quest and event progress")
	assert_eq([int(first[1].questId), int(first[1].count), bool(first[1].fromEvent),
		int(first[2].questId), int(first[2].count), bool(first[2].fromEvent)],
		[46, 1, false, 7, 1, true],
		"the material slot uses the quest text source, the event step uses the event one")
	story._add_battle_drop(3000, 1)
	var second: Array = story.take_effects()
	assert_eq([int(second[2].questId), int(second[2].count)], [7, 2],
		"the event progress follows the live held count on the next pickup")


func test_quest_notices_are_immediate_and_ordered() -> void:
	var stack := NoticeStack.new()
	add_child_autofree(stack)
	var story = _story(_provider([]))
	story.take_effects()
	story.notice_sink = Callable()
	story.progress["quests"]["slots"][QuestLog.SLOT_FIRST_NORMAL] = {
		"marker": QuestLog.CONTEXT_NPC, "npc": 1, "quest": 46,
		"goal_kind": QuestTable.GOAL_MATERIAL, "goal_target": 0, "goal_count": 3, "progress": 0}
	story._quests.announce_event_accepted(7)
	story._quests._advance_quest_goals(QuestTable.GOAL_MATERIAL, 0, 1)
	assert_eq(stack.messages.size(), 3, "接取一条、进度两条均在触发时推送")
	assert_true(stack.messages[2].contains("1/"), "进度使用当前清点数量")
	assert_true(story.take_effects().is_empty(), "提示不会延迟到下一次野外队列消费")
	story.dispose()


## 事件战败北（`Battle_Position_mRun` 末尾）：只有战后触发器 8 才 `Param_ballFULL(0)` ＋ 置标志
## 让剧情继续；触发器 7（必须打赢）与其余触发器都走状态 28 DIE → `Game_out()` 回标题。
func test_event_battle_defeat() -> void:
	for trigger: int in [Story.Trigger.BATTLE_RETURNED_ALT, Story.Trigger.BATTLE_RETURNED,
			Story.Trigger.MAP]:
		var story = _battle_story("lost", trigger)
		var completed: bool = story.complete_battle(story._battle_effect)
		var healed: bool = int(story.progress["monsters"][0].get("hp", 0)) > 0
		var quit: bool = story.take_effects().any(func(effect: Dictionary) -> bool:
			return effect.kind == "game-over")
		assert_true(completed and healed == (trigger == Story.Trigger.BATTLE_RETURNED_ALT) and
			quit == (trigger != Story.Trigger.BATTLE_RETURNED_ALT),
			"a lost event battle resumes only for the post-battle trigger %d" % trigger)


## 胜利的「已打回来」标志同样读**后继事件**的触发器：原生 `EvtData.step_kind` 在战斗确认前
## 已经 INIT 到后继事件，7／8 才置位并继续战后剧情；其它触发器只回地图。
func test_invalid_drop_tables_keep_event_battle_pending() -> void:
	var story: RefCounted = _battle_story("won", Story.Trigger.BATTLE_RETURNED)
	var before: Dictionary = story.progress.duplicate(true)
	var original: Resource = AssetCatalog.battle_drop_tables
	AssetCatalog.battle_drop_tables = null
	assert_false(story._battle._start_battle(1))
	assert_push_error("战斗掉落表未配置或类型无效")
	assert_false(story.complete_battle(story._battle_effect))
	assert_push_error("战斗掉落表未配置或类型无效")
	var invalid: BattleSettlement = Settlement.create(story.combat, story.progress, story._gameplay())
	assert_push_error("战斗掉落表未配置或类型无效")
	assert_null(invalid, "无效配置不会构造结算对象")
	assert_eq(story.progress, before, "无效配置不写回战斗结果")
	assert_eq(story._pending.get("kind"), "battle", "无效配置不释放剧情门")
	AssetCatalog.battle_drop_tables = original


func test_battle_rewards_are_granted_when_result_window_opens() -> void:
	var story = _battle_story("won", Story.Trigger.BATTLE_RETURNED)
	for slot in range(3, 6):
		story.combat.balls[slot].hp = 10
	story.combat._random = func(limit: int) -> int: return limit - 1
	story.combat.balls[3].passives[24] = 10
	story.combat.balls[3].passive_slots = [[70, 1], [0, 0], [0, 0], [0, 0], [0, 0]]
	story.notice_sink = Callable()
	var field := SettlementField.new()
	field.story = story
	Messages.advance(10.0)
	var previous_position: Vector2 = Messages.message_position
	var default_stack: CanvasLayer = MessageStackScene.instantiate()
	assert_eq(previous_position, default_stack.message_position, "进入战斗前使用场景配置的底部位置")
	default_stack.free()
	Messages.push(-1, "existing")
	var page: Control = BattleScene.instantiate()
	page.set_script(SettlementBattleView)
	add_child(page)
	page.event_drop = func(_species: int) -> int: return 1000
	page.settlement_ready.connect(field._battle_settlement_ready)
	var before: Dictionary = story.progress.duplicate(true)
	assert_true(page.start(story.combat, null, AssetCatalog, story.progress))
	var settlement: BattleSettlement = page.settlement
	settlement.money = 180
	settlement.money_left = 180
	assert_eq(Messages.message_position, page.message_stack_position, "战斗信息显示时提示位于上方")
	assert_true(not settlement.applied and story.progress == before and Messages.count() == 1,
		"战斗信息退场期间不发奖、不插入结算提示")
	page._field._hud_exit_player.advance(10.0)
	var result: Control = page.result_page
	watch_signals(result)
	watch_signals(page)
	assert_eq(result.stage, "opening")
	assert_true(not settlement.applied and story.progress == before and Messages.count() == 1,
		"窗口打开动画期间仍不发奖、不插入结算提示")
	assert_eq(Messages.message_position, page.message_stack_position)
	var interrupted: BattleSettlement = settlement
	assert_true(page.start(story.combat, null, AssetCatalog, story.progress))
	settlement = page.settlement
	settlement.money = 180
	settlement.money_left = 180
	result.window.advance_transition(10.0)
	assert_true(not interrupted.applied and not settlement.applied and Messages.count() == 1,
		"中止旧窗口后，旧动画不能发奖或提前提示")
	assert_signal_emit_count(result, "display_finished", 0)
	page._field._hud_exit_player.advance(10.0)
	assert_eq(result.stage, "opening", "同一窗口实例重新打开")
	result.window.advance_transition(10.0)
	assert_signal_emit_count(result, "display_finished", 1)
	assert_signal_emit_count(page, "settlement_ready", 1)
	var granted: Dictionary = story.progress.duplicate(true)
	assert_true(settlement.applied and int(granted.parameter.moneyBalance) > 0 and
		int(granted.parameter.level) > int(before.parameter.level) and
		int(granted.inventory.get("1000", 0)) == 3,
		"窗口打开后立即发放经验、金币和道具")
	assert_eq(Messages.message_position, previous_position, "发奖前恢复底部位置")
	assert_eq(Messages.bottom_limit, INF, "发奖提示不再受战斗信息框限制")
	assert_eq(Messages.slot_at(0).text, "existing", "原有提示保持最先")
	assert_true(Messages.slot_at(1).text.contains(AssetCatalog.text_message(
		"common/item_skill.dat", "item_skill.group.70.name")), "被动提示先于奖励提示")
	assert_true(Messages.slot_at(2).text.contains(AssetCatalog.text_message(
		Msg.SOURCE, Msg.Id.EXPERIENCE_LABEL)), "经验提示排在被动提示之后")
	assert_true(Messages.slot_at(3).text.contains(AssetCatalog.text_message(
		Msg.SOURCE, Msg.Id.MONEY_LABEL)), "金币提示排在经验提示之后")
	assert_eq([Messages.slot_at(4).text, Messages.slot_at(5).text, Messages.slot_at(6).text],
		[Messages.slot_at(4).text, Messages.slot_at(4).text, Messages.slot_at(4).text],
		"三个相同掉落依次保留")
	var notice_count: int = Messages.count()
	assert_eq(notice_count, 7, "原有消息、被动、经验、金币及三个掉落各出现一次")
	assert_true(result.stage == "gain" and not settlement.is_finished(),
		"发奖不依赖经验展示完成")
	result._settlement_step(true)
	result._transition_finished(true)
	assert_signal_emit_count(result, "display_finished", 1, "重复窗口事件不得重复发送完成信号")
	page._result_display_finished()
	field._battle_settlement_ready(settlement)
	assert_eq(Messages.count(), notice_count, "重复回调不重复提示")
	story.complete_battle(story._battle_effect, settlement)
	assert_true(story.progress.parameter == granted.parameter and
		story.progress.inventory == granted.inventory and
		int(story.progress.monsters[0].hp) == int(granted.monsters[0].hp),
		"重复回调和离场不重复发奖或覆盖升级后的生命")
	result.handle_key("Enter")
	var next_story = _battle_story("won", Story.Trigger.BATTLE_RETURNED)
	for slot in range(3, 6):
		next_story.combat.balls[slot].hp = 10
	next_story.combat._random = func(limit: int) -> int: return limit - 1
	next_story.notice_sink = Callable()
	field.story = next_story
	assert_true(page.start(next_story.combat, null, AssetCatalog, next_story.progress))
	assert_eq(page.result_page, result, "同一战斗场景复用结算窗口")
	var next_settlement: BattleSettlement = page.settlement
	page._field._hud_exit_player.advance(10.0)
	assert_false(next_settlement.applied)
	result.window.advance_transition(10.0)
	assert_true(next_settlement.applied, "复用窗口的新一场战斗正常发奖")
	assert_eq(int(next_story.progress.inventory.get("1000", 0)), 3)
	assert_signal_emit_count(result, "display_finished", 2)
	assert_signal_emit_count(page, "settlement_ready", 2, "每场仅发放一次")
	notice_count = Messages.count()
	remove_child(page)
	page.free()
	assert_eq(Messages.message_position, previous_position)
	assert_eq(Messages.count(), notice_count, "跨场景保留待显示消息")
	Messages.advance(10.0)
	field.free()


func test_battle_win_uses_the_successor_trigger() -> void:
	var story = _battle_story("won", Story.Trigger.BATTLE_RETURNED)
	assert_true(story.complete_battle(story._battle_effect, FakeSettlement.new()), "胜利释放战斗门")
	assert_eq(int(story.progress["quest"]), 12,
		"后继触发器 7：置「已打回来」并执行战后剧情")
	var neutral = _battle_story("won", Story.Trigger.MAP)
	assert_true(neutral.complete_battle(neutral._battle_effect, FakeSettlement.new()) and
		int(neutral.progress["quest"]) == 9 and not neutral.take_effects().any(
		func(effect: Dictionary) -> bool: return effect.kind == "game-over"),
		"后继触发器不是 7／8：不置标志，只执行战斗事件自己的收尾记录")


## P0-8：事件 2 的初始包带 `Op.ADD_ITEM(26000, 2000)`。原生 `Item_stdAdd` 的组 26 走
## `Param_moneySET`，所以它直接进 `parameter.moneyBalance`，不进任何背包。
func test_pseudo_money_item() -> void:
	var provider := _provider([_record(Story.Op.ADD_ITEM, [26000, 2000, 0, 0, 0]),
		_record(Story.Op.ADD_ITEM, [1003, 20, 0, 0, 0])])
	provider.gameplay = Fixtures.data({"items": [
		{"id": 1003, "type": 1, "index": 3, "icon": CONSUMABLE_ICON_FRAME}]})
	var story = _story(provider)
	var inventory: Dictionary = story.progress["inventory"]
	assert_eq(int(story.progress["parameter"]["moneyBalance"]), 2000, "组 26 直接加钱")
	assert_true(inventory.size() == 1 and int(inventory.get("1003", 0)) == 20,
		"钱不进背包，后面的真道具照常入包")
	# 原生 `Item_stdAddEx@0x85BE4:56-58`：组 23–26 入账后推一条 fxt415 的无图标提示；
	# 普通道具 `:73-76` 的提示把记录第 133 字节（`kind_specific_85_bits`）当图标帧。
	var obtained: Array = story.take_effects().filter(func(effect: Dictionary) -> bool:
		return effect.kind == "item-obtained")
	assert_true(obtained.size() == 2 and int(obtained[0].iconFrame) == -1 and
		int(obtained[0].count) == 2000,
		"组 26 的「获得金币」提示无图标（`Item_stdAddEx@0x85BE4:58` 传 0xFFFFFFFF）")
	assert_true(int(obtained[1].iconFrame) == CONSUMABLE_ICON_FRAME and
		int(obtained[1].count) == 20,
		"道具入手提示带 ui_item 帧号（`Item_stdAddEx@0x85BE4:76`）")


## P2-231：组 25 伪道具走 `Param_expSET(6u, 数量)`——数量进主角经验余量
## （`development.experience`），阈值按 `Param_expINIT` 的主角式 `65 × 等级²` 逐级扣、
## 等级写 `parameter.level`，每升一级 `ability_points += 3`（`development.points`）；
## 99 级封顶且余数清零（`point_remainder = level != 99 ? 余数 : 0`）。
func test_pseudo_experience_item() -> void:
	var experience_id := ItemKind.id_of(ItemInventoryRules.Pseudo.EXPERIENCE, 0)
	var story = _story(_provider([_record(Story.Op.ADD_ITEM, [experience_id, 200, 0, 0, 0])]))
	var development: Dictionary = story.progress["parameter"]["development"]
	assert_true(int(story.progress["parameter"]["level"]) == 2 and
		int(development["experience"]) == 135 and int(development["points"]) == 3 and
		story.progress["inventory"].is_empty() and
		Story.validate_progress(story.progress, 0),
		"组 25 加英雄经验：65 点升一级并给 3 点能力点，余 135 不到下一级 260；不入包且存档仍合法")
	var capped: Dictionary = Story.initial_progress(0, 2)
	capped["parameter"]["level"] = MonsterAttribute.LEVEL_MAX
	var story_capped = _story(_provider([_record(Story.Op.ADD_ITEM,
		[experience_id, 5000, 0, 0, 0])]), capped)
	var capped_development: Dictionary = story_capped.progress["parameter"]["development"]
	assert_true(int(story_capped.progress["parameter"]["level"]) == MonsterAttribute.LEVEL_MAX and
		int(capped_development["experience"]) == 0 and int(capped_development["points"]) == 0,
		"99 级再吃经验不升级、余数清零")


func test_pseudo_placeholder_items_only_emit_notifications() -> void:
	var story = _story(_provider([
		_record(Story.Op.ADD_ITEM, [23000, 7, 0, 0, 0]),
		_record(Story.Op.ADD_ITEM, [24000, 9, 0, 0, 0])]))
	var effects: Array = story.take_effects().filter(func(effect: Dictionary) -> bool:
		return effect.kind == "item-obtained")
	assert_true(story.progress["inventory"].is_empty() and
		int(story.progress["parameter"]["moneyBalance"]) == 0 and
		int(story.progress["parameter"]["development"]["experience"]) == 0,
		"组 23／24 不入包、不重复增加经验或金币")
	assert_true(effects.size() == 2 and int(effects[0].itemId) == 23000 and
		int(effects[1].itemId) == 24000 and int(effects[0].iconFrame) == -1 and
		int(effects[1].iconFrame) == -1, "组 23／24 仍分别发出无图标提示")


## 原生 `Evt_stdPROC:1079-1081`：`Op.ADD_MONSTER` 入包后还要 `Ball_stdPartyOn`——有空位补进
## 队尾，三名已满时先把 0 号踢下去。新手教程事件 0 的三只临时精灵就是靠这一步顶满出战队伍；
## 之前只入包不入队，教程末尾的脚本战斗会因「当前队伍不足」卡死。
func test_event_monsters_join_the_party() -> void:
	var provider := _provider([
		_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0]),
		_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0]),
		_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0]),
		_record(Story.Op.BATTLE, [9, 0, 0, 0, 0])])
	provider.gameplay = Fixtures.data({
		"monsters": [{"id": 49, "kind": 0,
			"attribute_group": 3, "attribute_entry": 2,
			"ability_inputs": [14, 13, 12, 11, 17, 16],
			"attribute_inputs": [16, 4, 22, 2, 11, 2]}],
		"script_battles": {9: {"constructors": [
			[49, 10, 0, 0, 0, 0, 0, 0, -1, -1],
			[49, 10, 0, 0, 0, 0, 0, 0, -1, -1],
			[49, 10, 0, 0, 0, 0, 0, 0, -1, -1]]}},
	})
	var story = _story(provider)
	assert_eq(story.progress.get("partyOrder", []), [0, 1, 2], "事件建的精灵入包后进队伍")
	var obtained: Array = story.take_effects().filter(
		func(effect: Dictionary) -> bool: return effect.kind == "monster-obtained")
	assert_eq([obtained.size(), int(obtained[0].species), int(obtained[0].grade),
		int(obtained[0].attribute)], [3, 49, 2, 2],
		"事件建球同样经 Ball_stdAddEx：三只各推一条「获得」，品级 2、属性球下标 2")
	assert_true(story.combat != null,
		"教程末尾的脚本战斗不再因为空队伍被拒")
	story.combat = null
	story._pending.clear()
	story.progress.eventId = 0
	story.progress.cursor = 1
	provider.events[0] = {"records": [_record(0), _record(Story.Op.BATTLE, [9, 0, 0, 0, 0])]}
	provider.events[1] = {"records": []}
	var before: Dictionary = story.progress.duplicate(true)
	assert_false(story._battle._start_battle(9))
	assert_push_error("剧情事件缺少触发条件或动作")
	assert_eq(story.progress, before, "后继事件损坏时不改存档")
	assert_true(story.combat == null and story._pending.is_empty(),
		"后继事件损坏时不建立战斗或等待门")
	provider.events.erase(1)
	assert_true(story._battle._start_battle(9), "链末尾没有后继事件仍须进入战斗")
	assert_true(story._step_index_idle and story.progress.eventId == 1 and \
		story._pending.kind == "battle" and story.combat != null,
		"事件结束后仍保留战斗完成门")
	assert_eq(story._battle._post_battle_trigger(), Story.Trigger.ALWAYS)
	story.combat.result = "won"
	assert_true(story.complete_battle(story._battle_effect, FakeSettlement.new()))
	assert_true(story._step_index_idle and story._pending.is_empty(),
		"胜利后保持事件结束且释放战斗门")
	story._step_index_idle = false
	story.progress.eventId = 0
	story.progress.cursor = 1
	assert_true(story._battle._start_battle(9))
	story.combat.result = "lost"
	assert_true(story.complete_battle(story._battle_effect))
	assert_true(story.take_effects().any(func(effect: Dictionary) -> bool:
		return effect.kind == "game-over"), "无后继触发器的败北回到标题")
	story.dispose()


## 队伍已满时再建一只：先把 0 号踢下去，再补进队尾（原生 `Ball_stdPartyOff` + `PartyOn`）。
func test_event_monster_evicts_first_when_party_full() -> void:
	var provider := _provider([
		_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0]),
		_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0]),
		_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0]),
		_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0])])
	provider.gameplay = Fixtures.data({
		"monsters": [{"id": 49, "kind": 0,
			"ability_inputs": [14, 13, 12, 11, 17, 16],
			"attribute_inputs": [16, 4, 22, 2, 11, 2]}],
	})
	var story = _story(provider)
	assert_eq(story.progress.get("partyOrder", []), [1, 2, 3], "满队后建球：踢掉 0 号、新的补队尾")


func test_event_monster_full_bag_warns_and_continues() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.events[0] = {"records": [
		_record(Story.Trigger.INTERACT_LATCH, [7, 0, 0, 0, 0]),
		_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	var state: Dictionary = Story.initial_progress(0, 2)
	state.monsterCapacity = 1
	state.monsters = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "experience": 0}]
	state.partyOrder = [0]
	var rolls: Array = []
	var story: Story = Story.new(provider, state, StoryBattle, func(limit: int) -> int:
		rolls.append(limit)
		return 0)
	story.notice_sink = Callable(story, "_emit")
	story.initialize()
	story.take_effects()
	rolls.clear()
	var before: Dictionary = story.progress.duplicate(true)
	assert_true(story.trigger_interaction(7))
	assert_push_warning("剧情赠送精灵失败：怪物背包已满（物种 49）")
	assert_eq(story.progress.monsters, before.monsters, "满包不能改变精灵")
	assert_eq(story.progress.partyOrder, before.partyOrder, "满包不能改变队伍")
	assert_eq(rolls, [7], "入包失败前仍构造个体并抽取性格")
	assert_eq(story._pending.kind, "timeline", "满包后继续执行后续等待")
	assert_false(story.take_effects().any(func(effect: Dictionary) -> bool:
		return effect.kind == "monster-obtained"), "失败不发送获得提示")
	story.dispose()


func test_event_monster_missing_resource_blocks_even_when_bag_full() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.events[0] = {"records": [
		_record(Story.Trigger.INTERACT_LATCH, [7, 0, 0, 0, 0]),
		_record(Story.Op.ADD_MONSTER, [32000, 10, 0, -1, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	var state: Dictionary = Story.initial_progress(0, 2)
	state.monsterCapacity = 1
	state.monsters = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "experience": 0}]
	state.partyOrder = [0]
	var story: Story = _story(provider, state)
	assert_true(story.trigger_interaction(7))
	assert_push_error("缺少原物种 32000")
	assert_push_error("剧情指令执行失败：事件 0、步骤 1")
	assert_eq(story.progress.cursor, 1, "资源缺失不能按满包处理并继续")
	assert_true(story._pending.is_empty())
	story.dispose()


func test_event_monster_invalid_capacity_blocks() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.events[0] = {"records": [
		_record(Story.Trigger.INTERACT_LATCH, [7, 0, 0, 0, 0]),
		_record(Story.Op.ADD_MONSTER, [49, 10, 0, -1, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	var story: Story = _story(provider)
	story.progress.monsterCapacity = 0
	assert_true(story.trigger_interaction(7))
	assert_push_error("存档缺少合法的 monsterCapacity：0")
	assert_push_error("剧情指令执行失败：事件 0、步骤 1")
	assert_eq(story.progress.cursor, 1, "损坏的容量不能按普通满包处理")
	story.dispose()


## 旧版本允许教程中存档，会留下「临时精灵在包里、出战队伍为空」的档；读档时按
## `Op.ADD_MONSTER` 的入队规则补前三只（只对没做完教程的档动手）。
func test_tutorial_save_with_empty_party_is_repaired() -> void:
	var state: Dictionary = Story.initial_progress(0, 2)
	state["eventId"] = 1
	state.erase("partyOrder")
	state["monsters"] = []
	for _index in range(3):
		state["monsters"].append({"species": 49, "level": 10,
			"nativeArguments": [49, 10, 0, -1, 0], "nickname": 0, "experience": 0,
			"hp": 0, "sp": 0})
	var provider := _provider([])
	provider.gameplay = Fixtures.data({"monsters": [{"id": 49, "kind": 0,
		"ability_inputs": [14, 13, 12, 11, 17, 16],
		"attribute_inputs": [16, 4, 22, 2, 11, 2]}]})
	var story = _story(provider, state)
	assert_eq(story.progress.get("partyOrder", []), [0, 1, 2],
		"教程期旧档的空队伍按 ADD_MONSTER 规则补上前三只")
	# 已完成教程的存档不动：正常空队伍是合法状态。
	var finished: Dictionary = state.duplicate(true)
	finished["eventId"] = Story.TUTORIAL_LAST_EVENT + 1
	finished.erase("partyOrder")
	var done = _story(_provider([]), finished)
	assert_false(done.progress.has("partyOrder"), "过了教程的存档不补队伍")


## 手动存档准入：原生 `ParamData.current_event_resource_id > 2`。
## 教程跑的是事件 0..2，进事件 3 之后（教程完成）才允许存档。
func test_save_admission_follows_tutorial() -> void:
	var story = _story(_provider([]))
	assert_false(story.save_admitted(), "事件 0（教程开头）不允许存档")
	story.progress["eventId"] = Story.TUTORIAL_LAST_EVENT
	assert_false(story.save_admitted(), "教程最后一号事件仍不允许存档")
	story.progress["eventId"] = Story.TUTORIAL_LAST_EVENT + 1
	assert_true(story.save_admitted(), "进事件 3（教程完成）后才允许存档")


func test_island_save_updates_progress_without_overwriting_saved_location() -> void:
	var progress := Story.initial_progress(0, 2)
	progress["eventId"] = Story.TUTORIAL_LAST_EVENT + 1
	progress["camera"] = {"x": 4, "y": 5}
	progress["monsters"] = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 0}]
	var story := _story(_provider([]), progress.duplicate(true))
	progress = story.stable_state()
	var directory := "user://island-save-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := SaveStore.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var field := FieldRuntime.new()
	field.story = story
	field._store = store
	assert_eq(store.save(0, progress), OK)
	var expected := progress.duplicate(true)
	var island_rules: IslandRulesConfig = AssetCatalog.island_rules as IslandRulesConfig
	for map_id: int in [island_rules.map_first, island_rules.map_last, island_rules.interior_map_id]:
		Story.place_hero(story.progress, map_id, Vector2i(15, 13))
		story.progress["music"] = 2
		story.progress["inventory"] = {"1003": map_id}
		story.progress["monsters"][0]["experience"] += 1
		expected["inventory"] = {"1003": map_id}
		expected["monsters"][0]["experience"] += 1
		var live: Dictionary = story.stable_state()
		assert_eq(field._commit_save(), OK, "岛群与岛内民居均可保存角色数据")
		var loaded: Dictionary = store.load_slot(0)
		assert_eq(loaded.progress, expected, "角色数据更新，地图／演员／镜头／曲目沿用原槽")
		assert_eq(story.stable_state(), live, "存档不传送正在岛上游玩的角色")
		story.progress["parameter"]["moneyBalance"] += 1
		expected["parameter"]["moneyBalance"] += 1
		field._save_from_event()
		assert_eq(store.load_slot(0).progress, expected, "岛上自动存档同样保留原位置")
	story.progress["eventId"] = Story.TUTORIAL_LAST_EVENT
	assert_true(field.save_blocked(), "岛上仍受教程门槛约束")
	story.progress["eventId"] = Story.TUTORIAL_LAST_EVENT + 1
	story.running = true
	assert_true(field.save_blocked(), "岛上仍不能保存不稳定的剧情状态")
	story.running = false
	Story.place_hero(story.progress, 0, Vector2i(9, 10))
	assert_eq(field._commit_save(), OK)
	assert_eq(store.load_slot(0).progress, story.stable_state(), "离岛后恢复保存当前位置")
	var saved_location: Dictionary = store.load_slot(0).progress
	Story.place_hero(story.progress, 0, Vector2i(11, 12))
	story.progress["inventory"] = {"1003": 3}
	saved_location["inventory"] = {"1003": 3}
	assert_eq(field._persist_state(story.stable_state(), false), OK)
	assert_eq(store.load_slot(0).progress, saved_location, "false 参数在普通地图也只保留位置、更新角色数据")
	assert_eq(field._persist_state(story.stable_state()), OK)
	assert_eq(store.load_slot(0).progress, story.stable_state(), "参数默认 true，正常保存当前位置")
	store.delete_slot(0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))
	field.free()
	story.dispose()


func test_island_save_succeeds_for_empty_and_previously_island_slots() -> void:
	var progress := Story.initial_progress(0, 2)
	progress["eventId"] = Story.TUTORIAL_LAST_EVENT + 1
	var story := _story(_provider([]), progress)
	var directory := "user://island-save-result-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := SaveStore.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var field := SaveResultField.new()
	field.story = story
	field._store = store
	var initial: Dictionary = store.load_slot(0).progress
	var island_rules: IslandRulesConfig = AssetCatalog.island_rules as IslandRulesConfig
	Story.place_hero(story.progress, island_rules.map_first, Vector2i(15, 13))
	story.progress["inventory"] = {"1003": 2}
	assert_eq(field.save_game(), OK, "岛上首次保存也实际写盘并提示成功")
	var saved: Dictionary = store.load_slot(0).progress
	assert_eq([field.saved_message, saved.mapId, saved.player, saved.inventory],
		[Msg.Id.FIELD_SAVE_DONE, initial.mapId, initial.player, {"1003": 2}],
		"成功提示与角色数据落盘一致，地点沿用空槽的初始位置")
	var old_island: Dictionary = story.stable_state()
	assert_eq(store.save(0, old_island), OK)
	Story.place_hero(story.progress, island_rules.map_last, Vector2i(2, 3))
	story.progress["parameter"]["moneyBalance"] = 10
	field.saved_message = -1
	assert_eq(field.save_game(), OK, "旧档地点已在岛上不应阻止保存")
	var expected := old_island.duplicate(true)
	expected["parameter"]["moneyBalance"] = 10
	assert_eq([field.saved_message, store.load_slot(0).progress],
		[Msg.Id.FIELD_SAVE_DONE, expected], "显示已存档并更新角色数据，不覆盖旧档地点")
	store.delete_slot(0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))
	field.free()
	story.dispose()


func test_script_battle_with_short_party() -> void:
	var enemy := [49, 10, 0, 0, 0, 0, 0, 0, -1, -1]
	for order: Array in [[2], [2, 0]]:
		var provider := _provider([_record(Story.Op.BATTLE, [9, 0, 0, 0, 0])])
		provider.events[1].records[0] = _record(Story.Trigger.BATTLE_RETURNED_ALT)
		provider.gameplay = Fixtures.battle_catalog()
		provider.gameplay.script_battles.append(Fixtures.script_battle(9,
			{"constructors": [enemy, enemy, enemy]}))
		var state := Story.initial_progress(0, 2)
		for index in 3:
			state.monsters.append({"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
				"nickname": 0, "experience": 0, "hp": 1, "sp": 0})
		state.partyOrder = order
		var story = _story(provider, state)
		assert_not_null(story.combat)
		if story.combat != null:
			assert_eq(story.combat.balls.size(), 6)
			for slot in range(3 + order.size(), 6):
				assert_eq(story.combat.balls[slot], {})
			story.combat.result = "lost"
			assert_true(story.complete_battle(story._battle_effect))
			for index: int in order:
				assert_gt(int(story.progress.monsters[index].hp), 1)
			assert_eq(story.progress.monsters[1].hp, 1)
		story.dispose()


## P0-8：脚本战斗的敌人可以是 `kind = 1` 的物种。原生建球只走 `Ball_stdSet` →
## `Item_stdSet` → `Item_datBasic` 的 `物种号 % 1000` 查表，没有物种种类闸门，
## 而出货表里 13 场脚本战斗的敌人就是 `kind = 1`（例如 51 的 31、75 的 92）。
## 觉醒档（构造参数第 6 项 = 1）按原生把物种号写成 +1000，被动照常进 `passives[效果号]`。
func test_script_battle_accepts_kind_one_species() -> void:
	var provider := _provider([_record(Story.Op.BATTLE, [9, 0, 0, 0, 0])])
	provider.gameplay = Fixtures.data({
		"monsters": [
			{"id": 31, "kind": 1, "ability_inputs": [26, 26, 25, 24, 22, 22],
				"attribute_inputs": [21, 7, 25, 5, 8, 7]},
			{"id": 49, "kind": 0, "ability_inputs": [14, 13, 12, 11, 17, 16],
				"attribute_inputs": [16, 4, 22, 2, 11, 2]},
		],
		"passives": [{"id": 162, "effect": 64, "base": 33, "increment": 1}],
		"script_battles": {9: {"constructors": [
			[31, 10, 0, 7, 0, 1, 162, 1, -1, -1],
			[31, 10, 0, 0, 0, 0, 0, 0, -1, -1],
			[31, 10, 0, 0, 0, 0, 0, 0, -1, -1]]}},
	})
	var state: Dictionary = Story.initial_progress(0, 2)
	var members: Array = []
	for _index in range(3):
		members.append({"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
			"nickname": 0, "experience": 0, "hp": 0, "sp": 0})
	members[0]["passiveSlots"] = [[162, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]
	members[0]["brainCurrent"] = 12
	state["monsters"] = members
	state["partyOrder"] = [0, 1, 2]
	var story = _story(provider, state)
	assert_true(story.combat != null,
		"kind = 1 的敌人不再被判成构造输入损坏")
	assert_eq([int(story.combat.balls[0]["species"]), Battle.is_awakened(story.combat.balls[0]),
		int(story.combat.balls[0]["passives"][64])],
		[31, true, 33], "觉醒状态与物种号分开保存，被动 64 的数值进表")
	assert_eq(story.combat.balls[3].passives[64], 33, "剧情战斗加载我方精灵的已学被动")
	var party: Dictionary = story.combat.balls[3]
	var standard: Dictionary = Menu.native_member_details(story.progress, provider.gameplay, 0).ball
	var unenhanced := Battle.make_ball(provider.gameplay, [49, 10, -1, 0, 0, 0, 0, 0, -1, -1],
		0, members[0].passiveSlots)
	assert_eq([party.stats, party.max_hp, party.speed], [standard.stats, standard.max_hp, standard.speed],
		"剧情战斗与普通战斗使用相同的成员属性")
	assert_true(party.stats[0] > unenhanced.stats[0] and party.max_hp > unenhanced.max_hp and
		party.speed > unenhanced.speed, "强化实际提高攻击、生命上限和速度")
	var enemy_expected := Battle.make_ball(provider.gameplay, [31, 10, 0, 7, 0, 1, 162, 1, -1, -1], 0)
	assert_eq(story.combat.balls[0].stats, enemy_expected.stats, "敌方使用剧情配置的强化等级")
	story.progress.monsters[0].brainCurrent = 20
	assert_eq(Battle.awaken_ball(party, provider.gameplay), "")
	var awakened_expected := Battle.make_ball(provider.gameplay, [49, 10, -1, 20, 0, 1, 0, 0, -1, -1],
		0, party.passive_slots)
	assert_eq([party.stats, party.max_hp, party.speed],
		[awakened_expected.stats, awakened_expected.max_hp, awakened_expected.speed],
		"觉醒重算读取当前强化等级，而不是建球时的旧值")
	story.dispose()


## 地图全屏特效（`wiki\field\map-effects.md`）与地图滤镜：opcode 3 子模式 5 的「开／关」两档，
func test_map_effect_tiers() -> void:
	var story = _story(_provider([
		_record(Story.Op.SCREEN_EFFECT,
			[Story.ScreenEffect.MAP_EFFECT, 0, MapEffectCatalog.BLACKOUT_PARAMETER, 0, 0]),
		_record(Story.Op.SCREEN_EFFECT, [Story.ScreenEffect.MAP_EFFECT, 0, 0, 0, 0])]))
	var tiers: Array = []
	for effect: Dictionary in story.take_effects():
		if effect.kind == "map-effect":
			tiers.append(int(effect.tier))
	assert_eq(tiers, [MapEffectCatalog.Kind.BLACK, MapEffectCatalog.Kind.BLANK],
		"子模式 5：match_parameter 4 → 整屏黑，其余值 → 复位")
	# 3 = `MapFilter.DARK` 之后的下一个值，原生两个绘制函数都当它不存在。
	var inert = _story(_provider([
		_record(Story.Op.MAP_FILTER, [Story.MapFilter.DARK + 1, 0, 0, 0, 0])]))
	var modes: Array = []
	for effect: Dictionary in inert.take_effects():
		if effect.kind == "map-filter":
			modes.append(int(effect.mode))
	assert_true(not modes.is_empty() and
		not modes.has(Story.MapFilter.GRAY) and not modes.has(Story.MapFilter.DARK),
		"未确认的地图滤镜值按原生静默：不再 _block，也不切任何滤镜")


func test_map_filter_clears_previous_map_effect() -> void:
	var story: Story = _story(_provider([
		_record(Story.Op.SCREEN_EFFECT,
			[Story.ScreenEffect.MAP_EFFECT, 0, MapEffectCatalog.BLACKOUT_PARAMETER, 0, 0]),
		_record(Story.Op.MAP_FILTER, [Story.MapFilter.GRAY, 0, 0, 0, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]))
	var tiers: Array = []
	var modes: Array = []
	for effect: Dictionary in story.take_effects():
		if effect.kind == "map-effect":
			tiers.append(int(effect.tier))
		elif effect.kind == "map-filter":
			modes.append(int(effect.mode))
	assert_eq(tiers, [MapEffectCatalog.Kind.BLACK, MapEffectCatalog.Kind.BLANK],
		"设置滤镜时释放先前的全屏地图特效")
	assert_eq(modes, [Story.MapFilter.GRAY])
	story.dispose()


## 事件镜头（`Evt_camSET`／`wiki\event\event-camera.md`）：`p[1]` 是 `Map_posFOCUS`
## 的模式号而不是帧数——0／1 立即放行，2 起停在等待里，直到 field 侧收敛后 `complete_camera`。
func test_event_camera_modes() -> void:
	var instant = _story(_provider([
		_record(Story.Op.CAMERA, [1807, Story.CameraMode.INSTANT, 0, 0, 0]),
		_record(21, [7, 0, 0, 0, 0])]))
	var instant_target_focused := false
	for effect: Dictionary in instant.take_effects():
		if effect.kind == "focus" and effect.position == {"x": 18, "y": 7}:
			instant_target_focused = true
	assert_true(instant_target_focused and instant.progress["quest"] == 7,
		"模式 1：一步定位到瓦片 (18, 7) 并继续执行下一条指令")
	var follow = _story(_provider([
		_record(Story.Op.CAMERA, [1807, Story.CameraMode.FOLLOW, 0, 0, 0]),
		_record(21, [8, 0, 0, 0, 0])]))
	var follow_targeted := false
	for effect: Dictionary in follow.take_effects():
		if effect.kind == "focus" and effect.position == {"x": 18, "y": 7}:
			follow_targeted = true
	assert_true(follow.progress["quest"] == 8 and not follow_targeted,
		"模式 0：镜头交回英雄，同样不等待")

	var pan = _story(_provider([
		_record(Story.Op.CAMERA, [1807, Story.CameraMode.PAN_FAST, 0, 0, 0]),
		_record(21, [9, 0, 0, 0, 0])]))
	var pan_id := -1
	for effect: Dictionary in pan.take_effects():
		if effect.kind == "camera-pan":
			pan_id = int(effect.id)
	pan.pump()
	assert_eq([pan_id > 0, pan._pending.get("kind"), pan.progress["quest"]], [true, "camera", 0],
		"模式 2：停在镜头等待，时间推进也不放行，后续指令仍未执行")
	assert_true(pan.complete_camera(pan_id) and pan.progress["quest"] == 9,
		"收敛到位后 complete_camera 放行并继续执行后续指令")
	assert_false(pan._instructions._op_camera([1807, Story.CameraMode.HALF_CONVERGE, 0, 0, 0]))
	assert_push_error("剧情定点镜头模式")
	instant.dispose()
	follow.dispose()
	pan.dispose()


## 造一场「已打完」的事件战：战斗事件自己的触发器是 RECT（用不存在的地图号停在门口），
## 战后**后继事件**（eventId + 1）的触发器是 `trigger`；队伍三只写在 progress 里，
## `combat.result` 由 `result` 指定。
func _battle_story(result: String, trigger: int) -> RefCounted:
	var provider := FixtureProvider.new()
	provider.events[0] = {"records": [_record(Story.Trigger.RECT, [99, 0, 0, 0, 0]),
		_record(21, [9, 0, 0, 0, 0])]}
	# 触发器 1（MAP）用不存在的地图号，保证 initialize() 时事件停在门口不进记录。
	var map_id := 0
	if trigger == Story.Trigger.MAP:
		map_id = 99
	var params: Array = [map_id, 0, 0, 0, 0]
	provider.events[1] = {"records": [_record(trigger, params), _record(21, [12, 0, 0, 0, 0])]}
	provider.events[2] = {"records": [_record(Story.Trigger.MAP, [99, 0, 0, 0, 0])]}
	var story = _story(provider)
	var members: Array = []
	for _index in range(3):
		members.append({"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
			"nickname": 0, "experience": 0, "hp": 0, "sp": 0})
	story.progress["monsters"] = members
	story.progress["partyOrder"] = [0, 1, 2]
	story._battle_order = [0, 1, 2]
	var balls: Array = []
	for _index in range(6):
		balls.append(Battle.make_ball(story._gameplay(), [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0))
	story.combat = Battle.new(balls.slice(0, 3), balls.slice(3, 6),
		func(_limit: int) -> int: return 0)
	for ball: Dictionary in story.combat.balls:
		ball.hp = 0
	story.combat.bind_party(story.progress, story._battle_order)
	story.combat.result = result
	story.progress["cursor"] = 1
	story._battle_returned = false
	story._battle_effect = story._emit("battle", {"scriptId": 1})
	story._pending = {"kind": "battle", "id": story._battle_effect, "eventId": 0,
		"cursor": 1, "opcode": 33}
	story.take_effects()
	return story


## 事件链末端（`wiki\event\event-end.md`）：后继号在事件表里不存在时，原生 `Evt_stdNEXT:14`
## 照样 `Evt_stdINIT(102)`，`Evt_stdSTYLE` 取不到资源就把 `EvtData.step_index` 置 −1，
## `Evt_stdPROC:92` 随即返回 0 → 安静结束、野外拿回控制权，不是数据缺损。
func test_chain_end_without_successor() -> void:
	var provider := FixtureProvider.new()
	provider.events[0] = {"records": [_record(Story.Trigger.ALWAYS), _record(21, [3, 0, 0, 0, 0])]}
	var story = _story(provider)
	assert_true(not story.running and story._pending.is_empty() and
		story.progress["eventId"] == 1 and story._step_index_idle,
		"后继事件不存在时安静结束：不落边界、无待办效果、事件号前进到不存在的 1")
	assert_eq(int(story.progress["quest"]), -1, "事件链结束时清除当前任务")
	assert_true(Story.validate_progress(story.progress, 0), "结束状态可以保存")
	var resources: WorldResources = WorldResources.new()
	assert_eq(resources.quest_label(story.progress.quest), "", "无任务时不加载任务文本")
	var invalid_quest: Dictionary = story.progress.duplicate(true)
	invalid_quest.quest = -2
	assert_false(Story.validate_progress(invalid_quest, 0))
	invalid_quest.quest = -1.0
	assert_false(Story.validate_progress(invalid_quest, 0))
	assert_true(not story.trigger_interaction(0), "安静结束后不再轮询触发器（原生 step_index = -1）")
	story.pump()
	assert_true(story.progress["eventId"] == 1,
		"pump 不再重试加载缺失事件")

	var jumping := FixtureProvider.new()
	jumping.events[0] = {"records": [_record(Story.Trigger.ALWAYS), _record(Story.Op.SET_QUEST, [3, 0, 0, 0, 0]),
		_record(Story.Op.JUMP, [99, 0, 0, 0, 0])]}
	var jump_story = _story(jumping)
	assert_true(jump_story._step_index_idle and
		jump_story.progress["eventId"] == 99,
		"跳转目标不存在时同样安静结束（跳转分支也是 Evt_stdINIT）")
	assert_eq(int(jump_story.progress["quest"]), -1, "跳转到不存在的事件也清除当前任务")

	var continued = _story(_provider([_record(21, [3, 0, 0, 0, 0])]))
	assert_true(not continued._step_index_idle and
		continued.progress["eventId"] == 1 and continued.progress["cursor"] == 0,
		"存在的后继事件照原样继续（event 1 的触发器 1 在等地图号 99）")
	assert_eq(int(continued.progress["quest"]), 3, "存在后继事件时保留当前任务")
	continued.quest_progress = 7
	continued._mark_step_idle(99)
	assert_eq(continued.quest_progress, 7, "仅清除任务号，不重置计数")
	var saved: Dictionary = Story.initial_progress(0, 2)
	saved.eventId = 99
	saved.quest = 3
	var loaded: Story = _story(FixtureProvider.new(), saved)
	assert_true(loaded._step_index_idle)
	assert_eq(int(loaded.progress["quest"]), -1, "载入已结束的事件链时也清除当前任务")
	story.dispose()
	jump_story.dispose()
	continued.dispose()
	loaded.dispose()


## opcode 16 的放行条件照 `Evt_stdPROC` case 0x10：所有活动对象的 `animation_id` 都为 0
## 才继续；表情画在对象自身的 +272／+274（`Field_Emoticon_procDraw`），不在判定里。
## 见 wiki\field\field-animation-wait.md。
func test_wait_animations_gate() -> void:
	var story = _story(_provider([_record(Story.Op.MOVE_ACTOR, [0, 305, 0, 0, 0]),
		_record(Story.Op.WAIT_ANIMATIONS), _record(21, [9, 0, 0, 0, 0])]))
	var move_id := -1
	for effect: Dictionary in story.take_effects():
		if effect.kind == "move":
			move_id = int(effect.id)
	assert_true(move_id >= 0 and int(story.progress["quest"]) == 0,
		"角色还有移动动作时 opcode 16 不放行")
	assert_true(story.complete_effect(move_id), "移动到位后动作清成待机")
	story.pump()
	assert_eq(int(story.progress["quest"]), 9, "对象动作清零后放行到下一条记录")

	var emotive = _story(_provider([_record(Story.Op.EMOTION, [0, 7, 1, 0, 0]),
		_record(Story.Op.WAIT_ANIMATIONS), _record(21, [11, 0, 0, 0, 0])]))
	emotive.pump()
	assert_eq([int(emotive.progress["quest"]), emotive.progress["actors"][0].emotion], [11, 7],
		"挂着表情不算「在播」：opcode 16 照常放行")

## 初始精灵选择（`Evt_stdPROC` case 0x20）：`Game_Character_Select_init` 的六个
## 流派候选 → `Game_Book_Monster_init:18-26` 的五只候选 → `:38-94` 入队。
## 见 wiki\growth\starter-select.md。
func test_starter_select() -> void:
	var provider := FixtureProvider.new()
	provider.gameplay = Fixtures.data({"monsters": [
		{"id": 4, "kind": 0, "attribute_group": 1,
			"ability_inputs": [32, 37, 35, 35, 34, 33], "attribute_inputs": [21, 9, 27, 7, 10, 7]},
		{"id": 5, "kind": 0, "attribute_group": 1,
			"ability_inputs": [32, 37, 35, 35, 34, 33], "attribute_inputs": [21, 9, 27, 7, 10, 7]},
		# 同伴两只（`Game_Book_Monster_mKeyPressed:85-94`）：流派 0 → 组 (0+4)%6=4、(0+2)%6=2，
		# 夹具的随机数恒取组内第一只，所以是 88／44。
		{"id": 44, "kind": 0, "attribute_group": 1,
			"ability_inputs": [32, 37, 35, 35, 34, 33], "attribute_inputs": [21, 9, 27, 7, 10, 7]},
		{"id": 88, "kind": 0, "attribute_group": 1,
			"ability_inputs": [32, 37, 35, 35, 34, 33], "attribute_inputs": [21, 9, 27, 7, 10, 7]},
	]})
	provider.events[0] = {"records": [_record(Story.Op.NONE),
		_record(Story.Op.MASTERY_SELECT), _record(Story.Op.SET_QUEST, [17, 0, 0, 0, 0])]}
	provider.events[1] = {"records": [_record(Story.Trigger.MAP, [99, 0, 0, 0, 0])]}
	var story = _story(provider)
	var first := _mastery_effect(story)
	assert_eq([first.get("species"), int(first.get("stage"))],
		[Story.mastery_species_choices(), Story.MasteryStage.MASTERY],
		"一级给出六个流派候选（Game_Character_Select_init）")
	assert_true(story.complete_mastery(int(first.get("id", -1)), 0),
		"一级确认写 preferredMastery 并换到二级候选")
	var second := _mastery_effect(story)
	assert_eq([int(story.progress["parameter"]["preferredMastery"]), second.get("species")],
		[0, [4, 5, 6, 7, 8]],
		"二级候选是 22 * 流派 + 4 .. + 8（Game_Book_Monster_init）")
	var starter_id := int(second.get("id", -1))
	assert_true(story.return_mastery() and story.complete_mastery(starter_id, 0),
		"二级 BACK 退回一级后仍能重新确认流派")
	var again := _mastery_effect(story)
	assert_true(story.complete_mastery(int(again.get("id", -1)), 1),
		"二级确认把选中的那只入包并放行事件")
	assert_eq([story.progress["monsters"].size(), int(story.progress["monsters"][0]["species"]),
		int(story.progress["monsters"][0]["level"]), story.progress["partyOrder"],
		story.progress["book"][Book.BOOK_MONSTERS], int(story.progress["quest"])],
		[3, 5, 1, [0, 1, 2], [5, 44, 88], 17],
		"选中的那只等级 1 入包并进队伍，另赠两只同伴一起进队，事件继续跑到后面的记录")
	assert_eq([int(story.progress["monsters"][1]["species"]) / Book.MONSTER_SLOTS,
		int(story.progress["monsters"][2]["species"]) / Book.MONSTER_SLOTS],
		[(0 + 4) % Story.mastery_species_choices().size(),
			(0 + 2) % Story.mastery_species_choices().size()],
		"两只同伴分别落在「流派 + 4」「流派 + 2」那一组（Game_Book_Monster_mKeyPressed:85-94）")
	var obtained: Array = story.take_effects().filter(
		func(effect: Dictionary) -> bool: return effect.kind == "monster-obtained")
	assert_eq(obtained.map(func(effect: Dictionary) -> int: return int(effect.species)),
		[5, 88, 44],
		"初始精灵三只各推一条「获得」（主精灵 + 两只同伴，Game_Book_Monster_mKeyPressed:38-94）")
	assert_true(Story.validate_progress(story.progress, 0), "入队后的进度仍能通过存档校验")


## 取最近一次流派选择效果（`initialize` 会先发地图／角色这类无关键）。
func _mastery_effect(story: RefCounted) -> Dictionary:
	var found: Dictionary = {}
	for effect: Dictionary in story.take_effects():
		if effect.get("kind") == "mastery-select":
			found = effect
	return found


## 新手剧情的临时精灵回收。事件 0 用 `Op.ADD_MONSTER`（`Evt_stdPROC` case 0x1F）给三只
## 等级 66 的临时精灵（`events.tres` 事件 0 的 49／62／86），事件 2 末尾先
## `Op.INIT_PARAMETERS`（`Param_stdInit` → `Ball_bagInit`／`Item_bagInit`：清背包与角色状态，
## 但**不动**图鉴位图），再由初始精灵确认的 `Game_Book_Monster_mKeyPressed:42-69`
## 把 132 位怪物图鉴清零并登记新的三只。所以过完剧情后背包／图鉴／队伍都只剩确认的那三只。
func test_starter_select_recycles_prologue_monsters() -> void:
	var provider := FixtureProvider.new()
	provider.gameplay = Fixtures.data({"monsters": [
		{"id": 5, "kind": 0, "attribute_group": 1,
			"ability_inputs": [32, 37, 35, 35, 34, 33], "attribute_inputs": [21, 9, 27, 7, 10, 7]},
		{"id": 44, "kind": 0, "attribute_group": 1,
			"ability_inputs": [32, 37, 35, 35, 34, 33], "attribute_inputs": [21, 9, 27, 7, 10, 7]},
		{"id": 88, "kind": 0, "attribute_group": 1,
			"ability_inputs": [32, 37, 35, 35, 34, 33], "attribute_inputs": [21, 9, 27, 7, 10, 7]},
		{"id": 49, "kind": 0, "attribute_group": 3,
			"ability_inputs": [14, 13, 12, 11, 17, 16], "attribute_inputs": [16, 4, 22, 2, 11, 2]},
		{"id": 62, "kind": 0, "attribute_group": 3,
			"ability_inputs": [45, 43, 42, 41, 47, 45], "attribute_inputs": [19, 7, 25, 5, 14, 5]},
		{"id": 86, "kind": 0, "attribute_group": 4,
			"ability_inputs": [55, 54, 53, 53, 52, 57], "attribute_inputs": [21, 9, 25, 7, 10, 11]},
	]})
	provider.events[0] = {"records": [_record(Story.Op.NONE),
		_record(Story.Op.ADD_MONSTER, [49, 66, 0, 64, 0]),
		_record(Story.Op.ADD_MONSTER, [62, 66, 0, 60, 0]),
		_record(Story.Op.ADD_MONSTER, [86, 66, 0, 62, 0]),
		_record(Story.Op.INIT_PARAMETERS, [0, 1, 99, 0, 0]),
		_record(Story.Op.MASTERY_SELECT),
		_record(Story.Op.SET_QUEST, [1, 0, 0, 0, 0])]}
	var story = _story(provider)
	var first := _mastery_effect(story)
	assert_true(story.complete_mastery(int(first.get("id", -1)), 0),
		"一级确认写 preferredMastery 并换到二级候选")
	var second := _mastery_effect(story)
	assert_true(story.complete_mastery(int(second.get("id", -1)), 1),
		"二级确认把选中的那只入包并放行事件")
	assert_eq([story.progress["monsters"].size(), story.progress["book"][Book.BOOK_MONSTERS],
		story.progress["partyOrder"]], [3, [5, 44, 88], [0, 1, 2]],
		"过完新手剧情后背包／图鉴／队伍只剩确认的那三只（临时精灵的图鉴位被 Game_Book_Monster_mKeyPressed:42-69 清零）")
	assert_eq([story.progress["parameter"]["identity"], story.progress["parameter"]["level"],
		story.progress["guildCode"]], [0, 1, 99],
		"同一条剧情里的 Op.INIT_PARAMETERS（Param_stdInit(0, 1, 99)）把角色状态与公会码回到初始")


## 公共演员移动组件按起终点选择斜向行走帧组与镜像方向，不依赖剧情层朝向预写。
func test_common_actor_motion_selects_diagonal_direction() -> void:
	var actor := {"id": 2, "x": 10.0, "y": 5.0, "direction": 0,
		"lastDirection": 0, "action": FieldActorState.Action.IDLE}
	var actors := FieldActors.new()
	add_child_autofree(actors)
	actors.configure(AssetCatalog)
	actors.set_collision_map(_motion_map())
	var view: Dictionary = actors._actor_view(2)
	view["actor"] = actor
	actors.update_position(actor)
	var destination := FieldRuntime._point({"x": 12.0, "y": 4.0})
	assert_true(actors.start_motion(2, 1, actors._actor_foot(actor), destination))
	assert_eq([int(actor["direction"]), int(actor["lastDirection"]), int(actor["action"])],
		[FieldAction.Facing.RIGHT | FieldAction.Facing.UP, FieldAction.Facing.RIGHT,
			FieldAction.Hero.SCRIPT_WALK],
		"向右上走时由公共组件选 RIGHT|UP，主轴 RIGHT")
	var art: Dictionary = FieldActors.field_artwork(actor,
		[{"record_index": 2, "field_sprite_id": 6}])
	assert_eq([int(art.get("action", -1)), int(art.get("direction", -1))], [3, 1],
		"NPC 行走帧组取新的纵向位（向上=3），镜像取新的横向位（右=1）")


func test_dialogue_interrupting_hero_walk_commits_an_integer_tile() -> void:
	var provider := _provider([
		_record(Story.Op.MOVE_ACTOR, [0, 1608, 0, 0, 0]),
		_record(Story.Op.DIALOGUE, [0, 0, 0, 0, 0]),
		_record(Story.Op.PLACE_ACTOR, [0, 0, 1, 0, 0])])
	var story = _story(provider)
	var motion_id: int = story._motions.keys()[0]
	var hero: Dictionary = story._actor(0)
	hero.x = 16.0
	hero.y = 6.99999761581421
	var dialogue_id: int = story._pending.id
	assert_true(story.stable_state().is_empty(), "对话仍在等待时不能交出存档快照")
	assert_true(story.complete_effect(dialogue_id))
	assert_false(story.stable_state().is_empty(), "后续摆位显式中断旧走位后可保存")
	assert_eq([hero.x, hero.y, hero.action],
		[16.0, 6.99999761581421, FieldAction.Hero.IDLE], "转向保留实际位置，不拉回目标格")
	assert_false(story._motions.has(motion_id), "后续摆位显式中断旧移动")
	var snapshot: Dictionary = story.stable_state()
	assert_eq(snapshot.player, {"x": 16, "y": 6})
	assert_true(Story.validate_progress(snapshot, 0), "首个稳定快照必须可存，不等下一次手动跨格")
	story._instructions._op_place_actor([0, 1809, 1, 0, 0])
	assert_eq(story.stable_state().player, {"x": 18, "y": 9}, "显式摆位仍提交目标格")
	story.dispose()


## 原生 `Object_objARRIVE` 只写对象自己的 start/dest 四个字段：一个对象同时只有一个
## 移动目标，后一条 `Op.MOVE_ACTOR` 直接覆盖前一条。两段未完成移动同时存在会把演员
## 拉在原地（`_motions` 永远清不掉，`stable_state()` 一直为空，野外不出触控界面）。
func test_scripted_move_overwrites_the_previous_destination() -> void:
	var provider := FixtureProvider.new()
	provider.events[0] = {"records": [
		_record(0),
		_record(Story.Op.PLACE_ACTOR, [2, 1005, 0, 0, 0]),
		_record(Story.Op.MOVE_ACTOR, [2, 902, 2, 0, 0]),
		_record(Story.Op.MOVE_ACTOR, [2, 1405, 0, 0, 0]),
		_record(Story.Op.WAIT, [8, 0, 0, 0, 0])]}
	var story = _story(provider)
	assert_eq(story._motions.size(), 1, "同一演员只保留一段未完成移动")
	var motion: Dictionary = story._motions.values()[0]
	assert_eq([int(motion.destination.x), int(motion.destination.y)], [14, 5],
		"保留的是后一条记录的终点")
	var field := FieldRuntime.new()
	field.story = story
	var actors := _attach_motion_actors(field, [2])
	var moves: Array[Dictionary] = []
	for effect: Dictionary in story.take_effects():
		if effect.kind in ["move", "move-cancel", "move-camera"]:
			moves.append(effect)
	assert_eq(int(moves[0].camera_mode), Story.CameraMode.PAN_FAST,
		"被同批移动覆盖时保留镜头模式")
	story._effects = moves
	assert_true(field._drain_effects())
	assert_eq(field._camera.actor_id, 2, "旧移动的镜头跟随仍按原顺序生效")
	assert_eq(field._motions.keys(), [int(moves[-1].id)], "表现层只执行最新目标")
	assert_true(story._instructions._op_move_actor([2, 906, 0, 0, 0]))
	assert_true(field._drain_effects())
	var replacement_id: int = story._motions.keys()[0]
	var group: FieldActor = actors._actor_view(2)["group"]
	assert_eq(field._motions.keys(), [replacement_id], "已交付的旧移动也被替换")
	assert_true(group._motion_velocity.x < 0.0 and group._motion_velocity.y > 0.0,
		"新目标在下一次移动前改变演员方向")
	actors.clear()
	field.story = null
	field.free()
	story.dispose()


func _attach_motion_actors(field: FieldRuntime, actor_ids: Array[int]) -> FieldActors:
	var actors := FieldActors.new()
	add_child_autofree(actors)
	actors.configure(AssetCatalog)
	actors.set_collision_map(_motion_map())
	field._actors = actors
	actors.motion_arrived.connect(field._on_actor_motion_arrived)
	actors.motion_position_changed.connect(field._on_actor_motion_position_changed)
	actors.motion_cancelled.connect(field._on_actor_motion_cancelled)
	for actor_id: int in actor_ids:
		var actor: Dictionary = field._actor(actor_id)
		if actor.is_empty():
			continue
		var view: Dictionary = actors._actor_view(actor_id)
		view["actor"] = actor
		actors.update_position(actor)
	return actors


func _motion_map() -> BattleMap:
	var map: BattleMap = BattleMap.new()
	var rows: Array = []
	for y: int in range(128):
		var row: Array = []
		row.resize(128)
		row.fill(0)
		rows.append(row)
	assert_true(map.setup_terrain({"width_tiles": 128, "height_tiles": 128, "cell_flags": rows}))
	add_child_autofree(map)
	return map


func test_story_motion_forwards_optional_speed() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var story = _story(_provider([]))
	story._instructions._op_place_actor([2, 1005, 0, 0, 0])
	var actor: Dictionary = story._actor(2)
	var field := FieldRuntime.new()
	field.story = story
	var actors := _attach_motion_actors(field, [2])
	var start := Vector2(float(actor.x), float(actor.y))
	story._instructions._start_actor_motion(actor, {"x": start.x + 10.0, "y": start.y},
		false, {"speed_pixels_per_second": 40.0})
	var move: Dictionary = {}
	for effect: Dictionary in story.take_effects():
		if effect.get("kind") == "move":
			move = effect
	assert_false(move.is_empty())
	assert_true(field._apply_move_effect(move))
	for _frame in range(15):
		await get_tree().process_frame
	var measured_start := float(actor.x)
	var started := Time.get_ticks_usec()
	for _frame in range(45):
		await get_tree().process_frame
	var elapsed := float(Time.get_ticks_usec() - started) / 1000000.0
	var speed := (float(actor.x) - measured_start) * FieldRuntime.TILE / elapsed
	print("MEASURE story_effect40=%.1f px/s elapsed=%.3f" % [speed, elapsed])
	assert_gt(speed, 25.0)
	assert_lt(speed, 45.0)
	field._cancel_field_motion(int(move.id))
	actors.clear()
	field.story = null
	field.free()
	story.dispose()
	Engine.max_fps = previous_fps


func test_npc_idle_uses_its_configured_speed() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var story = _story(_provider([]))
	story._instructions._op_place_actor([2, 1005, 0, 0, 0])
	var actor: Dictionary = story._actor(2)
	var field := FieldRuntime.new()
	field.story = story
	var actors := _attach_motion_actors(field, [2])
	field._start_npc_idle_motion(actor, {"target": field._point(actor) + Vector2(80, 0)})
	for frame in range(15):
		await get_tree().process_frame
	var start := float(actor.x)
	var started := Time.get_ticks_usec()
	for frame in range(45):
		await get_tree().process_frame
	var elapsed := float(Time.get_ticks_usec() - started) / 1000000.0
	var speed := (float(actor.x) - start) * FieldRuntime.TILE / elapsed
	print("MEASURE npc_idle=%.2f px/s" % speed)
	assert_almost_eq(speed, 20.0, 2.0)
	field._cancel_field_motion(int(field._npc_idle[2].motion_id))
	actors.clear()
	field.story = null
	field.free()
	story.dispose()
	Engine.max_fps = previous_fps


func _free_horizontal_run(terrain: Dictionary) -> Vector2i:
	for y in range(1, int(terrain.height_tiles) - 1):
		var length := 0
		for x in range(int(terrain.width_tiles)):
			if (int(terrain.cell_flags[y][x]) & 7) or \
					(int(terrain.cell_flags[y - 1][x]) & 7) or \
					(int(terrain.cell_flags[y + 1][x]) & 7):
				length = 0
			else:
				length += 1
			if length >= 12:
				return Vector2i(x - length + 1, y)
	return Vector2i(-1, -1)


func _measure_manual_speed(tile: Vector2i, running: bool) -> float:
	var field := _actor_timing_scene(9999, 17, tile)
	field._running = running
	field._push_walk_direction(Vector2i.RIGHT)
	for frame in range(15):
		await _advance_scene_tick(field)
	var hero := field.story._actor(0)
	var start := float(hero.x)
	var started := Time.get_ticks_usec()
	for frame in range(45):
		await _advance_scene_tick(field)
	var elapsed := float(Time.get_ticks_usec() - started) / 1000000.0
	var speed := (float(hero.x) - start) * FieldRuntime.TILE / elapsed
	field._release_walk_direction(Vector2i.RIGHT)
	field.queue_free()
	await get_tree().process_frame
	return speed


func test_manual_walk_and_run_use_scene_speeds() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map: Dictionary = resources.load_map(17)
	var tile := _free_horizontal_run(map.terrain)
	assert_ne(tile, Vector2i(-1, -1))
	if tile == Vector2i(-1, -1):
		Engine.max_fps = previous_fps
		return
	var walk: float = await _measure_manual_speed(tile, false)
	var run: float = await _measure_manual_speed(tile, true)
	print("MEASURE map17 manual_walk=%.2f manual_run=%.2f px/s" % [walk, run])
	assert_almost_eq(walk, 120.0, 5.0)
	assert_almost_eq(run, 160.0, 5.0)
	Engine.max_fps = previous_fps


func test_interaction_preserves_scripted_npc_pose_and_direction() -> void:
	var field := _actor_timing_scene(9999, 148, Vector2i(8, 9))
	var hero := field.story._actor(0)
	var npc := field.story._actor(46)
	hero.lastDirection = FieldAction.Facing.RIGHT
	npc.action = 104
	npc.direction = FieldAction.Facing.UP | FieldAction.Facing.RIGHT
	npc.lastDirection = FieldAction.Facing.UP
	npc.animationEndMode = Story.AnimationEndMode.HOLD_LAST_FRAME
	var pose := npc.duplicate(true)
	for _interaction in range(3):
		assert_true(field.interact_npc())
		assert_true(field.dialogue.get("ordinary", false))
		field.dialogue = {}
	assert_eq(npc.action, pose.action, "特殊姿态不能因交互变成站立")
	assert_eq(npc.direction, pose.direction, "特殊姿态不能强制转向玩家")
	assert_eq(npc.get("animationEndMode"), pose.animationEndMode, "保留剧情动作的结束方式")
	npc.action = FieldActorState.Action.IDLE
	field._prepare_npc_interaction(npc, hero)
	assert_eq(npc.lastDirection, FieldAction.Facing.LEFT, "剧情回待机后恢复普通交互朝向")
	field.queue_free()
	await get_tree().process_frame


func test_interaction_stops_wandering_npc_and_faces_hero() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var field := _actor_timing_scene(9999, 148, Vector2i(8, 9))
	var hero := field.story._actor(0)
	var npc := field.story._actor(46)
	assert_false(npc.is_empty())
	if npc.is_empty():
		field.queue_free()
		Engine.max_fps = previous_fps
		return
	hero.lastDirection = FieldAction.Facing.RIGHT
	field._sync_npc_home()
	field._start_npc_idle_motion(npc, {"target": field._point(npc) + Vector2(80, 0)})
	for frame in range(5):
		await _advance_scene_tick(field)
	assert_true(field._npc_idle[46].has("motion_id"))
	assert_true(field.interact_npc())
	assert_false(field.dialogue.is_empty(), "交互应进入普通对话")
	assert_false(field._npc_idle[46].has("motion_id"))
	assert_eq(npc.action, FieldActorState.Action.IDLE)
	assert_eq(npc.lastDirection, FieldActorState.Facing.LEFT)
	var stopped := Vector2(float(npc.x), float(npc.y))
	for frame in range(6):
		await _advance_scene_tick(field)
	assert_eq(Vector2(float(npc.x), float(npc.y)), stopped, "对话期间 NPC 应保持静止")
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_interaction_allows_scripted_npc_motion_to_take_over() -> void:
	var field := _actor_timing_scene(9999, 148, Vector2i(8, 9))
	var hero := field.story._actor(0)
	var npc := field.story._actor(46)
	hero.lastDirection = FieldAction.Facing.RIGHT
	field._sync_npc_home()
	field._start_npc_idle_motion(npc, {"target": field._point(npc) + Vector2(80, 0)})
	var wandering_id := int(field._npc_idle[46].motion_id)
	var provider := FixtureProvider.new()
	provider.events[9999] = {"records": [
		_record(4, [46, 0, 0, 0, 0]),
		_record(Story.Op.MOVE_ACTOR, [46, 1309, 0, 0, 0]),
		_record(Story.Op.WAIT, [8, 0, 0, 0, 0])]}
	field.story._provider = provider
	field.story._step_index_idle = false
	assert_true(field.interact_npc())
	assert_false(field._motions.has(wandering_id))
	assert_true(_actor_has_story_motion(field, 46), "剧情应能接管 NPC 移动")
	assert_eq(npc.action, FieldActorState.Action.SCRIPT_WALK)
	field.queue_free()
	await get_tree().process_frame


func test_gamepad_stick_updates_continuously_at_60_fps() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map: Dictionary = resources.load_map(17)
	var tile := _free_horizontal_run(map.terrain)
	assert_ne(tile, Vector2i(-1, -1))
	if tile == Vector2i(-1, -1):
		Engine.max_fps = previous_fps
		return
	var field := _actor_timing_scene(9999, 17, tile)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var hero := field.story._actor(0)
	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = 0.6
	field.handle_stick(stick)
	for frame in range(5):
		await _advance_scene_tick(field)
	var stable_deltas: Array[float] = []
	var stable_x := actor.position.x
	for frame in range(12):
		await _advance_scene_tick(field)
		stable_deltas.append(actor.position.x - stable_x)
		stable_x = actor.position.x
	var deltas: Array[float] = []
	var model_deltas: Array[float] = []
	var previous_x := actor.position.x
	var previous_model_x := float(hero.x) * FieldRuntime.TILE
	stick.axis = JOY_AXIS_LEFT_Y
	for frame in range(24):
		stick.axis_value = 0.02
		if frame % 2 == 0:
			stick.axis_value = 0.04
		field.handle_stick(stick)
		await _advance_scene_tick(field)
		deltas.append(actor.position.x - previous_x)
		model_deltas.append(float(hero.x) * FieldRuntime.TILE - previous_model_x)
		previous_x = actor.position.x
		previous_model_x = float(hero.x) * FieldRuntime.TILE
	assert_gt(stable_deltas.min(), 0.5, "稳定摇杆输入不应出现停顿")
	assert_lt(stable_deltas.max(), 4.0, "稳定摇杆输入不应跳帧")
	assert_gt(deltas.min(), 0.5, "摇杆连续移动不应出现停顿")
	assert_lt(deltas.max(), 4.0, "摇杆连续移动不应跳帧")
	assert_gt(model_deltas.min(), 0.5, "角色位置更新不应出现停顿")
	assert_lt(model_deltas.max(), 4.0, "角色位置更新不应跳帧")
	assert_almost_eq((actor.position.x - stable_x) / deltas.size(), 2.0, 0.2,
		"60 FPS 下走路速度应保持约 120 像素每秒")
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_gamepad_stick_changes_direction_and_releases_in_field() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map: Dictionary = resources.load_map(17)
	var tile := _free_horizontal_run(map.terrain)
	assert_ne(tile, Vector2i(-1, -1))
	if tile == Vector2i(-1, -1):
		Engine.max_fps = previous_fps
		return
	var field := _actor_timing_scene(9999, 17, tile)
	var hero := field.story._actor(0)
	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = 0.6
	assert_true(field.handle_stick(stick))
	for frame in range(10):
		await _advance_scene_tick(field)
	var first_x := float(hero.x)
	assert_gt(first_x, float(tile.x))
	stick.axis_value = 1.0
	assert_true(field.handle_stick(stick))
	assert_eq(hero.action, FieldAction.Hero.RUN)
	stick.axis = JOY_AXIS_LEFT_Y
	stick.axis_value = 0.5
	assert_true(field.handle_stick(stick))
	assert_eq(field._walk_direction, Vector2i.RIGHT, "横轴幅度更大时斜推仍向右")
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = 0.0
	assert_true(field.handle_stick(stick))
	assert_eq(field._walk_direction, Vector2i.DOWN, "横轴回中后应沿仍按住的纵轴移动")
	for frame in range(10):
		await _advance_scene_tick(field)
	assert_gt(float(hero.y), float(tile.y))
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = 0.0
	field.handle_stick(stick)
	stick.axis = JOY_AXIS_LEFT_Y
	field.handle_stick(stick)
	assert_eq(hero.action, FieldAction.Hero.IDLE)
	assert_eq(field._manual_motion_id, -1)
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_DPAD_RIGHT
	button.pressed = true
	assert_true(field.handle_key(button))
	assert_eq(hero.action, FieldAction.Hero.WALK)
	button.pressed = false
	assert_true(field.handle_key(button))
	assert_eq(hero.action, FieldAction.Hero.IDLE)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_LEFT
	key.pressed = true
	assert_true(field.handle_key(key))
	assert_eq(hero.action, FieldAction.Hero.WALK)
	key.pressed = false
	field.handle_key(key)
	assert_eq(hero.action, FieldAction.Hero.IDLE)
	field._push_walk_direction(Vector2i.RIGHT)
	assert_eq(hero.action, FieldAction.Hero.WALK)
	field._release_walk_direction(Vector2i.RIGHT)
	assert_eq(hero.action, FieldAction.Hero.IDLE)
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_airship_reachable_corner_keeps_blocked_animation() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var field := _actor_timing_scene(9999, 148, Vector2i(7, 12))
	var entry := FieldInputEntry.new()
	for node_name: String in ["Title", "Background", "PrimeView"]:
		var node := Node2D.new()
		node.name = node_name
		entry.add_child(node)
	add_entry_overlay_fixture(entry)
	add_child_autofree(entry)
	entry._field = field
	var actor: FieldActor = field._actors._actors[0]["group"]
	_corner_key(KEY_UP, true)
	for frame in range(40):
		await _advance_scene_tick(field)
		if actor.position.y <= 184.0:
			break
	_corner_key(KEY_UP, false)
	_corner_key(KEY_RIGHT, true)
	for frame in range(160):
		await _advance_scene_tick(field)
		if actor.position.x >= 310.0:
			break
	_corner_key(KEY_RIGHT, false)
	_corner_key(KEY_DOWN, true)
	for frame in range(60):
		await _advance_scene_tick(field)
		if actor.position.y >= 215.0:
			break
	_corner_key(KEY_DOWN, false)
	assert_gte(actor.position.x, 310.0, "应从入口走到飞艇最右侧")
	assert_gte(actor.position.y, 215.0, "应从入口走到右下角")
	for direction in [KEY_RIGHT, KEY_DOWN, KEY_RIGHT]:
		_corner_key(direction, true)
		var start := actor.position
		var frames := []
		for frame in range(120):
			await _advance_scene_tick(field)
			var pose: int = field._actors.snapshot()[0].body.frame
			if frame >= 15 and not frames.has(pose):
				frames.append(pose)
		assert_gt(frames.size(), 1, "顶住边界时走路动画应继续")
		assert_lt(actor.position.distance_to(start), 4.0, "顶边不应穿过障碍")
		assert_true(actor.manual_pushing_terrain())
		assert_eq(int(field.story._actor(0).action), FieldActorState.Action.WALK)
		_corner_key(direction, false)
		assert_eq(int(field.story._actor(0).action), FieldActorState.Action.IDLE)
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func _corner_key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	get_tree().root.push_input(event, true)


func test_airship_diagonal_stick_keeps_animating_when_blocked() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var field := _actor_timing_scene(9999, 148, Vector2i(15, 12))
	var actor: FieldActor = field._actors._actors[0]["group"]
	var side: Dictionary = actor._integer_side_step(Vector2i.LEFT)
	assert_eq(side.get("direction"), Vector2i.UP, "飞艇入口的可达侧路应向上")
	assert_eq(int(side.get("distance", 0)), 16, "入口须位于 1–31 像素的搜索范围内")
	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = -0.6
	field.handle_stick(stick)
	stick.axis = JOY_AXIS_LEFT_Y
	stick.axis_value = 0.6
	field.handle_stick(stick)
	for frame: int in range(30):
		await _advance_scene_tick(field)
		if actor._manual_detouring:
			break
	assert_true(actor._manual_detouring, "斜向遇阻后应进入侧向绕障")
	var released_at := actor.position
	stick.axis_value = 0.0
	field.handle_stick(stick)
	var frames: Array[int] = []
	var saw_detour: bool = false
	for frame: int in range(60):
		await _advance_scene_tick(field)
		saw_detour = saw_detour or actor._manual_detouring
		var pose: int = field._actors.snapshot()[0].body.frame
		if not frames.has(pose):
			frames.append(pose)
	assert_true(saw_detour, "松开纵轴后应继续侧向绕障")
	assert_gt(frames.size(), 1, "受阻绕障时走路动画应继续")
	assert_lt(actor.position.x, released_at.x - 8.0, "摇杆回到单轴时应绕障恢复左移")
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_airship_corner_simultaneous_directions() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	await _check_airship_corner(KEY_LEFT, KEY_DOWN)
	await _check_airship_corner(KEY_DOWN, KEY_LEFT)
	Engine.max_fps = previous_fps


func _check_airship_corner(first: Key, second: Key) -> void:
	var field := _actor_timing_scene(9999, 148, Vector2i(17, 13))
	var entry := FieldInputEntry.new()
	for node_name: String in ["Title", "Background", "PrimeView"]:
		var node := Node2D.new()
		node.name = node_name
		entry.add_child(node)
	add_entry_overlay_fixture(entry)
	add_child_autofree(entry)
	entry._field = field
	var actor: FieldActor = field._actors._actors[0]["group"]
	var start := actor.position
	var key := InputEventKey.new()
	key.physical_keycode = first
	key.pressed = true
	get_tree().root.push_input(key, true)
	key = InputEventKey.new()
	key.physical_keycode = second
	key.pressed = true
	get_tree().root.push_input(key, true)
	var frames := []
	for frame in range(80):
		await _advance_scene_tick(field)
		var pose: int = field._actors.snapshot()[0].body.frame
		if not frames.has(pose):
			frames.append(pose)
	assert_gt(frames.size(), 1, "按住两个方向时走路动画应持续播放")
	assert_eq(int(field.story._actor(0).action), FieldActorState.Action.WALK)
	if second == KEY_DOWN:
		assert_true(actor.manual_pushing_terrain(), "后按下方向应被甲板边缘阻挡")
	else:
		assert_gt(actor.position.distance_to(start), 16.0, "后按左方向应绕过障碍继续移动")
	var released_at := actor.position
	key.pressed = false
	get_tree().root.push_input(key, true)
	for frame in range(40):
		await _advance_scene_tick(field)
	if second == KEY_DOWN:
		assert_gt(actor.position.distance_to(released_at), 8.0, "松开下键应恢复仍按住的左键")
	key.physical_keycode = first
	get_tree().root.push_input(key, true)
	assert_eq(int(field.story._actor(0).action), FieldActorState.Action.IDLE)
	entry._field = null
	entry.queue_free()
	field.queue_free()
	await get_tree().process_frame


func test_airship_detour_displays_actual_sideways_direction() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	await _check_airship_detour(false)
	await _check_airship_detour(true)
	Engine.max_fps = previous_fps


func _check_airship_detour(gamepad: bool) -> void:
	var field := _actor_timing_scene(9999, 148, Vector2i(15, 12))
	var hero := field.story._actor(0)
	var actor: FieldActor = field._actors._actors[0]["group"]
	var key := InputEventKey.new()
	key.physical_keycode = KEY_LEFT
	key.pressed = true
	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = -0.6
	if gamepad:
		field.handle_stick(stick)
	else:
		field.handle_key(key)
	var detoured := false
	for frame in range(90):
		await _advance_scene_tick(field)
		if actor._manual_detouring:
			detoured = true
			break
	assert_true(detoured, "飞艇真实地形应触发侧移")
	assert_eq(int(field._actors.snapshot()[0].body.action), 4, "侧移朝上应显示朝上走路")
	assert_eq(int(hero.lastDirection), FieldActorState.Facing.LEFT, "侧移不改变请求朝向")
	for frame in range(90):
		await _advance_scene_tick(field)
		if not actor._manual_detouring:
			break
	assert_false(actor._manual_detouring)
	assert_eq(int(field._actors.snapshot()[0].body.action), 5, "恢复左移后应显示侧向走路")
	var x := actor.position.x
	if gamepad:
		stick.axis_value = 0.0
		field.handle_stick(stick)
		stick.axis_value = -0.6
		field.handle_stick(stick)
	else:
		key.pressed = false
		field.handle_key(key)
		key.pressed = true
		field.handle_key(key)
	for frame in range(6):
		await _advance_scene_tick(field)
	assert_lt(actor.position.x, x, "松开重按后应继续移动")
	field.queue_free()
	await get_tree().process_frame


func test_manual_speed_recovers_after_slow_story_motion() -> void:
	var previous_fps := Engine.max_fps
	Engine.max_fps = 60
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map: Dictionary = resources.load_map(17)
	var tile := _free_horizontal_run(map.terrain)
	assert_ne(tile, Vector2i(-1, -1))
	if tile == Vector2i(-1, -1):
		Engine.max_fps = previous_fps
		return
	var field := _actor_timing_scene(9999, 17, tile)
	var hero := field.story._actor(0)
	var destination := {"x": float(hero.x) + 2.0, "y": float(hero.y)}
	field.story._instructions._start_actor_motion(hero, destination, false,
		{"speed_pixels_per_second": 20.0})
	assert_true(field._drain_effects())
	var arrived := false
	for frame in range(150):
		await _advance_scene_tick(field)
		if field._hero_motion_id == -1:
			arrived = true
			break
	assert_true(arrived)
	assert_almost_eq(float(hero.x), float(destination.x), 0.001)
	field._push_walk_direction(Vector2i.RIGHT)
	for frame in range(15):
		await _advance_scene_tick(field)
	var start := float(hero.x)
	var started := Time.get_ticks_usec()
	for frame in range(45):
		await _advance_scene_tick(field)
	var elapsed := float(Time.get_ticks_usec() - started) / 1000000.0
	var speed := (float(hero.x) - start) * FieldRuntime.TILE / elapsed
	print("MEASURE post_story_manual_walk=%.2f px/s" % speed)
	assert_almost_eq(speed, 120.0, 5.0)
	field._release_walk_direction(Vector2i.RIGHT)
	field.queue_free()
	await get_tree().process_frame
	Engine.max_fps = previous_fps


func test_clear_and_reload_cancel_removed_actor_motions() -> void:
	var provider: FixtureProvider = _provider([])
	provider.maps[0].info.npcs = [{"resource_id": 2, "tile_x": 10, "tile_y": 5}]
	var story: Story = _story(provider)
	story.take_effects()
	story._instructions._op_move_actor([0, 205, 0, 0, 0])
	story._instructions._op_move_actor([2, 1205, 0, 0, 0])
	var hero_id: int = -1
	var npc_id: int = -1
	for motion_id: int in story._motions:
		if int(story._motions[motion_id].actor.id) == 0:
			hero_id = motion_id
		else:
			npc_id = motion_id
	assert_true(story._instructions._op_clear_actors([]))
	assert_true(story._motions.has(hero_id), "清场保留主角的移动")
	assert_false(story._motions.has(npc_id), "清场取消尚未投递的 NPC 移动")
	assert_false(story.take_effects().any(
		func(effect: Dictionary) -> bool: return effect.kind == "move" and effect.id == npc_id))
	assert_true(story._instructions._op_reload_map([]))
	story.take_effects()
	story._instructions._op_move_actor([2, 1205, 0, 0, 0])
	var moving_npc_id: int = -1
	for motion_id: int in story._motions:
		if int(story._motions[motion_id].actor.id) == 2:
			moving_npc_id = motion_id
	var field: FieldRuntime = FieldRuntime.new()
	field.story = story
	var actors: FieldActors = _attach_motion_actors(field, [2])
	for effect: Dictionary in story.take_effects():
		if effect.kind == "move":
			assert_true(field._apply_move_effect(effect))
	assert_true(story._instructions._op_reload_map([]))
	assert_true(story._motions.has(hero_id), "重建 NPC 不影响主角移动")
	assert_false(story._motions.has(moving_npc_id), "重建前取消已投递的旧 NPC 移动")
	var effects: Array = story.take_effects()
	assert_true(effects.any(
		func(effect: Dictionary) -> bool:
			return effect.kind == "move-cancel" and effect.motion_id == moving_npc_id))
	for effect: Dictionary in effects:
		if effect.kind == "move-cancel":
			field._cancel_field_motion(int(effect.motion_id))
	assert_true(field._motions.is_empty(), "表现层也停止已销毁演员的移动")
	assert_false(story.complete_effect(moving_npc_id), "旧回调不能修改重建后的演员")
	actors.clear()
	field.story = null
	field.free()
	story.dispose()


func test_scripted_reposition_does_not_commit_cancelled_motion() -> void:
	var story: Story = _story(_provider([]))
	story.take_effects()
	story._instructions._op_place_actor([2, 1005, 0, 0, 0])
	story.take_effects()
	story._instructions._op_move_actor([2, 1205, 0, 0, 0])
	var effect: Dictionary = story.take_effects().filter(
		func(entry: Dictionary) -> bool: return entry.kind == "move")[0]
	var field: FieldRuntime = FieldRuntime.new()
	field.story = story
	var actors: FieldActors = _attach_motion_actors(field, [2])
	assert_true(field._apply_move_effect(effect))
	var group: FieldActor = actors._actor_view(2)["group"]
	group.position += Vector2(2, 0)
	assert_true(story._instructions._op_place_actor([2, 2005, 0, 0, 0]))
	var moving_position: Vector2 = group.position
	for redraw: int in range(3):
		actors.sync([story._actor(2)], [{"record_index": 2, "field_sprite_id": 6}])
	assert_eq(group.active_motion_id(), int(effect.id), "刷新不能偷跑取消事件")
	assert_eq(group.position, moving_position)
	for request: Dictionary in story.take_effects():
		if request.kind == "move-cancel":
			field._cancel_field_motion(int(request.motion_id), false)
	actors.update_position(story._actor(2))
	assert_eq(group.position, Vector2(328, 88))
	assert_true(field._motions.is_empty())
	assert_eq(float(story._actor(2).x), 20.0, "摆位不能被旧移动的最终坐标覆盖")
	actors.clear()
	field.story = null
	field.free()
	story.dispose()


func test_removing_actor_cancels_only_its_movement() -> void:
	var story = _story(_provider([
		_record(Story.Op.PLACE_ACTOR, [2, 1005, 0, 0, 0]),
		_record(Story.Op.PLACE_ACTOR, [3, 1105, 0, 0, 0]),
		_record(Story.Op.MOVE_ACTOR, [2, 1205, 0, 0, 0]),
		_record(Story.Op.MOVE_ACTOR, [3, 1305, 0, 0, 0]),
		_record(Story.Op.REMOVE_ACTOR, [2, 0, 0, 0, 0])]))
	assert_eq(story._motions.size(), 1)
	assert_eq(int(story._motions.values()[0].actor.id), 3, "其他演员的移动不能被取消")
	var field := FieldRuntime.new()
	field.story = story
	var actors := _attach_motion_actors(field, [3])
	var moves: Array[Dictionary] = []
	for effect: Dictionary in story.take_effects():
		if effect.kind in ["move", "move-cancel", "move-camera"]:
			moves.append(effect)
	story._effects = moves
	assert_true(field._drain_effects())
	assert_eq(field._motions.keys(), story._motions.keys(), "只保留其他演员的移动")
	assert_true(story.remove_actor(3))
	for effect: Dictionary in story.take_effects():
		if effect.kind == "move-cancel":
			field._cancel_field_motion(int(effect.motion_id))
	actors.remove(3)
	assert_true(field._motions.is_empty())
	story._instructions._op_place_actor([3, 1105, 0, 0, 0])
	var rebuilt_view: Dictionary = actors._actor_view(3)
	rebuilt_view["actor"] = field._actor(3)
	actors.update_position(field._actor(3))
	assert_true(field._motions.is_empty())
	actors.clear()
	field.story = null
	field.free()
	story.dispose()


func test_active_movement_with_missing_actor_reports_error() -> void:
	var story = _story(_provider([]))
	var field := FieldRuntime.new()
	field.story = story
	story._motions[123] = {"actor": {"id": 99}}
	assert_false(field._apply_move_effect({"id": 123, "actor": {"id": 99}, "follow": false}))
	assert_push_error("移动角色不存在")
	assert_true(story._motions.has(123))
	assert_false(field._apply_move_effect({"id": 124, "actor": {"id": 99}, "follow": false}))
	assert_push_error("移动角色不存在")
	field.story = null
	field.free()
	story.dispose()


func test_event_chain_end_cancels_delivered_and_queued_movement() -> void:
	var story = _story(_provider([]))
	var field := FieldRuntime.new()
	field.story = story
	story._instructions._op_place_actor([2, 1005, 0, 0, 0])
	story._instructions._op_move_actor([2, 1205, 0, 0, 0])
	var actors := _attach_motion_actors(field, [2])
	story._effects = story._effects.filter(func(effect: Dictionary) -> bool:
		return effect.kind in ["move", "move-cancel", "move-camera"])
	assert_true(field._drain_effects())
	story._instructions._op_place_actor([3, 1105, 0, 0, 0])
	actors._actor_view(3)
	actors.update_position(field._actor(3))
	story._instructions._op_move_actor([3, 1305, 0, 0, 0])
	story._events._end_chain(999)
	story._effects = story._effects.filter(func(effect: Dictionary) -> bool:
		return effect.kind in ["move", "move-cancel", "move-camera"])
	assert_true(field._drain_effects())
	assert_true(story._motions.is_empty())
	assert_true(field._motions.is_empty(), "事件链结束须撤销已交付和待交付的移动")
	actors.clear()
	field.story = null
	field.free()
	story.dispose()


func _actor_timing_scene(event_id: int, map_id: int, tile: Vector2i) -> FieldRuntime:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var store := StorySlot.new()
	store.progress = Story.initial_progress(0, 2)
	Story.place_hero(store.progress, map_id, tile)
	store.progress.eventId = event_id
	store.progress.monsters = [{"species": 49, "level": 10,
		"nativeArguments": [49, 10, 0, -1, 0], "nickname": 0, "experience": 0,
		"hp": 100, "sp": 100}]
	store.progress.partyOrder = [0]
	var scene: PackedScene = load("res://game/field/runtime/field_runtime/field_runtime.tscn")
	var field: FieldRuntime = scene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(store, 0, resources, AssetCatalog))
	field.story._battle_returned = true
	field.story.pump()
	assert_true(field._drain_effects())
	return field


func _actor_timing_dialogue(field: FieldRuntime, cursor: int) -> bool:
	for frame in range(1200):
		if int(field.story.progress.cursor) == cursor and not field.dialogue.is_empty():
			return true
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		await _advance_scene_tick(field)
	fail_test("原事件未在有界帧数内到达对白 #%d；当前 #%d" %
		[cursor, int(field.story.progress.cursor)])
	return false


func _advance_scene_tick(field: FieldRuntime) -> void:
	field.advance(get_process_delta_time())
	await get_tree().process_frame


func _actor_timing_close_dialogue(field: FieldRuntime, cursor: int) -> void:
	for page in range(64):
		if int(field.story.progress.cursor) != cursor:
			return
		field.confirm_dialogue()
	fail_test("原对白 #%d 未在有界确认次数内结束" % cursor)


func _actor_has_story_motion(field: FieldRuntime, actor_id: int) -> bool:
	for motion: Dictionary in field.story._motions.values():
		var actor: Dictionary = motion.get("actor", {})
		if int(actor.get("id", -1)) == actor_id:
			return true
	return false


## 二进制对照：evt0049/map51，#53/54/55 与 #56/57/58 是两段移动→等3帧→删除。
## #59 则直接删除19，没有「移到主角」指令。移动动画与事件等待并行推进。
func test_nonblocking_actor_motions_run_concurrently_with_script_waits() -> void:
	var field := _actor_timing_scene(49, 51, Vector2i(37, 16))
	var reached_dialogue: bool = await _actor_timing_dialogue(field, 52)
	if not reached_dialogue:
		return
	var first: Dictionary = field.story._actor(3)
	var second: Dictionary = field.story._actor(8)
	var direct: Dictionary = field.story._actor(19)
	var first_start := Vector2(first.x, first.y)
	var second_start := Vector2(second.x, second.y)
	var direct_start := Vector2(direct.x, direct.y)
	_actor_timing_close_dialogue(field, 52)
	for frame in range(60):
		await _advance_scene_tick(field)
		if field.story._actor(3).is_empty() and field.story._actor(8).is_empty():
			break
	assert_true(Vector2(first.x, first.y) != first_start)
	assert_true(float(second.x) < second_start.x,
		"场景等待与第二段移动并行，删除前必须实际推进")
	assert_true(field.story._actor(3).is_empty() and field.story._actor(8).is_empty()
		and field.story._actor(19).is_empty(), "只按原脚本删除，不给直接删除补移动")
	assert_eq(Vector2(direct.x, direct.y), direct_start, "明确直接删除不添加走向主角")


## 移动与后续等待并行，删除由等待完成而非额外到达门触发。
func test_map17_bella_exit_motion_waits_before_removal() -> void:
	var field := _actor_timing_scene(21, 17, Vector2i(1, 29))
	var reached_dialogue: bool = await _actor_timing_dialogue(field, 25)
	if not reached_dialogue:
		return
	var bella: Dictionary = field.story._actor(3)
	var start_x := float(bella.x)
	assert_almost_eq(start_x, 8.0, 0.001, "退场移动从原站位开始")
	_actor_timing_close_dialogue(field, 25)
	assert_eq(field.story._pending.get("kind", ""), "timeline")
	assert_eq(int(field.story.progress.cursor), 27, "移动后立即进入原有等待记录")
	assert_false(bella.is_empty(), "移动到达前演员仍在对象池中")
	assert_true(float(bella.x) <= start_x and float(bella.x) >= 7.0,
		"演员从原起点连续进入目标，而不是瞬移到终点")
	var moved := false
	for frame in range(60):
		await _advance_scene_tick(field)
		if not field.story._actor(3).is_empty() and float(bella.x) < 8.0:
			moved = true
		if field.story._actor(3).is_empty():
			break
	assert_true(moved, "通用演员场景动画从起点推进到终点")
	assert_true(field.story._actor(3).is_empty(), "等待结束后执行原删除记录")
	assert_true(field.story.trace.has("evt21#28:%d" % Story.Op.REMOVE_ACTOR))


## evt0001/map42 的首记录是区域(2,18)-(5,19)；事件轮先检查区域，再推进当轮行走。
func test_walk_trigger_checks_before_object_update() -> void:
	var field := _actor_timing_scene(1, 42, Vector2i(3, 17))
	assert_eq(int(field.story.progress.cursor), 0)
	field._push_walk_direction(Vector2i.DOWN)
	var entered_region := false
	for _frame in range(60):
		await _advance_scene_tick(field)
		if float(field.story._actor(0).y) + 0.5 >= 18.0:
			entered_region = true
			break
	assert_true(entered_region, "主角脚点应通过共享移动进入真实地图触发区域")
	assert_eq(int(field.story.progress.cursor), 0,
		"进入触发区域后，条件要等下一事件轮次检查")
	await _advance_scene_tick(field)
	assert_true(int(field.story.progress.cursor) > 0, "真实地图触发条件在下一事件轮次成立")
	assert_true(not field.story._pending.is_empty())


func test_event21_placement_is_immediate_and_preserves_next_wait() -> void:
	var field := _actor_timing_scene(21, 17, Vector2i(1, 29))
	var placement_reached: bool = false
	for _frame: int in range(240):
		await _advance_scene_tick(field)
		if int(field.story.progress.cursor) == 15:
			placement_reached = true
			break
	assert_true(placement_reached, "直接摆位后必须进入独立等待")
	if not placement_reached:
		return
	var bella: Dictionary = field.story._actor(3)
	assert_false(bella.is_empty())
	if bella.is_empty():
		return
	assert_eq(Vector2(float(bella.x), float(bella.y)), Vector2(8, 29),
		"演员直接放置到记录指定的位置")
	assert_false(_actor_has_story_motion(field, 3), "摆位不能变成移动")
	assert_eq(field.story._pending.get("kind", ""), "timeline")
	assert_true(field.story.trace.has("evt21#14:%d" % Story.Op.PLACE_ACTOR))


## `Evt_stdPROC` case 0xA（`:264-274`）与 `Object_procNEXT`：`p[2]` 原样写进
## `animation_end_mode`，2 = 停末帧（播一次就停在末帧，不重播）；下一条 opcode 10 把
## `p[1] + 100` 换回 100（= 待机动作）才离开那一帧。记录本身只推进一次步号。
## 依据见 `wiki\field\field-animation-wait.md` 第 2、3 节。
func test_actor_animation_plays_once() -> void:
	var provider := FixtureProvider.new()
	provider.events[0] = {"records": [
		_record(0),
		_record(Story.Op.PLACE_ACTOR, [6, 1212, 0, 0, 0]),
		_record(Story.Op.ACTOR_ANIMATION,
			[6, 14, Story.AnimationEndMode.HOLD_LAST_FRAME, 0, 0]),
		_record(Story.Op.WAIT, [6, 0, 0, 0, 0]),
		_record(Story.Op.ACTOR_ANIMATION, [6, 0, Story.AnimationEndMode.RESTART, 0, 0]),
		_record(21, [4, 0, 0, 0, 0])]}
	provider.events[1] = {"records": [_record(Story.Trigger.MAP, [99, 0, 0, 0, 0])]}
	var story = _story(provider)
	var clown: Dictionary = story._actor(6)
	assert_eq([int(clown.get("action", -1)), int(clown.get("animationEndMode", -1)),
		int(story.progress["cursor"])],
		[Story.SCRIPTED_ANIMATION_FIRST + 14, Story.AnimationEndMode.HOLD_LAST_FRAME, 3],
		"一次性偷袭动作只设一次、按停末帧档写进对象，步号只推进到等待记录")
	_complete_scene_timeline(story)
	clown = story._actor(6)
	assert_eq([int(clown["action"]), int(clown["animationEndMode"]), int(story.progress["quest"])],
		[Story.SCRIPTED_ANIMATION_FIRST, Story.AnimationEndMode.RESTART, 4],
		"等待结束后回到待机动作，后续记录只推进到任务号 4")
	assert_eq(story.trace.count("evt0#2:10"), 1,
		"同一条动作记录只执行一次（不会反复播放）")


## `events.tres` 事件 33 的小丑偷袭（33#35 `10 [6, 14, 0]`）：mode 0 在原生是重播档，
## 只被 33#37 的放置记录 `7 [6, 0, 1]` 写回待机截断（中间 33#36 只等 3 帧），所以这一段
## 只播一次。用户口径：事件 33 的小丑只应该播放一次。
func test_event33_clown_ambush_plays_once() -> void:
	var provider := FixtureProvider.new()
	# 原样抄 `game\assets\events.tres` 事件 33 的第 34–38 条记录（0 基）。
	provider.events[0] = {"records": [
		_record(0),
		_record(Story.Op.PLACE_ACTOR, [6, 1608, 1, 0, 0]),
		_record(Story.Op.ACTOR_ANIMATION,
			[6, 14, Story.AnimationEndMode.CALLBACK_OR_RESTART, 0, 0]),
		_record(Story.Op.WAIT, [3, 0, 0, 0, 0]),
		_record(Story.Op.PLACE_ACTOR, [6, 0, 1, 0, 0]),
		_record(21, [4, 0, 0, 0, 0])]}
	provider.events[1] = {"records": [_record(Story.Trigger.MAP, [99, 0, 0, 0, 0])]}
	var story = _story(provider)
	var clown: Dictionary = story._actor(6)
	assert_eq([int(clown.get("action", -1)), int(clown.get("animationEndMode", -1)),
		int(story.progress["cursor"])],
		[Story.SCRIPTED_ANIMATION_FIRST + 14, Story.AnimationEndMode.CALLBACK_OR_RESTART, 3],
		"33#35 的偷袭按重播档写入对象，随后停在 3 帧的等待记录")
	_complete_scene_timeline(story)
	clown = story._actor(6)
	assert_eq([int(clown.get("action", -1)), clown.has("animationEndMode"),
		int(story.progress["quest"])],
		[FieldAction.Hero.IDLE, false, 4],
		"33#37 的放置记录在 3 帧后把动作写回待机")
	assert_eq(story.trace.count("evt0#2:10"), 1, "偷袭动作记录只执行一次")
	story.pump()
	assert_eq([int(story._actor(6).get("action", -1)), story.trace.count("evt0#2:10")],
		[FieldAction.Hero.IDLE, 1], "后续推进不会再回到偷袭动作（小丑只播一次）")


func test_screen_effect_playback() -> void:
	var story = _story(_provider([
		_record(Story.Op.SCREEN_EFFECT, [Story.ScreenEffect.FLASH, 0, 0, 0, 0]),
		_record(Story.Op.SCREEN_EFFECT, [Story.ScreenEffect.DIALOGUE_BACKDROP, 0, 1, 0, 0]),
		_record(Story.Op.SCREEN_EFFECT, [Story.ScreenEffect.DIALOGUE_BACKDROP, 0, 0, 0, 0]),
		_record(21, [5, 0, 0, 0, 0])]))
	var timeline: Dictionary = {}
	for effect: Dictionary in story.take_effects():
		if effect.kind == "timeline":
			timeline = effect
	assert_eq(timeline.animation, &"flash", "闪光通过场景时间轴表现")
	assert_eq(timeline.data, {"kind": "flash", "color": 0xffffff,
		"start_alpha": 1.0}, "闪光绑定白色加色曲线")
	assert_eq(int(story.progress["quest"]), 0, "场景片段完成前后续记录仍阻塞")
	assert_true(story.complete_scene_segment(int(timeline.id)))
	var covers: Array[bool] = []
	var reveal: Dictionary = {}
	for effect: Dictionary in story.take_effects():
		if effect.kind == "dialogue-backdrop":
			covers.append(bool(effect.enabled))
		elif effect.kind == "timeline":
			reveal = effect
	assert_eq(covers, [true, false, false], "对白黑底按指令开关，事件切换时复位")
	assert_true(reveal.is_empty(), "取消黑底不添加渐变或等待")
	assert_eq(int(story.progress["quest"]), 5, "取消黑底后立即推进")


func test_dialogue_backdrop_clear_without_open_is_immediate() -> void:
	var story = _story(_provider([
		_record(Story.Op.SCREEN_EFFECT, [Story.ScreenEffect.DIALOGUE_BACKDROP, 0, 0, 0, 0]),
		_record(Story.Op.SET_QUEST, [5, 0, 0, 0, 0])]))
	assert_eq(int(story.progress["quest"]), 5, "未启用黑底时关闭指令不能凭空生成揭幕")
	for effect: Dictionary in story.take_effects():
		assert_ne(effect.kind, "timeline", "未启用黑底时不应启动时间轴")


func test_dialogue_backdrop_clears_on_event_boundary() -> void:
	for route: String in ["next", "end", "jump"]:
		var instructions := [
			_record(Story.Op.SCREEN_EFFECT, [Story.ScreenEffect.DIALOGUE_BACKDROP, 0, 1, 0, 0])]
		if route == "jump":
			instructions.append(_record(Story.Op.JUMP, [1, 0, 0, 0, 0]))
		var provider := _provider(instructions)
		if route == "end":
			provider.events.erase(1)
		var story := _story(provider)
		var covers: Array[bool] = []
		for effect: Dictionary in story.take_effects():
			if effect.kind == "dialogue-backdrop":
				covers.append(bool(effect.enabled))
		assert_eq(covers, [true, false], "进入后继事件、跳转或结束事件链均须清除黑底")


func test_flash_waits_for_scene_completion_and_pauses_with_story() -> void:
	var story = _story(_provider([
		_record(Story.Op.SCREEN_EFFECT, [Story.ScreenEffect.FLASH, 0, 0, 0, 0]),
		_record(Story.Op.SET_QUEST, [5, 0, 0, 0, 0])]))
	var timeline: Dictionary = {}
	for effect: Dictionary in story.take_effects():
		if effect.get("kind") == "timeline":
			timeline = effect
	assert_eq(timeline.animation, &"flash")
	story.paused = true
	story.pump()
	assert_true(story.take_effects().is_empty(), "暂停时不推进剧情帧")
	assert_eq(int(story.progress["quest"]), 0)
	story.paused = false
	assert_true(story.complete_scene_segment(int(timeline.id)))
	assert_eq(int(story.progress["quest"]), 5, "动画完成信号后事件正常推进")


## `Evt_stdPROC:306-325`：`WAIT` 的 `p[0]` 是帧数；原生 50 ms 帧时长由对应场景片段承载。
func test_wait_gates_until_scene_timeline_completion() -> void:
	var story = _story(_provider([
		_record(Story.Op.WAIT, [4, 0, 0, 0, 0]),
		_record(Story.Op.SET_QUEST, [7, 0, 0, 0, 0])]))
	var timeline: Dictionary = {}
	for effect: Dictionary in story.take_effects():
		if effect.get("kind") == "timeline":
			timeline = effect
	assert_eq(timeline.animation, &"wait_frames_004")
	story.pump()
	assert_eq(int(story.progress["quest"]), 0, "场景等待完成前后续记录仍阻塞")
	assert_true(story.complete_scene_segment(int(timeline.id)))
	assert_eq(int(story.progress["quest"]), 7, "动画完成信号后事件正常推进")


## opcode 22（`Evt_stdPROC:465`）把参数整字节写进 `EvtData+0x28` 后立即推进下一条；
## 消费点是 `Object_procRUN:13`：`step_index > 0`（正在执行记录）且该字节 `== 1`
## 时整轮跳过对象池的逐帧推进，所以暂停只在事件执行期间成立，链尾与等触发器时对象照常推进。
func test_pause_objects() -> void:
	var story = _story(_provider([_record(Story.Op.PAUSE_OBJECTS, [1, 0, 0, 0, 0]),
		_record(Story.Op.WAIT, [16, 0, 0, 0, 0]),
		_record(Story.Op.SET_QUEST, [7, 0, 0, 0, 0])]))
	var paused_flags: Array = []
	for effect: Dictionary in story.take_effects():
		if effect.get("kind") == "objects-paused":
			paused_flags.append(bool(effect.paused))
	assert_eq([paused_flags, story.objects_paused(), int(story.progress["quest"])],
		[[true], true, 0],
		"参数 1 写暂停位：事件还在执行记录（等 16 帧），对象池整轮不推进")
	_complete_scene_timeline(story)
	assert_eq([story.objects_paused(), int(story.progress["quest"])], [false, 7],
		"链尾等到后继触发器（cursor 回到 0）后不再冻结对象")

	var other = _story(_provider([_record(Story.Op.PAUSE_OBJECTS, [0, 0, 0, 0, 0]),
		_record(Story.Op.PAUSE_OBJECTS, [2, 0, 0, 0, 0]),
		_record(Story.Op.WAIT, [16, 0, 0, 0, 0])]))
	assert_true(not other.objects_paused(),
		"只有恰好 1 冻结（Object_procRUN:13 的比较是 `!= 1`），0 与其它取值都是恢复")

## 进图（开局／选好存档载入）要报一次当前区域名：`initialize` 在 `map` 之后紧接 `map-name`，
## `field_runtime` 把首次渲染当成换图（`_shown_map_id == -1`），名称条就会弹一次。
func test_initialize_announces_the_current_map_name() -> void:
	var effects: Array = _story(_provider([])).take_effects()
	var kinds: Array = effects.map(func(effect: Dictionary) -> String: return effect.kind)
	var index := kinds.find("map-name")
	assert_true(index > 0 and kinds[index - 1] == "map",
		"地图名称条紧跟在 map 效果之后，进图就会弹")
	assert_eq(String(effects[index].text), "起点地图", "名称取自当前地图的 name_text")
## 原生 `Item_stdDel@0x83D94`／`Item_stdDels@0x83DE0`：持有量不足时把这一格清零、把差额当返回值，
## 指令照常往下走（`Evt_stdPROC` 的 case 0x12 不看返回值）。不能停事件——否则剧情动画后野外
## 会一直等边界，表现就是卡死（例：可可的狼毛任务交付后离开洞窟）。
func test_remove_item_clamps_instead_of_blocking() -> void:
	var provider := _provider([])
	provider.gameplay = Fixtures.data({"items": [{"id": 3000, "type": 3, "index": 0}]})
	var story = _story(provider)
	story.progress["inventory"] = {"3000": 2}
	assert_true(story._delete_inventory_item(3000, 5), "多删只清掉持有量，不报错")
	assert_true(not story.progress["inventory"].has("3000"), "整格清零")
	assert_true(story._delete_inventory_item(3000, 1), "袋里根本没有这一项也是空操作")


func test_event_item_full_bag_warns_and_continues() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.gameplay = Fixtures.data({"items": [{"id": 3000, "type": 3, "index": 0}]})
	provider.events[0] = {"records": [
		_record(Story.Trigger.INTERACT_LATCH, [7, 0, 0, 0, 0]),
		_record(Story.Op.ADD_ITEM, [3000, 1, 0, 0, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	var story: Story = _story(provider)
	story.progress.itemCapacity[2] = 0
	story.take_effects()
	assert_true(story.trigger_interaction(7))
	assert_push_warning("原物品包已满（分类 2）")
	assert_true(story.progress.inventory.is_empty(), "背包已满不能发放物品")
	assert_eq(story._pending.kind, "timeline", "背包已满后继续下一条等待")
	assert_false(story.take_effects().any(func(effect: Dictionary) -> bool:
		return effect.kind == "item-obtained"), "失败不发送获得提示")
	assert_false(story._add_inventory_item(3000, 1), "普通调用仍须返回未入包")
	assert_push_warning("原物品包已满（分类 2）")
	story.dispose()


func test_event_item_invalid_capacity_blocks() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.gameplay = Fixtures.data({"items": [{"id": 3000, "type": 3, "index": 0}]})
	provider.events[0] = {"records": [
		_record(Story.Trigger.INTERACT_LATCH, [7, 0, 0, 0, 0]),
		_record(Story.Op.ADD_ITEM, [3000, 1, 0, 0, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	var story: Story = _story(provider)
	story.progress.itemCapacity = []
	assert_true(story.trigger_interaction(7))
	assert_push_error("存档缺少合法的 itemCapacity[6]：[]")
	assert_push_error("存档道具包容量无效")
	assert_push_error("剧情指令执行失败：事件 0、步骤 1")
	assert_eq(story.progress.cursor, 1, "损坏的容量不能按普通满包处理")
	story.dispose()


func test_event_item_quantity_limit_distinguishes_full_and_invalid() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.gameplay = Fixtures.data({"items": [{"id": 3000, "type": 3, "index": 0}]})
	var story: Story = _story(provider)
	story.progress.inventory["3000"] = 65535
	assert_false(story._add_inventory_item(3000, 1))
	assert_push_warning("原物品数量超出可保存范围")
	story.progress.inventory["3000"] = 65536
	assert_false(story._add_inventory_item(3000, 1))
	assert_push_error("原物品已有数量超出可保存范围")
	story.dispose()


func test_event_item_missing_resource_blocks_even_when_bag_full() -> void:
	var provider: FixtureProvider = FixtureProvider.new()
	provider.gameplay = Fixtures.data({"items": [{"id": 3000, "type": 3, "index": 0}]})
	provider.events[0] = {"records": [
		_record(Story.Trigger.INTERACT_LATCH, [7, 0, 0, 0, 0]),
		_record(Story.Op.ADD_ITEM, [3001, 1, 0, 0, 0]),
		_record(Story.Op.WAIT, [1, 0, 0, 0, 0])]}
	var story: Story = _story(provider)
	story.progress.itemCapacity[2] = 0
	assert_true(story.trigger_interaction(7))
	assert_push_error("原物品目录缺少 3:1")
	assert_push_error("剧情指令执行失败：事件 0、步骤 1")
	assert_eq(story.progress.cursor, 1, "资源缺失不能按普通满包处理")
	story.dispose()


func test_remove_item_opcode_uses_fixed_removal_limit() -> void:
	var provider := _provider([])
	provider.gameplay = Fixtures.data({"items": [{"id": 3000, "type": 3, "index": 0}]})
	var story = _story(provider)
	story.progress["inventory"] = {"3000": 4}
	assert_true(story._instruction(Story.Op.REMOVE_ITEM, [3000, 2]), "指令照常成功")
	assert_false(story.progress["inventory"].has("3000"), "剧情交付不限于记录里的数量")
	story.progress["inventory"] = {"3000": 65537}
	assert_true(story._instruction(Story.Op.REMOVE_ITEM, [3000, 0]))
	assert_eq(int(story.progress["inventory"]["3000"]), 1, "固定扣除上限不能误当成无限")
	story.dispose()


## 取本次产生的曲目请求（效果 `music` 的 `track` 就是音频资源号）。
func _music_tracks(story: Object) -> Array:
	var tracks: Array = []
	for effect: Dictionary in story.take_effects():
		if effect.get("kind") == "music":
			tracks.append(int(effect.get("track", 0)))
	return tracks


func _state_at(map_id: int) -> Dictionary:
	var state := Story.initial_progress(0, 2)
	state["mapId"] = map_id
	return state


## 没有事件曲时按地图回默认曲（`GameCanvas_mdaPlay:46-81`）：组号取 MIF 头的 `map_group`
## （原生 `map_file_number`），城镇地图 6／36／66 不看组号一律 102。
## 缺这张表时，从存档进图（含教程开场后停在布罗土之森2）一首 BGM 都不会起。
func test_default_map_music_follows_the_map_group() -> void:
	var provider := FixtureProvider.new()
	provider.maps = {
		38: {"id": 38, "info": {"name_text": "布罗土之森2", "map_group": 0,
			"npcs": [], "monster_spawns": []}},
		36: {"id": 36, "info": {"name_text": "城镇", "map_group": 3,
			"npcs": [], "monster_spawns": []}},
		148: {"id": 148, "info": {"name_text": "飞艇内部", "map_group": 6,
			"npcs": [], "monster_spawns": []}},
	}
	var tracks: Array = []
	for map_id: int in [38, 36, 148]:
		tracks.append(_music_tracks(_story(provider, _state_at(map_id))))
	assert_eq(tracks, [[104], [102], [110]],
		"组 0 播 104（森林）、城镇地图固定 102、组 6（飞艇内部）110")

## 事件正在执行记录（原生 `EvtData.step_index > 0`）才播事件曲；事件停在触发器上或链结束时
## 原生走 `GameCanvas_mdaPlay:110` 的 `<= 0` 分支回默认曲，而不是停在最后一首事件曲上。
func test_event_music_only_while_the_event_is_running() -> void:
	var provider := FixtureProvider.new()
	provider.maps = {38: {"id": 38, "info": {"name_text": "布罗土之森2", "map_group": 0,
		"npcs": [], "monster_spawns": []}}}
	provider.events[0] = {"records": [_record(0), _record(Story.Op.MUSIC, [7, 0, 0, 0, 0]),
		_record(Story.Op.WAIT, [16, 0, 0, 0, 0])]}
	var story = _story(provider, _state_at(38))
	var running := _music_tracks(story)
	_complete_scene_timeline(story)
	var ended := _music_tracks(story)
	assert_eq([running, ended], [[104, 107], [104]],
		"进图先默认曲 104，事件执行中换事件曲 107，事件链结束回 104")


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
	var progress := {"mapId": 36}
	assert_eq(StoryMusic.default_music_id(progress, {}, rules), 120)
	assert_eq(StoryMusic.battle_music_id(false, rules), 121)
	rules.town_track = 0
	assert_eq(StoryMusic.default_music_id(progress, {}, rules), 0)
	assert_push_error("地图音乐配置不完整")


## 战斗曲（`GameCanvas_mdaPlay:84-92` 配合 `Game_Ready_Battle_mRun:10-23` 的模式号）：
## 普通战（野外／剧情，模式 2 或 10）108，公会战（排名挑战 3、事件公会战 4）109。
func test_battle_music_matches_the_battle_mode() -> void:
	var story = _story(_provider([]))
	assert_eq([story.battle_music_id(false), story.battle_music_id(true)], [108, 109],
		"普通战播 08_battle，公会战播 09_rank")
