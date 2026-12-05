extends Node2D
## 联网对局单独持有战斗与存档副本；奖励和结果先作为同一个存档写盘，再交给启动层上报。

signal finished(result: String, error: String)
signal effect_requested(resource_id: int)
signal exclusive_effect_requested(resource_id: int)
signal evolution_requested(species: int, nickname: int)
signal audio_stop_requested

const BattleScene = preload("res://game/battle/combat/battle.tscn")
const Battle = preload("res://game/battle/combat/battle.gd")
const Setup = preload("res://game/prime/network/battle_setup/battle_setup.gd")
const Journal = preload("res://game/save/battle_transaction/battle_transaction.gd")
const Transactions = preload("res://game/prime/network/battle_transaction_runtime/battle_transaction_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const GameKeys = preload("res://engine/input/game_keys.gd")
const Challenge = preload("res://game/save/battle_challenge/battle_challenge.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")

const KINDS := {"quick": Battle.Kind.QUICK, "ranked": Battle.Kind.RANKED,
	"friendly": Battle.Kind.FRIENDLY, "challenge": Battle.Kind.CHALLENGE,
	"rematch": Battle.Kind.REMATCH}

var last_error := ""
var battle_view: Control
var story: RefCounted
var _store: RefCounted
var _slot := -1
var _recorded := false
var _ended := false
var _server_time_delta := 0
var _resources: Object
var _assets: Node


func start(store: RefCounted, slot: int, resources: Object, assets: Node,
		server_time_delta := 0) -> bool:
	if not prepare(store, slot, resources, assets, server_time_delta):
		return false
	return start_view()


func prepare(store: RefCounted, slot: int, resources: Object, assets: Node,
		server_time_delta := 0) -> bool:
	_store = store
	_slot = slot
	_server_time_delta = server_time_delta
	_resources = resources
	_assets = assets
	var saved: Dictionary = store.load_slot(slot)
	var progress: Variant = saved.get("progress")
	if saved.get("status") != "ready" or not progress is Dictionary or \
			not Journal.valid(progress.get(Journal.KEY)) or progress[Journal.KEY].phase != "active":
		last_error = "无法读取已确认的对局快照。"
		return false
	var catalog: GameplayData = assets.load_gameplay_catalog()
	if catalog == null:
		last_error = "无法读取战斗资源。"
		return false
	story = Story.new(resources, progress, StoryBattle)
	var pending: Dictionary = story.progress[Journal.KEY]
	var setup := Setup.create(catalog, story.progress, pending.team, KINDS[pending.mode])
	if not setup.ok:
		last_error = str(setup.error)
		story.dispose()
		story = null
		return false
	story.combat = setup.battle
	story.combat.evolution_requested.connect(evolution_requested.emit)
	story.combat.bind_party(story.progress, story.progress.partyOrder)
	return true


func start_view() -> bool:
	battle_view = BattleScene.instantiate()
	add_child(battle_view)
	battle_view.completed.connect(_completed)
	battle_view.abandoned.connect(_abandoned)
	battle_view.title_requested.connect(_abandoned)
	battle_view.settlement_ready.connect(_settlement_ready)
	battle_view.network_defeat_ready.connect(_network_defeat_ready)
	battle_view.effect_requested.connect(effect_requested.emit)
	battle_view.exclusive_effect_requested.connect(exclusive_effect_requested.emit)
	battle_view.audio_stop_requested.connect(audio_stop_requested.emit)
	if not battle_view.start(story.combat, _resources, _assets, story.progress, story.consume_item):
		last_error = "无法启动联网战斗画面；已保存的对局可重试。"
		return false
	return true


func handle_key(event: InputEvent) -> bool:
	var key := GameKeys.keycode_of(event)
	var keys := {KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter", KEY_SPACE: "Space",
		KEY_LEFT: "ArrowLeft", KEY_RIGHT: "ArrowRight", KEY_UP: "ArrowUp",
		KEY_DOWN: "ArrowDown", KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Escape",
		KEY_B: "Book", KEY_A: "Book", KEY_M: "Info", KEY_I: "Info",
		KEY_S: "Capture", KEY_C: "Capture"}
	if not keys.has(key) or battle_view == null:
		return false
	if GameKeys.is_pressed(event) and not (event is InputEventKey and event.echo):
		battle_view.press(keys[key])
	return true


func _settlement_ready(settlement: RefCounted) -> void:
	if _recorded or _ended:
		return
	story.combat.commit_party_vitals()
	settlement.evolution_requested.connect(evolution_requested.emit)
	var report: Dictionary = story.apply_battle_settlement(settlement)
	if report.has("error") or not settlement.applied:
		_fail("战斗奖励无法结算，原对局仍可重试。")
		return
	_persist_result("win")


func _network_defeat_ready() -> void:
	if not _recorded and not _ended:
		story.combat.commit_party_vitals(true)
		_persist_result("loss")


func _persist_result(result: String) -> void:
	if story.progress[Journal.KEY].mode == "challenge":
		var finished := Challenge.finish(story.progress, result,
			int(Time.get_unix_time_from_system()) + _server_time_delta,
			func(limit: int) -> int: return randi_range(0, limit - 1),
			func(item: int, count: int) -> bool: return story._add_inventory_item(item, count, false))
		if not finished.ok:
			_fail(str(finished.error))
			return
		if finished.get("complete", false) and not finished.get("added", false):
			push_warning("挑战奖励无法入包，仍按原版记录挑战完成。")
	var recorded := Transactions.record_result(story.progress, result)
	if not recorded.ok:
		_fail(str(recorded.error))
		return
	var error: int = _store.save(_slot, recorded.progress)
	if error != OK:
		_fail("对局结果保存失败：%s；原对局仍可重试。" % error_string(error))
		return
	_recorded = true
	var gains: Array = story.take_effects().filter(func(effect: Dictionary) -> bool:
		return effect.kind in ["item-obtained", "monster-obtained"])
	RewardGrant.present_effects(gains)


func _completed(outcome: Dictionary) -> void:
	if _ended:
		return
	if not _recorded and outcome.get("result") == "lost":
		if story.progress[Journal.KEY].mode == "challenge":
			var saved: Dictionary = _store.load_slot(_slot)
			if saved.get("status") != "ready" or not saved.get("progress") is Dictionary:
				_fail("无法读取挑战赛战前存档。")
				return
			story.progress = saved.progress
		else:
			story.combat.commit_party_vitals(true)
		_persist_result("loss")
	if not _recorded:
		_fail("对局结束但结果尚未保存。")
		return
	_ended = true
	finished.emit("win" if outcome.get("result") == "won" else "loss", "")


func _abandoned(_outcome: Dictionary) -> void:
	if _ended:
		return
	_ended = true
	finished.emit("", "对局未结束；请重新连接后恢复。")


func _fail(message: String) -> void:
	if _ended:
		return
	_ended = true
	last_error = message
	push_error(message)
	finished.emit("", message)


func _exit_tree() -> void:
	if story != null:
		story.dispose()
		story = null
