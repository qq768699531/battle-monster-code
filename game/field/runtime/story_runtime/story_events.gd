extends "res://game/field/runtime/story_runtime/story_rules.gd"

## 事件链状态机：触发条件判定、记录推进、等待／挂起与效果完成。
## 链路：`pump()` 读当前记录 → `_trigger()` 判首记录 → 指令分派 → `_schedule()` 挂起 →
## 外部 `complete_*()` → `_finish_pending()` → 下一条记录。
## 时间轨道由 `StoryPerformanceHost` 的 AnimationPlayer 推进；本模块只等待它的完成信号。
## 状态（`_pending／_motions／_opcode／_step_index_idle`）留在宿主，本模块只改它。

var _story

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


func _trigger(opcode: int, p: Array) -> bool:
	match opcode:
		Trigger.ALWAYS: return true
		Trigger.MAP: return _story.progress["mapId"] == p[0]
		# 2：同图且没有任何怪物对象（`Object_objFIND(2, -1) == nullptr`）。
		Trigger.MAP_WITHOUT_MONSTER: return _story.progress["mapId"] == p[0] and not _monster_present()
		# 3：持有物品达到数量；同时把这那次判定记成当前任务进度。
		Trigger.ITEM_COUNT: return _item_condition(p)
		# 4：玩家在同图的可交互对象上按下确定（Event_stdSET(4, 定义号) 的锁存）。
		Trigger.INTERACT_LATCH: return _story._trigger_latch
		Trigger.RECT: return _point_in_trigger_rect(p)
		# 6：在区域里做过动作（动画 3／4）并已停下。
		Trigger.AREA_ACTION: return _area_action_trigger(p)
		Trigger.BATTLE_RETURNED, Trigger.BATTLE_RETURNED_ALT: return _story._battle_returned
		Trigger.LEVEL: return _story.progress["parameter"]["level"] >= p[0]
		# 原生 `Evt_stdIsPROC:93-94` 对 10 以上一律返回 0（永不触发），本工程按「未接通的触发器」报错；
		# 出货数据里首记录只出现 0–9，所以这条分支不可达（见 wiki\event\event-chain-audit.md 取值表）。
		_: push_error("尚未接通原触发器 %d" % opcode)
	return false


func _monster_present() -> bool:
	for actor: Dictionary in _story.progress["actors"]:
		if actor.has("species"):
			return true
	return false


func _item_condition(p: Array) -> bool:
	var required: int = p[1]
	var count := SaveData.item_count(_story.progress, p[0])
	_story.quest_progress = count
	if count < required:
		return false
	_story.quest_progress = required
	return true


## 区域触发使用主角脚点，而不是只在跨格时更新的存档坐标。
func _point_in_trigger_rect(p: Array) -> bool:
	if _story.progress["mapId"] != p[0]:
		return false
	var hero: Dictionary = _story._actor_pool._actor(0)
	if hero.is_empty():
		return false
	var x: float = float(hero["x"]) + 0.5
	var y: float = float(hero["y"]) + 0.5
	var left: int = int(p[1] / 100)
	var top: int = p[1] % 100
	return x >= left and y >= top and x < left + int(p[2] / 100) and y < top + p[2] % 100


## `Evt_stdIsPROC` 的 case 6：英雄脚点 24×24 与区域矩形相交，
## 期间出现过动画 3／4（调查动作）就锁存，等动画回到 0 时再放行。
func _area_action_trigger(p: Array) -> bool:
	if not _hero_in_area(p):
		return false
	var hero: Dictionary = _story._actor_pool._actor(0)
	var action := int(hero.get("action", 0))
	if action != 0:
		if action in [3, 4]:
			_story._trigger_latch = true
		return false
	return _story._trigger_latch


## 触发 6 的区域判定：同图、主角脚点 24×24 与记录给的矩形相交（`Evt_stdIsPROC:61-70`）。
## `p[1]` = 瓦片x×100 + 瓦片y，`p[2]` = 宽×100 + 高。
func _hero_in_area(p: Array) -> bool:
	if p.size() < 3 or _story.progress["mapId"] != p[0]:
		return false
	var hero: Dictionary = _story._actor_pool._actor(0)
	if hero.is_empty():
		return false
	var area_x := int(p[1]) / 100 * 16
	var area_y := int(p[1]) % 100 * 16
	var area_w := int(p[2]) / 100 * 16
	var area_h := int(p[2]) % 100 * 16
	var hero_x := float(hero["x"]) * 16.0 + 8.0
	var hero_y := float(hero["y"]) * 16.0 + 8.0
	return not (hero_x + 12.0 < area_x or hero_x - 12.0 > area_x + area_w or
		hero_y + 12.0 < area_y or hero_y - 12.0 > area_y + area_h)


func _records(id: int) -> Array:
	var event: Dictionary = _story._load("load_event", id)
	if not event.get("trigger") is Dictionary or not event.get("actions") is Array:
		push_error("剧情事件缺少触发条件或动作")
		return []
	var trigger: Dictionary = _decode_step(event["trigger"], Trigger)
	if trigger.is_empty():
		return []
	var records: Array = [trigger]
	for index: int in event["actions"].size():
		if not event["actions"][index] is Dictionary:
			push_error("剧情事件包含不支持或损坏的步骤")
			return []
		var step: Dictionary = _decode_step(event["actions"][index], Op)
		if step.is_empty():
			return []
		records.append(step)
	return records


func _decode_step(value: Dictionary, kinds: Dictionary) -> Dictionary:
	if not value.get("kind") is String or \
			not kinds.has(value["kind"]) or not _integer_array(value.get("arguments"), 5):
		push_error("剧情事件包含不支持或损坏的步骤")
		return {}
	return {"kind": kinds[value["kind"]], "arguments": value["arguments"]}


func _next_event() -> bool:
	# `Evt_stdNEXT:10-14`：步号跨过末尾时把后继号按「当前事件号 + 1」交给 `Evt_stdINIT`。
	var successor: int = _story.progress["eventId"] + 1
	if not _story._has_event(successor):
		_end_chain(successor)
		# Evt_stdNEXT:16–24 后继无事件且任务已清除，按当前开放状态重建传送点。
		_story._instruction(Op.REFRESH, [])
		return true
	var next := _records(successor)
	if next.is_empty():
		return false
	_story.progress["eventId"] = successor
	_story.progress["cursor"] = 0
	_story.progress["camera"] = null
	_story._trigger_latch = false
	_story._map_state._reset_map_filter()
	_story._map_state._reset_map_effect()
	_story._emit("dialogue-backdrop", {"enabled": false})
	_story._emit("focus", {"position": _story.progress["player"]})
	_story._emit("cover", {"enabled": false})
	if next[0]["kind"] != Trigger.ALWAYS:
		_story._set_event_music_track(MUSIC_TRACK_CLEARED)
	else:
		# 新事件停在触发器上（`step_index = 0`）：曲目回本图默认曲，事件曲字段留着不动。
		_story._refresh_music()
	_story.trace.append("Evt_stdNEXT→evt%d" % _story.progress["eventId"])
	return true


## 事件链的末端：`Evt_stdNEXT:14` 的后继号在事件表里不存在时，原生照样把它写进
## `ParamData.current_event_resource_id`（`Evt_stdINIT:14`），然后由那次 INIT 的
## `Evt_stdSTYLE` 失败落到 `step_index = -1`。工程沿用同一份状态（`eventId` 前进到不存在的号），
## 并用 `_step_index_idle` 表达「没有事件在跑」；清掉待办效果相当于 INIT 里的
## `Evt_stdDESTROY(0)`、`Map_eftReset`／`Map_eftVIBRATE(0, 0)`。
func _end_chain(id: int) -> void:
	_story.progress["eventId"] = id
	_story.progress["cursor"] = 0
	_story.progress["camera"] = null
	if _story._pending.get("kind") == "timeline":
		_story._emit("timeline-cancel", {
			"timeline_id": int(_story._pending.get("id", -1)),
		})
	_story._pending.clear()
	for motion_id: int in _story._motions.keys():
		cancel_move(motion_id)
	_story._trigger_latch = false
	_story._battle_returned = false
	_story._map_state._reset_map_filter()
	_story._map_state._reset_map_effect()
	_story._emit("dialogue-backdrop", {"enabled": false})
	# INIT 把 `MapData.reserved_0x126` 那组镜头字段清零，镜头回到跟随英雄。
	_story._emit("focus", {"position": _story.progress["player"]})
	_story._mark_step_idle(id)
	# 链结束＝`step_index` 变回非执行态：曲目回到本图默认曲（`GameCanvas_mdaPlay:110`）。
	_story._refresh_music()


func _jump_event(id: int) -> bool:
	# Evt_stdPROC..0x7f8a0 calls INIT(p0), returns 1 without NEXT.
	# INIT resets cursor/trigger flags and field effects, not the map.
	if not _uint(id):
		push_error("原跳转事件 ID 无效")
		return false
	# 跳转分支也是 `Evt_stdINIT(p0)`：目标事件不存在时同样落到 `step_index = -1` 的安静收尾
	# （跳转本身成立，只是目标没有步可以跑），所以按成功返回、由 `pump` 的 idle 判断收手。
	if not _story._has_event(id):
		_end_chain(id)
		return true
	var records := _records(id)
	if records.is_empty():
		return false
	if not records[0] is Dictionary or not records[0].get("kind") is int or \
			not _integer_array(records[0].get("arguments"), 5):
		push_error("原跳转事件触发器构造输入损坏")
		return false
	_story._step_index_idle = false
	_story.progress["eventId"] = id
	_story.progress["cursor"] = 0
	_story.progress["camera"] = null
	_story._battle_returned = false
	_story._trigger_latch = false
	_story._map_state._reset_map_filter()
	_story._map_state._reset_map_effect()
	_story._emit("dialogue-backdrop", {"enabled": false})
	_story._emit("focus", {"position": _story.progress["player"]})
	_story._emit("cover", {"enabled": false})
	_story._emit("shake", {"x": 0, "y": 0})
	_story._emit("fade", {"color": 0, "alpha": 0.0})
	if records[0]["kind"] != Trigger.ALWAYS:
		_story._set_event_music_track(MUSIC_TRACK_CLEARED)
	else:
		# 跳转目标停在触发器上（`step_index = 0`）：曲目回本图默认曲。
		_story._refresh_music()
	_story.trace.append("Evt_stdINIT→evt%d" % id)
	return true


func pump() -> void:
	if _story.running or _story.paused or _story._disposed or not _story._initialized or \
			_story._step_index_idle:
		return
	if not _story._pending.is_empty():
		# case 0x10：每帧检查对象动画是否播完；还有在播的就继续等。
		if _story._pending.get("kind") != "animations" or _story._actor_pool._actors_animating():
			return
		_finish_pending()
		return
	_story.running = true
	for _budget in range(500):
		# `Evt_stdPROC:92`：`step_index` 是无效值（−1）时每帧直接返回 0，不再碰事件资源。
		if _story._step_index_idle:
			break
		var records: Array = _records(_story.progress["eventId"])
		if records.is_empty():
			break
		if _story.progress["cursor"] >= records.size():
			if not _next_event():
				break
			continue
		var record: Dictionary = records[_story.progress["cursor"]]
		if not record.get("kind") is int or not _integer_array(record.get("arguments"), 5):
			push_error("原事件构造输入损坏")
			break
		var opcode: int = record["kind"]
		_story._opcode = opcode
		_story.message = "evt%d #%d opcode %d" % [_story.progress["eventId"], _story.progress["cursor"], opcode]
		if _story.progress["cursor"] == 0:
			if not _trigger(opcode, record["arguments"]):
				_story.message += " · 等待原触发条件"
				break
			# 原生 `Evt_stdPROC` 在 `Evt_stdSTYLE` 之后立刻把「已打回来」标志清 0：
			# 这个标志只服务于一次触发器 7／8 的判定，不能留到后面的事件。
			_story._battle_returned = false
			_story.progress["cursor"] += 1
			# 步号从 0 进入执行态后，保留的事件曲重新生效，后续同号 MUSIC 不会再次写入。
			if int(_story.progress[MUSIC_TRACK_KEY]) > 0:
				_story._refresh_music()
		else:
			var event_id: int = _story.progress["eventId"]
			var cursor: int = _story.progress["cursor"]
			if not _story._instructions._instruction(opcode, record["arguments"]):
				push_error("剧情指令执行失败：事件 %d、步骤 %d" % [event_id, cursor])
				break
			if not _story._pending.is_empty():
				break
			if opcode not in [Op.JUMP, Op.BATTLE, Op.CHOOSE_AND_SAVE]:
				_story.progress["cursor"] += 1
			_record_trace(event_id, cursor, opcode)
	_story.running = false


func _record_trace(event_id: int, cursor: int, opcode: int) -> void:
	_story.trace.append("evt%d#%d:%d" % [event_id, cursor, opcode])
	if _story.trace.size() > 160:
		_story.trace.pop_front()


func _gate(kind: String, id: int = -1, consumed_records: int = 1) -> void:
	_story._pending = {"kind": kind, "id": id, "eventId": _story.progress["eventId"],
		"cursor": _story.progress["cursor"], "opcode": _story._opcode,
		"consumed_records": consumed_records}


func _finish_pending() -> void:
	var previous: Dictionary = _story._pending
	_story._pending = {}
	var consumed_records := int(previous.get("consumed_records", 1))
	if previous["kind"] != "battle":
		_story.progress["cursor"] += consumed_records
	if consumed_records > 0:
		_record_trace(previous["eventId"], previous["cursor"], previous["opcode"])
	pump()


func _schedule(animation: StringName, data: Dictionary) -> void:
	var effect_id: int = _story._emit("timeline", {
		"animation": animation,
		"data": data,
	})
	_gate("timeline", effect_id)


func complete_effect(id: int) -> bool:
	if _story._disposed:
		return false
	if _story._motions.has(id):
		var motion: Dictionary = _story._motions[id]
		_story._motions.erase(id)
		var actor: Dictionary = motion["actor"]
		if actor["x"] != motion["destination"]["x"]:
			actor["x"] = motion["destination"]["x"]
		if actor["y"] != motion["destination"]["y"]:
			actor["y"] = motion["destination"]["y"]
		actor["action"] = FieldActorState.Action.IDLE
		if actor["id"] == 0:
			_story.progress["player"] = motion["destination"].duplicate()
		_story._actor_pool._actors()
		if _story._pending.get("kind") == "motion" and _story._pending.get("id") == id:
			_finish_pending()
		return true
	if _story._pending.get("id") == id and _story._pending.get("kind") in ["dialogue", "narration", "map-effect"]:
		_finish_pending()
		return true
	return false


func update_motion_position(id: int, position: Vector2) -> bool:
	if _story._disposed or not _story._motions.has(id):
		return false
	var actor: Dictionary = _story._motions[id]["actor"]
	actor["x"] = position.x
	actor["y"] = position.y
	_story._actor_pool._actors()
	return true


func complete_scene_segment(id: int) -> bool:
	if _story._disposed or _story._pending.get("kind") != "timeline" or \
			_story._pending.get("id") != id:
		return false
	_finish_pending()
	return true


func complete_story_choice(id: int, index: int) -> bool:
	if _story._disposed or _story._pending.get("kind") != "story-choice" or \
			_story._pending.get("id") != id or index not in [0, 1]:
		return false
	var targets: Array = _story._pending["targets"]
	if not _jump_event(int(targets[index])):
		return false
	_story._pending.clear()
	_story._emit("save", {"progress": _story.save_snapshot()})
	pump()
	return true


## 镜头推进到位：原生 `Map_posFOCUS` 把 `+32` 置 1 后，`Evt_stdPROC`
## 的 case 0x13 才会 `goto LABEL_7` 继续下一条。几何推进在 field 侧（它才有视口与地图尺寸）。
func complete_camera(id: int) -> bool:
	if _story._disposed or _story._pending.get("kind") != "camera" or \
			_story._pending.get("id") != id:
		return false
	_finish_pending()
	return true


func cancel_move(id: int) -> bool:
	# Map replacement disposes the old view's non-blocking movement. Do not
	# commit its old-map destination over a subsequent teleport/new-map pose.
	if _story._disposed or not _story._motions.has(id):
		return false
	var waiting_for_arrival: bool = _story._pending.get("kind") == "motion" and \
		_story._pending.get("id") == id
	if waiting_for_arrival:
		push_error("剧情等待到达的演员移动被中断。")
		return false
	_story._motions.erase(id)
	# 同批次尚未交给表现层的移动直接撤销；跟随镜头是独立副作用，须保留原顺序。
	for index in range(_story._effects.size()):
		var effect: Dictionary = _story._effects[index]
		if int(effect.id) != id:
			continue
		if bool(effect.follow):
			effect.kind = "move-camera"
		else:
			_story._effects.remove_at(index)
		break
	_story._emit("move-cancel", {"motion_id": id})
	return true


## 原生 `Evt_stdSET(3, 物种)`（`Battle_Win_SetResult` 每个敌人调一次）：当前事件还在等待
## 触发器 3、条件物品不足、物种匹配、`rand()%100 < 概率` 时，把该条件物品当战利品掉一件。
## 返回物品 id，-1 表示这次不掉。
func event_drop_for(species: int) -> int:
	if _story._disposed or _story._step_index_idle or int(_story.progress["cursor"]) != 0:
		return -1
	var records: Array = _records(int(_story.progress["eventId"]))
	if records.is_empty():
		return -1
	var trigger: Dictionary = records[0]
	if int(trigger["kind"]) != Trigger.ITEM_COUNT:
		return -1
	var p: Array = trigger["arguments"]
	# Evt_stdSET:18 匹配基础物种，双方均去掉千位前缀。
	if int(p[2]) % 1000 != species % 1000:
		return -1
	if SaveData.item_count(_story.progress, p[0]) >= p[1]:
		return -1
	if _story._roll(100) >= p[3]:
		return -1
	return p[0]


## 当前事件步的两个原生字段：`Evt_stdSTYLE:32` 写 `EvtData.step_kind`、`:36` 写
## `EvtData.item_condition_parameter`，都按 `step_index` 从记录里取。`kind` 是记录首字节
## （停在首记录＝`Trigger`，执行指令＝`Op`），`parameter` 是其后第一个 int16——触发器 4 与
## `Qst_icoGET:17` 都把它当交互号／NPC 号。`index` 见上面两个常量。
func event_step() -> Dictionary:
	var index := STEP_INDEX_ENDED
	if not _story._step_index_idle:
		index = int(_story.progress["cursor"])
	var step := {"index": index, "kind": Trigger.ALWAYS, "parameter": 0}
	if index == STEP_INDEX_ENDED:
		return step
	var records: Array = _records(int(_story.progress["eventId"]))
	if index >= records.size():
		return step
	var record: Dictionary = records[index]
	if not record.get("kind") is int or not _integer_array(record.get("arguments"), 5):
		push_error("原事件构造输入损坏")
		return step
	step["kind"] = int(record["kind"])
	step["parameter"] = int(record["arguments"][0])
	return step


## 触发 4 的锁存入口：玩家在可交互对象上按确定（`Evt_stdSET(4, 定义号)`）。
func trigger_interaction(id: int) -> bool:
	if _story._disposed or _story._step_index_idle or not _story._pending.is_empty():
		return false
	if int(_story.progress["cursor"]) != 0:
		return false
	var records: Array = _records(int(_story.progress["eventId"]))
	if records.is_empty():
		return false
	var trigger: Dictionary = records[0]
	if int(trigger["kind"]) != Trigger.INTERACT_LATCH or int(trigger["arguments"][0]) != id:
		return false
	_story._trigger_latch = true
	pump()
	return true
