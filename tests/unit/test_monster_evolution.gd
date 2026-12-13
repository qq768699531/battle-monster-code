extends "res://tests/unit/gut_case.gd"

const EvolutionScene = preload("res://game/growth/monster_evolution/monster_evolution.tscn")
const Entry = preload("res://game/prime/entry/entry.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const BattleSession = preload("res://game/prime/network/battle_session/battle_session.gd")
const WindowManager = preload("res://engine/ui/window_manager/ui_window_manager.gd")


class FixtureEntry extends Entry:
	var sounds: Array[int] = []

	func _ready() -> void:
		set_process(false)

	func _field_exclusive_effect_requested(resource_id: int) -> void:
		sounds.append(resource_id)

	func _update_gamepad_hints() -> void:
		pass

	func _advance_startup_preload() -> void:
		pass


class FixtureField extends Node2D:
	var battle_view: Control
	var focused := true
	var menu_open := false
	var releases := 0
	var completed := 0
	var advances := 0

	func release_input() -> void:
		releases += 1

	func evolution_finished() -> void:
		completed += 1

	func resume_after_evolutions() -> void:
		pass

	func advance(_delta: float) -> void:
		advances += 1


class MenuField extends "res://game/field/runtime/field_runtime/field_runtime.gd":
	var rejected := false

	func _reject_menu_progress() -> void:
		rejected = true


class DeferredField extends "res://game/field/runtime/field_runtime/field_runtime.gd":
	var resumed := 0

	func _finish_story_battle(_outcome: Dictionary) -> void:
		resumed += 1


class FixtureMenu extends Control:
	var gameplay_catalog: GameplayData
	var operation := {"kind": "use", "item_id": 1031, "member": 0, "seed": 1}

	func take_progress_operation() -> Dictionary:
		return operation


class FixtureWorld extends RefCounted:
	func load_gameplay() -> GameplayData:
		return AssetCatalog.load_gameplay_catalog()

	func load_event(id: int) -> Dictionary:
		if has_event(id):
			return {"trigger": {"kind": "ALWAYS", "arguments": [0, 0, 0, 0, 0]},
				"actions": [], "preserved_data": ""}
		return {}

	func has_event(id: int) -> bool:
		return id == 0


class NetworkCombat extends RefCounted:
	func commit_party_vitals() -> void:
		pass


class NetworkStory extends RefCounted:
	var combat := NetworkCombat.new()

	func apply_battle_settlement(settlement: RefCounted) -> Dictionary:
		settlement.applied = true
		settlement.evolution_requested.emit(49, 2)
		return {}


class NetworkSettlement extends RefCounted:
	signal evolution_requested(species: int, nickname: int)
	var applied := false


class FixtureNetworkSession extends BattleSession:
	var result := ""

	func _persist_result(value: String) -> void:
		result = value
		_recorded = true


func test_evolution_timeline_moves_and_completes() -> void:
	var background := Image.create(400, 240, false, Image.FORMAT_RGBA8)
	background.fill(Color.WHITE)
	UiWindows.set_background(background)
	var view := EvolutionScene.instantiate()
	add_child_autofree(view)
	watch_signals(view)
	assert_true(view.start(49, 0, AssetCatalog, background))
	view.timeline.advance(0.125)
	assert_almost_eq(view.monster.position.x, 9.0, 0.001, "淡入期间连续线性移动")
	view.timeline.advance(0.125)
	assert_almost_eq(view.monster.position.x, 34.0, 0.001, "淡入位移与透明度同步")
	assert_almost_eq(view.monster.modulate.a, 0.5, 0.001, "精灵向右移动时淡入")
	assert_almost_eq(view.ring.rotation, 0.0, 0.001, "淡入期间圆环不转")
	view.timeline.advance(0.25)
	assert_eq(view.monster.position.x, 84.0, "基础形第 10 帧到达中心")
	assert_almost_eq(view.monster.modulate.a, 1.0, 0.001, "从左侧淡入")
	assert_almost_eq(view.ring.rotation, 0.0, 0.001, "精灵到达后才开始转动")
	view.timeline.advance(0.251)
	assert_almost_eq(view.ring.rotation, TAU * 0.251 / 1.25, 0.01, "复用合成圆环的旋转速度")
	assert_true(view.effect_34.visible and view.effect_1.visible, "第 15 帧开始绘制战斗特效")
	view.timeline.advance(0.401)
	assert_true(view.effect_34.visible and not view.effect_1.visible, "动作 1 播完后不循环")
	view.timeline.advance(0.05)
	assert_false(view.effect_34.visible, "动作 34 播完后不循环")
	view.timeline.advance(0.848)
	assert_almost_eq(view.monster.position.x, 94.0833, 0.002, "觉醒形线性向右离开")
	assert_signal_not_emitted(view, "finished")
	view.timeline.advance(0.275)
	assert_almost_eq(view.monster.position.x, 149.5417, 0.002, "淡出期间连续线性移动")
	assert_almost_eq(view.monster.modulate.a, 0.4583, 0.002, "向右移动时线性淡出")
	view.timeline.advance(0.275)
	assert_signal_emit_count(view, "finished", 1, "第 51 帧显示完毕后结束")


func test_evolution_switches_to_available_awakened_appearance() -> void:
	var background := Image.create(400, 240, false, Image.FORMAT_RGBA8)
	background.fill(Color.WHITE)
	UiWindows.set_background(background)
	var view := EvolutionScene.instantiate()
	add_child_autofree(view)
	assert_true(view.start(9, 0, AssetCatalog, background))
	assert_eq(view.monster.playback_state().identity, "mon2/m_b_009_1")
	view.timeline.advance(1.01)
	await get_tree().process_frame
	assert_eq(view.monster.playback_state().identity, "mon2/m_b_009_2",
		"进化时切换到该精灵实际的觉醒立绘")


func test_queue_waits_for_battle_and_freezes_field() -> void:
	var entry := FixtureEntry.new()
	for node_name: String in ["Title", "Background", "PrimeView"]:
		var node := Node2D.new()
		node.name = node_name
		entry.add_child(node)
	add_child_autofree(entry)
	var field := FixtureField.new()
	entry.add_child(field)
	entry._field = field
	entry._field_slot = 0
	var background := Image.create(400, 240, false, Image.FORMAT_RGBA8)
	background.fill(Color.WHITE)
	UiWindows.set_background(background)
	field.battle_view = Control.new()
	entry._queue_evolution(49, 1, 0, field.get_instance_id())
	entry._queue_evolution(49, 2, 0, field.get_instance_id())
	entry._process(0.05)
	assert_null(entry._evolution_view, "战斗画布不显示进化")
	assert_eq(entry.sounds, [119, 119], "入队时播放音效")
	field.battle_view.free()
	field.battle_view = null
	entry._battle_session = Node2D.new()
	entry._process(0.05)
	assert_null(entry._evolution_view, "联网战斗未结束时也不显示进化")
	entry._battle_session.free()
	entry._battle_session = null
	entry._process(0.05)
	assert_eq([entry._evolution_queue.size(), int(entry._evolution_queue[0].nickname),
		field.process_mode, field.releases], [1, 1, Node.PROCESS_MODE_DISABLED, 1],
		"队尾先出并冻结野外与触控")
	assert_false(field.visible, "进化窗口出现时隐藏野外中的普通窗口")
	var advances := field.advances
	entry._process(0.05)
	entry._input(InputEventKey.new())
	assert_eq(field.advances, advances, "演出期间不推进野外且吞掉按键")
	assert_false(entry._messages.visible, "进化窗口不能被全局提示覆盖")
	entry._evolution_view.timeline.advance(2.6)
	assert_eq([field.process_mode, field.completed], [Node.PROCESS_MODE_INHERIT, 1])
	assert_true(field.visible, "演出结束后恢复原窗口")
	entry._process(0.05)
	entry._evolution_view.timeline.advance(2.6)
	assert_eq([entry._evolution_queue.size(), field.completed], [0, 2], "全部演出完成后恢复")
	for _frame in WindowManager.SESSION_GRACE_FRAMES + 1:
		await get_tree().process_frame
	assert_null(UiWindows.background(), "关窗后释放当前窗口快照")
	assert_same(UiWindows.last_background(), background, "关窗后保留原版 Map_Copy 快照")


func test_failed_evolution_keeps_queue_and_restores_field() -> void:
	var entry := FixtureEntry.new()
	for node_name: String in ["Title", "Background", "PrimeView"]:
		var node := Node2D.new()
		node.name = node_name
		entry.add_child(node)
	add_child_autofree(entry)
	var field := FixtureField.new()
	entry.add_child(field)
	entry._field = field
	entry._field_slot = 0
	UiWindows.set_background(Image.create(400, 240, false, Image.FORMAT_RGBA8))
	entry._queue_evolution(-1, 0, 0, field.get_instance_id())
	assert_false(entry._start_queued_evolution())
	assert_push_error("进化演出缺少精灵定义：-1")
	assert_push_error("进化演出无法加载，队列尚未消费")
	assert_eq(entry._evolution_queue.size(), 1)
	assert_true(field.visible)
	assert_eq(field.process_mode, Node.PROCESS_MODE_INHERIT)
	assert_eq(field.releases, 1)


func test_menu_queues_only_after_verified_commit() -> void:
	var field := MenuField.new()
	var menu := FixtureMenu.new()
	menu.gameplay_catalog = AssetCatalog.load_gameplay_catalog()
	field.menu_view = menu
	field.menu_open = true
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.monsters = [{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "hp": 5, "sp": 5, "food": 10, "feel": 998}]
	progress.partyOrder = [0]
	progress.inventory = {"1031": 1}
	field.story = Story.new(FixtureWorld.new(), progress, StoryBattle)
	field._menu_actors = field.story.progress.actors.duplicate(true)
	var replay := Menu.replay_operation(progress, menu.gameplay_catalog, menu.operation)
	watch_signals(field)
	field.focused = false
	field._menu_progress_changed(replay.progress)
	assert_signal_not_emitted(field, "evolution_requested", "拒绝的预演不入队")
	field.focused = true
	field._menu_progress_changed(replay.progress)
	assert_eq(get_signal_parameters(field, "evolution_requested"), [49, 0])
	assert_eq(int(field.story.progress.monsters[0].nativeArguments[2]), 1, "提交后才入队")
	field.story.dispose()
	field.free()
	menu.free()


func test_network_settlement_forwards_evolution_once() -> void:
	var session := FixtureNetworkSession.new()
	session.story = NetworkStory.new()
	var settlement := NetworkSettlement.new()
	watch_signals(session)
	session._settlement_ready(settlement)
	session._settlement_ready(settlement)
	assert_eq(get_signal_parameters(session, "evolution_requested"), [49, 2])
	assert_signal_emit_count(session, "evolution_requested", 1, "联网重复结算不得重复入队")
	assert_eq(session.result, "win")
	session.story = null
	session.free()


func test_story_battle_resumes_after_all_evolutions() -> void:
	var field := DeferredField.new()
	field._record_evolution(49, 0)
	field._record_evolution(62, 0)
	field._deferred_battle_outcome = {"result": "won"}
	field.evolution_finished()
	field.resume_after_evolutions()
	assert_eq(field.resumed, 0, "队列尚未播完时剧情不得继续")
	field.evolution_finished()
	field.resume_after_evolutions()
	field.resume_after_evolutions()
	assert_eq(field.resumed, 1, "队列播完后只继续一次")
	field.free()
