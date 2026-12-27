extends "res://game/field/runtime/story_runtime/story_rules.gd"
class_name StoryRuntime

## 原生事件链的运行时宿主：状态、初始化、公共门面。
## 行为按功能拆在同目录的模块里（音乐、演员、事件机、指令、地图状态、队伍、背包、任务、战斗），
## 本文件保留运行时状态、生命周期、音乐效果以及给表现层／测试的转发门面。
## 有状态模块在构造时注入 `_story`；音乐选择是无宿主引用的纯规则。
## 转发段列在文件末尾。
## Provider 约定：同步的 load_map／load_event／load_dialogue／load_gameplay／load_box_drops；
## 地图、事件和对话 Resource 的载荷在 meta "payload"，玩法和宝箱表为 typed Resource。
## 战斗适配器由组装方传入 Script，构造时接收本宿主；必须提供剧情战斗门、结算、建球和 release 方法。
## 效果队列：initialize／pump 之后 drain；对话与移动用 complete_effect(id) 确认，
## WAIT 与视觉片段用 complete_scene_segment(id)，镜头用 complete_camera(id)，
## 战斗用 complete_battle(id)。表现时序由场景片段拥有。

# ---- 依赖 ----

const StoryMusic = preload("res://game/field/runtime/story_runtime/story_music.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
const StoryActors = preload("res://game/field/runtime/story_runtime/story_actors.gd")
const StoryEvents = preload("res://game/field/runtime/story_runtime/story_events.gd")
const StoryInstructions = preload("res://game/field/runtime/story_runtime/story_instructions.gd")
const StoryMap = preload("res://game/field/runtime/story_runtime/story_map_state.gd")
const StoryParty = preload("res://game/field/runtime/story_runtime/story_party.gd")
const StoryInventory = preload("res://game/field/runtime/story_runtime/story_inventory.gd")
const StoryQuests = preload("res://game/field/runtime/story_runtime/story_quests.gd")


# ---- 状态 ----

var progress: Dictionary:
	set(value):
		progress = value
		if _inventory_tracking:
			_inventory.update_full()

var _inventory_tracking: bool = false

var running := false

var paused := false

var message := ""

var trace: Array[String] = []

var map: Dictionary = {}
## 环境设定独立于存档。进图由演员池筛选，停在飞艇上改设置时只增删调试 NPC。
var cheats_enabled := false:
	set(enabled):
		if cheats_enabled == enabled:
			return
		cheats_enabled = enabled
		if map.get("id") == AIRSHIP_MAP_ID:
			_actor_pool.sync_debug_npc()

var combat: RefCounted

var _provider: Object

var _random: Callable

## 原生 `MainData.rng_state_bits` 的 LCG 状态（`EFC_mainGetRAND`：state = 214013*state + 2531011，
## 返回 `(state >> 16) & 0x7fff`）。新档从 `EFC_mainInitialize` 的 memset 0 开始。
var _rng_state := 0

var _disposed := false

var _initialized := false

var _battle_returned := false

var _effects: Array[Dictionary] = []

## 默认入账时即时显示提示；事务预演可注入收集器，待提交成功后再显示。
var notice_sink := Callable()

var _effect_serial := 0

var _pending: Dictionary = {}

var _motions: Dictionary = {}

var _battle_order: Array = []

var _battle_effect := -1

var _opcode := 0

## 初始精灵选择停在哪一级（`MasteryStage`）。原生用状态 15／16 两个状态号表达，
## 本工程两级共用一条事件门，所以单开一个运行时标志（不进存档）。
var _mastery_stage := MasteryStage.MASTERY

## 原生 EvtData 的另一个运行时标志（不进存档）：+0x25 触发器锁存。
var _trigger_latch := false

var _pause_objects := false

## 原生 `EvtData.step_index` 的「无效值」（`Evt_stdINIT:35` 写 −1，`Evt_stdPROC:92`
## 见到它就返回 0）：没有事件在跑。本工程 `progress["cursor"]` 只存非负步号，所以用这个运行时标志
## 表达同一状态；它不进存档，重进游戏时 `initialize()` 按存档里的 `eventId` 重新判一次。
var _step_index_idle := false

## 剧情演出期间隐藏普通 NPC 靠近提示：首记录是等待触发，不算演出；
## 剧情战可能已切到后继事件首记录，但战斗门未完成前仍属于同一演出。
func presentation_active() -> bool:
	return not _disposed and (int(progress["cursor"]) > STEP_INDEX_TRIGGER or \
		_pending.get("kind") == "battle")

## 原生 MapData+46 的地图滤镜（0 无、1 灰、2 暗）。
var _map_filter := 0

## 原生 `Map_eftSET` 的全屏特效状态（`MapData.reserved_0x152[2..9]`），
## 档位表在 `scripts\data\map_effect.gd`。空字典＝没有特效。
var _map_effect: Dictionary = {}

## 剧情修改的通行矩形和地图物件随进度存档。
var _move_rects: Array:
	get:
		return progress["moveRects"]
	set(value):
		progress["moveRects"] = value

var _event_objects: Array:
	get:
		return progress["eventObjects"]
	set(value):
		progress["eventObjects"] = value

## 任务计数由剧情触发器更新并随进度存档。
var quest_progress: int:
	get:
		return int(progress.get("questProgress", 0))
	set(value):
		progress["questProgress"] = value

## 本次进图解析出的遇敌池与野外怪物等级（原生 `Map_mifLOAD` 加载时定好）。
var encounter_pool: Array = []

var encounter_level := 0
var encounter_awakening_percent := EncounterRules.DEFAULT_AWAKENING_PERCENT
## 仅本次访问使用，绝不写入角色存档或捕获率。
var host_progress: Dictionary = {}


# ---- 功能模块（构造见 _init，断开见 dispose） ----

var _actor_pool: StoryActors
var _events: StoryEvents
var _instructions: StoryInstructions
var _map_state: StoryMap
var _party: StoryParty
var _inventory: StoryInventory
var _quests: StoryQuests
var _battle: RefCounted


# ---- 生命周期与事件宿主 ----

func _init(provider: Object, state: Dictionary, battle_driver: Script,
		random: Callable = Callable()) -> void:
	_provider = provider
	_random = random
	_actor_pool = StoryActors.new(self)
	_events = StoryEvents.new(self)
	_instructions = StoryInstructions.new(self)
	_map_state = StoryMap.new(self)
	_party = StoryParty.new(self)
	_inventory = StoryInventory.new(self)
	_quests = StoryQuests.new(self)
	_battle = battle_driver.new(self)
	progress = state.duplicate(true)
	if not validate_progress(progress, int(progress.get("slot", -1))):
		push_error("原流程状态损坏/版本不兼容")
		return
	if not progress.has("questProgress"):
		progress["questProgress"] = 0
	for key: String in ["eventObjects", "moveRects"]:
		if not progress.has(key):
			progress[key] = []
	# 旧版错误地把已购买的绿色补充剂放入背包；读取时迁为原版入手即生效。
	for key: Variant in progress.inventory.keys():
		if str(key).is_valid_int() and int(key) == ItemKind.id_of(ItemKind.Kind.CASH_ITEM,
				ItemEffect.AUTO_EXPERIENCE_INDEX):
			progress.parameter[AUTO_EXPERIENCE_BONUS_KEY] = true
			progress.inventory.erase(key)
	for actor: Dictionary in progress["actors"]:
		if actor["emotion"] != null and not actor.has("emotionRepeats"):
			_actor_pool._set_emotion(actor, 0, 0)
	_inventory_tracking = true
	_inventory.update_full()


func item_inventory() -> StoryInventory:
	return _inventory


func _roll(limit: int) -> int:
	if _random.is_valid():
		var injected := int(_random.call(limit))
		return injected
	_rng_state = (214013 * _rng_state + 2531011) & 0xFFFFFFFF
	var result := ((_rng_state >> 16) & 0x7FFF) % limit
	return result


func _load(method: String, argument: Variant = null) -> Dictionary:
	if _provider == null or not _provider.has_method(method):
		push_error("资源接口缺少 %s" % method)
		return {}
	var value: Variant
	if argument == null:
		value = _provider.call(method)
	else:
		value = _provider.call(method, argument)
	if value is Resource:
		value = value.get_meta("payload", null)
	if not value is Dictionary or value.is_empty():
		push_error("原资源缺失: %s %s" % [method, str(argument)])
		return {}
	return _native_numbers(value)


## 事件表里有没有这一号（原生 `Evt_stdSTYLE:20` 的 `JC_memGET(...) == nullptr`）。
func _has_event(id: int) -> bool:
	return bool(_provider.call("has_event", id))


## 读不到事件资源时的收尾（原生 `Evt_stdINIT:33-38`）：`Evt_stdSTYLE` 返回 0 →
## `EvtData.step_index = -1`、`Evt_stdQUEST(-1)` 清任务提示。之后 `Evt_stdPROC:92` 每帧
## 直接 `return 0`，`Evt_stdRUN` 退出循环，`GameCanvas_mRun:13` 不看返回值 →
## 野外拿回控制权。这里只留一条便于排查的 trace。
func _mark_step_idle(id: int) -> void:
	_step_index_idle = true
	progress["quest"] = -1
	trace.append("Evt_stdINIT(%d):无事件资源→EvtData.step_index=-1（安静结束）" % id)


## 玩法数据是 typed 资源，不走 `_load` 的字典载荷路径。
func _gameplay() -> GameplayData:
	if _provider == null or not _provider.has_method("load_gameplay"):
		push_error("资源接口缺少 load_gameplay")
		return null
	var data: GameplayData = _provider.call("load_gameplay")
	if data == null:
		push_error("原资源缺失: load_gameplay")
	return data


func _emit(kind: String, data: Dictionary = {}) -> int:
	_effect_serial += 1
	var effect := data.duplicate(true)
	effect["kind"] = kind
	effect["id"] = _effect_serial
	_effects.append(effect)
	return _effect_serial


func take_effects() -> Array[Dictionary]:
	var result := _effects
	_effects = []
	return result


func dispose() -> void:
	_disposed = true
	notice_sink = Callable()
	_pending.clear()
	_motions.clear()
	# 宿主与模块互相引用；不在这里断开，RefCounted 的环永远不会被回收。
	for module: Variant in [_actor_pool, _events, _instructions, _map_state,
			_party, _inventory, _quests, _battle]:
		module.release()


func initialize(continuing: bool = false) -> void:
	if _initialized or _disposed:
		return
	if continuing:
		trace.append("Prime11→Game13:Game_Continue")
	else:
		trace.append("Prime11→Game12:Game_New")
	trace.append("Game14:Game_Next→Game1:Field")
	# 老存档没有图鉴字段、或怪物／技能书被直接写进 `monsters`／`inventory` 时，
	# 进图前用「当前持有」把获得记录补齐（幂等，只会增长）。
	Book.record_owned(progress)
	# 老存档没有任务槽字段：补一份全空槽（`ParamData.quests` 在 `Qst_Initialize` 里是 memset）。
	if not progress.has("quests"):
		progress["quests"] = QuestLogModel.empty_dict()
	# 老存档没有公会码字段：原生只有 `ParamDataType+0xb3` 一个字节，本工程统一记在顶层
	# `guildCode`。旧存档把它同时记在 `parameter.rank`，所以缺键时按旧键补；旧键也非法
	# （例如全零缓冲的 0）才回落到新档初值 99（`Param_stdInit`）。迁完删掉旧键，保证只有一处。
	var parameter: Variant = progress.get("parameter")
	if parameter is Dictionary:
		var legacy_rank: Variant = parameter.get("rank")
		if not progress.has(GUILD_CODE_KEY):
			if legacy_rank is int and legacy_rank >= GUILD_CODE_MIN and legacy_rank <= GUILD_CODE_MAX:
				progress[GUILD_CODE_KEY] = legacy_rank
			else:
				progress[GUILD_CODE_KEY] = GUILD_CODE_INITIAL
		parameter.erase("rank")
		# 主角流派同理：原生只有一个 `preferred_mastery_index`，早期移植把建档初值另记在
		# `parameter.trait`，于是存档槽图标（读 `trait`）与状态页／战斗（读 `preferredMastery`）
		# 对不上。已有的 `preferredMastery` 是角色选择页写过的更新值，只在缺键时迁移。
		if not parameter.has(PREFERRED_MASTERY_KEY) and \
				_uint(parameter.get(LEGACY_TRAIT_KEY), MonsterAttribute.COUNT - 1):
			parameter[PREFERRED_MASTERY_KEY] = parameter[LEGACY_TRAIT_KEY]
		parameter.erase(LEGACY_TRAIT_KEY)
	# 老存档没有六格属性经验：按 `Param_stdInit` 的清零值补（`mastery_progress[0..5]
	# .point_remainder = 0`，等级仍是 `growth` 里的初值 1）。
	var legacy_development: Variant = progress["parameter"].get("development")
	if legacy_development is Dictionary and not legacy_development.has("masteryExperience"):
		legacy_development["masteryExperience"] = MonsterAttribute.zero_points()
	# 老存档的怪物记录没有 BRAIN 这两项：按 `Ball_stdSet` 建记录的初值补
	# （`brain_limit` 恒 99、`brain_current` 由调用方给，事件 0x1F 那支传 0）。
	for legacy_member: Variant in SaveData.monsters(progress):
		if legacy_member is Dictionary:
			migrate_legacy_monster(legacy_member)
	# 旧版本在教程中允许存档，留下过「教程临时精灵已入包、出战队伍为空」的档；
	# 现在教程期已禁止存档（`save_admitted()`），读档时按 `Op.ADD_MONSTER` 的入队规则补一次。
	_party._repair_tutorial_party()
	map = _load("load_map", progress["mapId"])
	# 原生 `Game_Next_mRun:17` 是 `Evt_stdINIT(ParamData.current_event_resource_id)`：
	# 存档里的当前事件号在事件表里不存在时（事件链从末端结束过）也只是 `step_index = -1`，
	# 地图照常可玩，不是数据缺损。
	if _has_event(progress["eventId"]):
		_load("load_event", progress["eventId"])
	else:
		_mark_step_idle(progress["eventId"])
	if not _actor_pool._populate():
		return
	_emit("map", {"mapId": progress["mapId"], "map": map})
	# 进图（开局／载入存档）也要报一次区域名：原生这条卷轴条只由 `Map_warpProc:54` 的
	# `Game_msgInit(1, …)` 弹出，载入存档走的 `FieldCanvas_load` 不经过它，所以此前选好存档进图
	# 不弹名称条。重制侧把「进入地图」统一成 map + map-name 两条效果，`field_runtime` 把首次渲染
	# （`_shown_map_id == -1`）当换图处理，名称条因此会弹一次；之后剧情 opcode 14 的同图载入仍按
	# bm-P2-104 不重播。
	var map_name: Variant = null
	if map.get("info") is Dictionary:
		map_name = map.info.name_text
	_emit("map-name", {"text": map_name})
	var focus: Variant
	if progress["camera"] != null:
		focus = progress["camera"]
	else:
		focus = progress["player"]
	_emit("focus", {"position": focus})
	# 进图（开局／载入存档）的曲目：事件曲优先，没有事件曲就回本图默认曲
	# （`GameCanvas_mdaPlay:110/118`；原生每帧重算，这里在换图与事件起止的写点上重算）。
	_refresh_music()
	_initialized = true
	_events.pump()


## 像素走位在对象推进后更新格坐标，但事件触发延至下一事件轮，保持事件先于对象的原生顺序。
func after_move(destination_map: Dictionary, position: Dictionary, through_warp: bool = false,
		sync_hero: bool = true, mark_warp_passed: bool = false, settle_hero: bool = false) -> bool:
	return _after_move(destination_map, position, through_warp, sync_hero, true, mark_warp_passed,
		settle_hero)


func after_walk_step(position: Dictionary) -> bool:
	return _after_move(map, position, false, false, false, false, false)


func _after_move(destination_map: Dictionary, position: Dictionary, through_warp: bool,
		sync_hero: bool, evaluate_events: bool, mark_warp_passed: bool,
		settle_hero: bool) -> bool:
	if _disposed or not _point_valid(position) or not destination_map.has("id"):
		push_error("地图迁移参数无效或剧情已释放。")
		return false
	var changed: bool = progress["mapId"] != destination_map["id"]
	var population: Dictionary = {}
	if changed:
		population = _actor_pool._prepare_population(destination_map)
		if population.is_empty():
			return false
	if mark_warp_passed:
		set_warp_passed(progress, destination_map["id"], 1)
	var hero: Dictionary = _actor_pool._actor(0)
	if settle_hero:
		hero["action"] = FieldActorState.Action.IDLE
		hero.erase("animationEndMode")
	map = destination_map
	progress["mapId"] = map["id"]
	progress["player"] = position.duplicate()
	if not hero.is_empty() and (sync_hero or changed):
		hero["x"] = position["x"]
		hero["y"] = position["y"]
	if changed:
		_actor_pool._apply_population(population)
		_emit("map", {"mapId": progress["mapId"], "map": map})
		# 走传送换图（`Map_warpProc`）：新图没有事件曲时换成本图默认曲。
		_refresh_music()
	if through_warp:
		_emit("map-name", {"text": map.info.name_text})
	_emit("focus", {"position": position})
	if sync_hero or changed:
		_actor_pool._actors(0)
	else:
		_actor_pool._actors()
	if evaluate_events:
		_events.pump()
	return true


## 手动存档准入：事件号还在新手教程（`<= 2`）时拒绝存档，做完教程后永久放行。
## 事件号随进度写入存档，所以读档后仍然成立（原生 `ParamData.current_event_resource_id` 同理）。
func save_admitted() -> bool:
	return int(progress["eventId"]) > TUTORIAL_LAST_EVENT


## 当前是否在岛群地图；不作为存档门槛，原生 `Game_saveSAVE` 不判地图。
## GameCanvas_mapLOAD:5–9，客岛用岛主标准进度，本岛和终章用本人已合并的点数。
func map_standard_progress() -> Dictionary:
	if not host_progress.is_empty():
		return host_progress.duplicate()
	return standard_progress(int(progress.parameter.get("standardProgressPoints", 0)))


func on_island_map() -> bool:
	return is_island_map(int(progress["mapId"]))


## 镜头、野怪、NPC 和手动保存只需判断事件是否空闲，不为逐帧查询复制整份进度。
func is_event_idle() -> bool:
	return not running and _pending.is_empty() and _motions.is_empty() and progress["cursor"] == 0


func stable_state() -> Dictionary:
	if not is_event_idle():
		return {}
	return save_snapshot()


## 剧情选项和岛上战后结算可在事件中取现场副本；手动存档必须经 stable_state。
func save_snapshot() -> Dictionary:
	var state := progress.duplicate(true)
	for actor: Dictionary in state.actors:
		actor.erase("wild")
	return state


# ---- 对外门面：表现层与测试只调这一段 ----

func apply_battle_settlement(settlement: RefCounted) -> Dictionary:
	return _battle.apply_battle_settlement(settlement)


func box_opened(map_id: int) -> bool:
	return _inventory.box_opened(map_id)


func buy_item(item_id: int, quantity: int) -> String:
	return _inventory.buy_item(item_id, quantity)


func cancel_move(id: int) -> bool:
	return _events.cancel_move(id)


func commit_mix(first: int, second: int, stone_id: int, child: Dictionary) -> bool:
	return _party.commit_mix(first, second, stone_id, child)


func capture_monster(record: Dictionary) -> MonsterAcquisition.Outcome:
	return _party.capture_monster(record)


func complete_battle(id: int, settlement: RefCounted = null) -> bool:
	return _battle.complete_battle(id, settlement)


func complete_camera(id: int) -> bool:
	return _events.complete_camera(id)


func complete_effect(id: int) -> bool:
	return _events.complete_effect(id)


func complete_scene_segment(id: int) -> bool:
	return _events.complete_scene_segment(id)


func complete_story_choice(id: int, index: int) -> bool:
	return _events.complete_story_choice(id, index)


func update_motion_position(id: int, position: Vector2) -> bool:
	return _events.update_motion_position(id, position)


func complete_mastery(id: int, index: int) -> bool:
	return _party.complete_mastery(id, index)


func consume_item(item_id: int, quantity: int) -> bool:
	return _inventory.consume_item(item_id, quantity)


func consume_items(items: Dictionary[int, int]) -> bool:
	return _inventory.consume_items(items)


func current_music_id(context := StoryMusic.Context.MAP) -> int:
	if _provider == null or not _provider.has_method("load_music_rules"):
		push_error("资源接口缺少 load_music_rules")
		return 0
	return StoryMusic.current_music_id(progress, map, _step_index_idle,
		_provider.load_music_rules(), context)


func battle_music_id() -> int:
	# 联网对局只借用存档组队，不执行存档里的地图事件。
	var event_track := StoryMusic.event_music_id(progress, not _initialized or _step_index_idle)
	if event_track > 0:
		return event_track
	if _provider == null or not _provider.has_method("load_music_rules"):
		push_error("资源接口缺少 load_music_rules")
		return 0
	return StoryMusic.battle_music_id(combat.kind, _provider.load_music_rules())


## 剧情只请求当前事件或地图曲。对话和服务页的交接由野外场景统一处理。
func _refresh_music() -> void:
	var id := current_music_id()
	if id > 0:
		_emit("music", {"track": id})


## `Evt_stdPROC:473-476` 与 `Evt_stdINIT:42` 写事件曲；清除后回到地图默认曲。
func _set_event_music_track(track: int) -> void:
	progress[MUSIC_TRACK_KEY] = track
	_refresh_music()


func event_drop_for(species: int) -> int:
	return _events.event_drop_for(species)


func event_map_objects() -> Array:
	return _map_state.event_map_objects()


func event_step() -> Dictionary:
	return _events.event_step()


func gather_item(item_id: int, quantity: int) -> int:
	return _inventory.gather_item(item_id, quantity)


func grant_quest_reward(model: RefCounted) -> Dictionary:
	return _quests.grant_quest_reward(model)


func inn_rest() -> String:
	return _inventory.inn_rest()


func network_buy_item(item_id: int, quantity: int) -> int:
	return _inventory.network_buy_item(item_id, quantity)


func objects_paused() -> bool:
	return _map_state.objects_paused()


func open_box(map_id: int, interior: bool) -> Dictionary:
	return _inventory.open_box(map_id, interior)


func draw_box_drop(interior: bool) -> Dictionary:
	return _inventory.draw_box_drop(interior)


func apply_box_drop(map_id: int, drop: Dictionary) -> Dictionary:
	return _inventory.apply_box_drop(map_id, drop)


func pump() -> void:
	_events.pump()


func quest_log() -> QuestLog:
	return _quests.quest_log()


func main_quest_count() -> int:
	return _quests.main_quest_count()


func refresh_quest_goal(quest_id: int) -> void:
	_quests.refresh_quest_goal(quest_id)


func remove_actor(actor_id: int) -> bool:
	return _actor_pool.remove_actor(actor_id)


func respawn_wild(spawn_index: int) -> bool:
	return _actor_pool.respawn_wild(spawn_index)


func restore_downed_monsters() -> int:
	return _party.restore_downed_monsters()


func return_mastery() -> bool:
	return _party.return_mastery()


func sell_item(item_id: int, quantity: int) -> String:
	return _inventory.sell_item(item_id, quantity)


func tile_blocked(x: int, y: int) -> bool:
	return _map_state.tile_blocked(x, y)


func move_rects() -> Array:
	return _move_rects.duplicate(true)


func trigger_interaction(id: int) -> bool:
	return _events.trigger_interaction(id)


func _actor(id: int) -> Dictionary:
	return _actor_pool._actor(id)


func _add_battle_drop(item_id: int, count: int) -> bool:
	return _battle._add_battle_drop(item_id, count)


func _add_inventory_item(item_id: int, quantity: int) -> bool:
	return _inventory._add_inventory_item(item_id, quantity)


func _add_inventory_item_status(item_id: int, quantity: int) -> int:
	return _inventory._add_inventory_item_status(item_id, quantity)


func _delete_inventory_item(item_id: int, quantity: int) -> bool:
	return _inventory._delete_inventory_item(item_id, quantity)


func _instruction(opcode: int, p: Array) -> bool:
	return _instructions._instruction(opcode, p)


func _player_level() -> int:
	return _actor_pool._player_level()
