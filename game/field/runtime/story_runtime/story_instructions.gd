extends "res://game/field/runtime/story_runtime/story_rules.gd"

## opcode 指令分派：原生 `Evt_stdPROC` 的 case 表。
## `_instruction()` 只按 opcode 数值顺序把记录转给 `_op_*()`；每条指令的参数解析、校验与
## 副作用都在自己的方法里，语义注释（反编译出处 + 行号）写在那个方法上方。
## 返回值：true = 已执行或已挂起，false = 参数不合法（宿主据此报错并结束事件链）。
## 需要等外部完成的指令不在这里计时：用 `_story._events._gate()／_schedule()` 挂起，
## 由表现层的 `complete_*()` 回来推进（见 `story_events.gd`）。

const STORY_PERFORMANCE_BINDINGS: Resource = preload(
	"res://game/field/runtime/story_performance_host/story_performance_bindings.tres")

var _story

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


func _instruction(opcode: int, p: Array) -> bool:
	match opcode:
		Op.NONE: return _op_none(p)
		Op.JUMP: return _op_jump(p)
		Op.FADE: return _op_fade(p)
		Op.SCREEN_EFFECT: return _op_screen_effect(p)
		Op.NARRATION: return _op_narration(p)
		Op.MAP_FILTER: return _op_map_filter(p)
		Op.FREE_RESOURCE: return _op_free_resource(p)
		Op.PLACE_ACTOR: return _op_place_actor(p)
		Op.REMOVE_ACTOR: return _op_remove_actor(p)
		Op.MOVE_ACTOR: return _op_move_actor(p)
		Op.ACTOR_ANIMATION: return _op_actor_animation(p)
		Op.RELOAD_MAP: return _op_reload_map(p)
		Op.CLEAR_ACTORS: return _op_clear_actors(p)
		Op.WARP_ENABLE: return _op_warp_enable(p)
		Op.LOAD_MAP: return _op_load_map(p)
		Op.WAIT: return _op_wait(p)
		Op.WAIT_ANIMATIONS: return _op_wait_animations(p)
		Op.ADD_ITEM: return _op_add_item(p)
		Op.REMOVE_ITEM: return _op_remove_item(p)
		Op.CAMERA: return _op_camera(p)
		Op.DIALOGUE: return _op_dialogue(p)
		Op.SET_QUEST: return _op_set_quest(p)
		Op.PAUSE_OBJECTS: return _op_pause_objects(p)
		Op.EMOTION: return _op_emotion(p)
		Op.MUSIC: return _op_music(p)
		Op.REFRESH: return _op_refresh(p)
		Op.EVENT_OBJECTS: return _op_event_objects(p)
		Op.MOVE_RECTS: return _op_move_rects(p)
		Op.NPC_RECORDS: return _op_npc_records(p)
		Op.HEAL_PARTY: return _op_heal_party(p)
		Op.INIT_PARAMETERS: return _op_init_parameters(p)
		Op.ADD_MONSTER: return _op_add_monster(p)
		Op.MASTERY_SELECT: return _op_mastery_select(p)
		Op.BATTLE: return _op_battle(p)
		Op.JUMP_AND_SAVE: return _op_jump_and_save(p)
		_:
			push_error("原指令 %d 尚未实现；没有跳过或发放替代奖励" % opcode)
			return false


## 原生把瓦片坐标压进一个整数传：`x * 100 + y`（`Evt_stdPROC` 的各 case 都这么解）。
func _tile_point(packed: Variant) -> Dictionary:
	return {"x": int(packed / 100), "y": packed % 100}


## 0x00 `Op.NONE`：空指令，立即推进下一条。
func _op_none(_p: Array) -> bool:
	return true


## 0x01 `Op.JUMP`：事件号换成 `p[0]`，重新初始化事件链。
func _op_jump(p: Array) -> bool:
	return _story._events._jump_event(p[0])


## 淡至不透明后保持遮盖，后续摆位/移除在遮盖下执行，直到揭幕指令；不能在片段结束时先清空。
## 0x02 `Op.FADE`：选择场景时间轴；方向与填充色都由 `p[0]` 决定（2／4 白色，其余黑色）。
func _op_fade(p: Array) -> bool:
	if p[0] < 0 or p[0] > 5:
		push_error("未确认淡入淡出模式")
		return false
	var animation: StringName = &"fade_zero"
	var start_alpha := 0.0
	var final_alpha := 0.0
	if p[0] in [1, 2]:
		animation = &"fade_in"
		final_alpha = 1.0
	elif p[0] in [3, 4]:
		animation = &"fade_out"
		start_alpha = 1.0
	elif p[0] == 5:
		animation = &"fade_hold"
		start_alpha = 1.0
		final_alpha = 1.0
	var color := 0
	if p[0] in [2, 4]:
		color = 0xffffff
	_story._events._schedule(animation, {
		"kind": "fade",
		"color": color,
		"start_alpha": start_alpha,
		"final_alpha": final_alpha,
	})
	return true


## 0x03 `Op.SCREEN_EFFECT`：画面效果子模式（地图特效／销毁对话窗／抖动／闪光）。
func _op_screen_effect(p: Array) -> bool:
	if p[0] == ScreenEffect.MAP_EFFECT:
		# Evt_stdPROC case 3 子模式 5：match_parameter（p[2]）为 4 时
		# Map_eftSET(1, 3, 0, 0, 1)（整屏黑），其余值 Map_eftReset(1)。原生两种都立即推进。
		_story._map_effect = MapEffectCatalog.from_request(p[2])
		var map_effect_id: int = _story._emit("map-effect", _story._map_effect)
		if MapEffectCatalog.is_graded(int(_story._map_effect["tier"])):
			_story._events._gate("map-effect", map_effect_id)
	elif p[0] == ScreenEffect.CHT_DESTROY:
		# 子模式 6 只写 `EvtData+0x11`（`Evt_stdPROC:120-124`），下一帧
		# `Evt_stdPAINT2:88-92` 读到 1 才 `Evt_chtDESTROY()` 并清 0：销毁的是原版那扇
		# 常驻对话窗，`p[2] == 0` 时连这条也不做；两种取值都立即推进记录。
		# 工程的对话窗随 `Op.DIALOGUE` 的记录建立、那道门一收就拆，没有常驻窗可销毁，
		# 所以这里不画任何东西（曾经误当成全屏黑遮罩，把整段演出压成黑屏）。
		pass
	elif p[0] == ScreenEffect.SHAKE:
		_story._events._schedule(&"shake", {
			"kind": "shake",
			"amplitude": float(p[1]),
		})
	elif p[0] == ScreenEffect.FLASH:
		_story._events._schedule(&"flash", {
			"kind": "flash",
			"color": 0xffffff,
			"start_alpha": 1.0,
		})
	else:
		push_error("原画面效果 %d 的生命周期尚未接通" % p[0])
		return false
	return true


## 0x04 `Op.NARRATION`：全屏字幕，CHT 组的一页，交给表现层按版式排版。
## Evt_scrInit／Evt_scrDRAW：CHT 组的每条记录是一页字幕，按版式全屏居中逐行显示。
## `Evt_scrDRAW:18-35`／`:144-151` 对 1–3 之外的版式号走「`x = 0`、块心 `0`、不设字色」的
## 兜底路径：整块画到屏幕外，但时间轴照常推进，所以这里不拦截、原样交给视图。
func _op_narration(p: Array) -> bool:
	var s: Dictionary = _story.progress
	var narration_source := "evt/evt%04d.cht" % s["eventId"]
	var narration: Dictionary = _story._load("load_dialogue", narration_source)
	var narration_groups: Variant = narration.get("groups")
	if not narration_groups is Array or p[0] < 0 or p[0] >= narration_groups.size() or \
			not narration_groups[p[0]].get("records") is Array or \
			narration_groups[p[0]]["records"].is_empty():
		push_error("CHT 组不存在或为空")
		return false
	_story._events._gate("narration", _story._emit("narration", {"source": narration_source, "group": p[0],
		"placement": p[1], "records": narration_groups[p[0]]["records"]}))
	return true


## 0x05 `Op.MAP_FILTER`：写地图滤镜（1 灰／2 暗），其它取值按无滤镜静默处理。
## Evt_eftSET／Evt_eftRESET：MapData+46 存地图滤镜，0 无、1 灰、2 暗。
## 其它值原样存下，但两个绘制函数都不会动作（Evt_eftSET 没有 else 分支，
## Evt_eftRESET 只在 (+46 − 1) <= 1 时解锁），所以按「无滤镜」静默处理。
func _op_map_filter(p: Array) -> bool:
	_story._map_filter = p[0]
	var filter_mode: int = MapFilter.NONE
	if p[0] in [MapFilter.GRAY, MapFilter.DARK]:
		filter_mode = p[0]
	_story._emit("map-filter", {"mode": filter_mode})
	return true


## 0x06 `Op.FREE_RESOURCE`：空实现，本移植没有常驻图片缓存需要释放。
## Evt_stdPROC case 6：Object_resFREE(资源组, id) 只释放原生图片缓存。
## 本移植的贴图由 AssetCatalog 按需加载，没有对应的常驻缓存可释放。
func _op_free_resource(_p: Array) -> bool:
	return true


## 0x07 `Op.PLACE_ACTOR`：放置／重置演员，写格子位置、朝向、动作，并为 0 号同步主角瓦片。
## 坐标参数为 0 时保留演员的连续位置；中断脚本走位也可能停在格内，
## player 与野外 `_follow_walk_tile()` 一样向下取整，不能把插值坐标写入整数瓦片字段。
func _op_place_actor(p: Array) -> bool:
	var s: Dictionary = _story.progress
	var destination := _tile_point(p[1])
	var id: int = 0
	if p[0] > 1:
		id = p[0]
	var actor: Dictionary = _story._actor_pool._actor(id)
	var binding := _scene_binding(Op.PLACE_ACTOR, id, actor, destination)
	if bool(binding.get("deferred", false)):
		return true
	if bool(binding.get("invalid", false)):
		return false
	_cancel_actor_motion(id)
	var point: Dictionary = destination
	if not binding.is_empty():
		point = binding["source_position"]
	if actor.is_empty():
		actor = _new_actor(id, point["x"], point["y"])
		s["actors"].append(actor)
	if p[1] != 0:
		actor["x"] = point["x"]
		actor["y"] = point["y"]
	# 方向表只有 4 项；越界时原生两次 objDIRECT(0)，direction_flags 与 code 都清零。
	var facing: int = 0
	var facing_code: int = 0
	if p[2] >= 0 and p[2] <= 3:
		facing = PLACE_DIRECTION_FLAGS[p[2]]
		facing_code = PLACE_DIRECTION_CODES[p[2]]
	actor["direction"] = facing
	actor["lastDirection"] = facing_code
	actor["action"] = FieldActorState.Action.IDLE
	actor.erase("animationEndMode")
	if id == 0:
		s["player"] = {"x": floori(float(actor["x"])), "y": floori(float(actor["y"]))}
	_story._actor_pool._actors()
	if not binding.is_empty():
		_start_actor_motion(actor, destination, false, binding)
	return true


## 0x08 `Op.REMOVE_ACTOR`：从对象池移除该演员。
## 原生 `Object_objRemove`：指令与 NPC 专用末帧回调共用同一条移除路径。
func _op_remove_actor(p: Array) -> bool:
	_cancel_actor_motion(int(p[0]))
	_story._actor_pool.remove_actor(p[0])
	return true


## 0x09 `Op.MOVE_ACTOR`：提交移动目标；公共演员组件按起终点选择行走朝向与动作。
func _op_move_actor(p: Array) -> bool:
	var point := _tile_point(p[1])
	var actor: Dictionary = _story._actor_pool._actor(p[0])
	if actor.is_empty():
		return true
	var scene_segment := _scene_binding(Op.MOVE_ACTOR, int(actor.id), actor, point)
	if bool(scene_segment.get("invalid", false)):
		return false
	# 原生 `Object_objARRIVE` 只写对象自己的 start/dest 四个字段，一个对象同时只有
	# 一个移动目标：后一条记录直接覆盖前一条。先取消同一演员的未完成移动，否则
	# 两段目的地会同时生效、把演员拉在原地（`_motions` 永远清不掉）。
	_cancel_actor_motion(int(actor.id))
	if not scene_segment.is_empty():
		_start_actor_motion(actor, point, p[2] > 0, scene_segment)
		return true
	var id: int = _story._emit("move", {
		"actor": actor,
		"destination": point,
		"follow": p[2] > 0,
	})
	_story._motions[id] = {
		"actor": actor,
		"destination": point,
		"follow": p[2] > 0,
	}
	return true


func _cancel_actor_motion(actor_id: int) -> void:
	for motion_id: int in _story._motions.keys():
		var motion: Dictionary = _story._motions[motion_id]
		if int(motion.actor.get("id", -1)) == actor_id:
			_story._events.cancel_move(motion_id)


func _scene_binding(opcode: int, actor_id: int, actor: Dictionary,
		destination: Dictionary) -> Dictionary:
	var binding: Dictionary = STORY_PERFORMANCE_BINDINGS.call(
		"find_binding",
		int(_story.progress.get("mapId", -1)),
		int(_story.progress.get("eventId", -1)),
		int(_story.progress.get("cursor", -1)),
		opcode,
		actor_id,
	)
	if binding.is_empty():
		return {}
	var source_actor := actor
	var source_actor_id := int(binding.get("source_actor_id", -1))
	if source_actor_id >= 0:
		source_actor = _story._actor_pool._actor(source_actor_id)
	var source_tile: Variant = binding.get("source_tile", Vector2i(-1, -1))
	var destination_tile: Variant = binding.get("destination_tile", Vector2i(-1, -1))
	var source_matches := not source_actor.is_empty() and _matches_scene_tile(source_actor, source_tile)
	var destination_matches := _matches_scene_tile(destination, destination_tile)
	if not source_matches and destination_matches and \
			bool(binding.get("wait_for_source_arrival", false)):
		var source_motion_id := _source_arrival_motion_id(source_actor_id, source_tile)
		if source_motion_id != -1:
			_story._events._gate("motion", source_motion_id, 0)
			return {"deferred": true}
	if not source_matches or not destination_matches:
		var actual_source := Vector2(
			float(source_actor.get("x", -1.0)), float(source_actor.get("y", -1.0)))
		var actual_destination := Vector2(
			float(destination.get("x", -1.0)), float(destination.get("y", -1.0)))
		var detail := "剧情场景时间轴与演员起终点不匹配（map=%d event=%d cursor=%d actor=%d " \
			+ "source=%s expected=%s destination=%s expected=%s）"
		push_error(detail % [
				int(_story.progress.get("mapId", -1)),
				int(_story.progress.get("eventId", -1)),
				int(_story.progress.get("cursor", -1)),
				actor_id,
				str(actual_source),
				str(source_tile),
				str(actual_destination),
				str(destination_tile),
			])
		return {"invalid": true}
	binding["source_position"] = {
		"x": float(source_actor["x"]),
		"y": float(source_actor["y"]),
	}
	return binding


func _source_arrival_motion_id(actor_id: int, tile: Variant) -> int:
	for motion_id: int in _story._motions.keys():
		var motion: Dictionary = _story._motions[motion_id]
		var actor: Dictionary = motion.get("actor", {})
		var destination: Dictionary = motion.get("destination", {})
		if int(actor.get("id", -1)) == actor_id and \
				_matches_scene_tile(destination, tile):
			return motion_id
	return -1


func _matches_scene_tile(position: Dictionary, tile: Variant) -> bool:
	if not tile is Vector2i:
		return false
	return is_equal_approx(float(position.get("x", -1.0)), float(tile.x)) and \
		is_equal_approx(float(position.get("y", -1.0)), float(tile.y))


func _start_actor_motion(actor: Dictionary, destination: Dictionary, follow: bool,
		binding: Dictionary) -> void:
	var effect := {
		"actor": actor,
		"destination": destination,
		"follow": follow,
	}
	if binding.has("speed_pixels_per_second"):
		effect["speed_pixels_per_second"] = binding["speed_pixels_per_second"]
	var id: int = _story._emit("move", effect)
	_story._motions[id] = {
		"actor": actor,
		"destination": destination,
		"follow": follow,
	}
	if bool(binding.get("wait_for_arrival", false)):
		_story._events._gate("motion", id, int(binding.get("consumed_records", 1)))


## 0x0A `Op.ACTOR_ANIMATION`：播剧情动作（`100 + p[1]`）并写入末帧结束模式。
func _op_actor_animation(p: Array) -> bool:
	var actor: Dictionary = _story._actor_pool._actor(p[0])
	if actor.is_empty():
		return true
	# `Evt_stdPROC` case 0xA：`Object_objANI(obj, p[1] + 100)` 后把 p[2] 原样写进
	# `animation_end_mode`。`Object_procNEXT` 只有 1（重播）与 2（停末帧）两个分支，
	# 0 走该 resource 的 next 回调而剧情动作 100..199 在回调里同样重播——所以只有 2 会停。
	if p[2] not in [AnimationEndMode.CALLBACK_OR_RESTART, AnimationEndMode.RESTART,
			AnimationEndMode.HOLD_LAST_FRAME]:
		push_error("原 Object_procNEXT 结束模式 %d 不在原生枚举里" % p[2])
		return false
	actor["action"] = SCRIPTED_ANIMATION_FIRST + p[1]
	actor["animationEndMode"] = p[2]
	actor["animationRevision"] = int(actor.get("animationRevision", 0)) + 1
	_story._actor_pool._actors()
	return true


## 0x0B `Op.RELOAD_MAP`：按当前图重建演员池，把地图上的 NPC／物件重新挂出来。
func _op_reload_map(_p: Array) -> bool:
	if not _story._actor_pool._populate():
		return false
	return true


## 0x0C `Op.CLEAR_ACTORS`：清掉除主角外的演员，并通知表现层移除跟随精灵。
func _op_clear_actors(_p: Array) -> bool:
	var s: Dictionary = _story.progress
	s["actors"] = s["actors"].filter(func(a: Dictionary) -> bool: return a["id"] == 0)
	_story._actor_pool._actors()
	# 原生 `Evt_stdPROC:292-293`：opcode 0xC 连跟随对象一起 `Map_summonREMOVE/FREE`，
	# 所以清场之后剧情里一个跟随精灵都不显示，直到下一次地图加载／opcode 0xB 重建。
	_story._emit("summons-removed")
	return true


## 0x0D `Op.WARP_ENABLE`：开／关该图的传送点（`warpEnabled[地图号]`）。
func _op_warp_enable(p: Array) -> bool:
	var s: Dictionary = _story.progress
	s["warpEnabled"][str(p[0])] = (p[1] & 255) == 1
	_story._emit("warp-enabled")
	return true


## 0x0E `Op.LOAD_MAP`：立即换图，重载地图、重建演员、同步主角格位、重算 BGM。
func _op_load_map(p: Array) -> bool:
	var s: Dictionary = _story.progress
	var destination: Dictionary = _story._load("load_map", p[0])
	if destination.is_empty():
		return false
	var population: Dictionary = _story._actor_pool._prepare_population(destination)
	if population.is_empty():
		return false
	_story.map = destination
	s["mapId"] = p[0]
	var hero: Dictionary = _story._actor_pool._actor(0)
	if not hero.is_empty():
		hero["x"] = 246
		hero["y"] = 246
		s["player"] = {"x": 246, "y": 246}
	_story._actor_pool._apply_population(population)
	if p[1] > 0:
		s["warpPassed"][str(p[0])] = true
	_story._emit("map", {"mapId": p[0], "map": _story.map})
	_story._emit("map-name", {"text": _story.map.info.name_text})
	_story._actor_pool._actors()
	# 换图后按新图的组号重算一次 BGM（事件曲在播时不切换，靠曲号去重）。
	_story._refresh_music()
	return true


## 0x0F `Op.WAIT`：等待 `p[0]` 帧或 `p[1]` 秒，可选等待期间整屏填充色。
## `Evt_stdPROC:306-325`：p[0] 帧数优先，其次 p[1] 秒（原生逐帧累加帧间隔到 `1000 * p[1]`）；
## 两者都是 0 时原生就停在等待里（没有按键退出）。p[2] 是等待期间整屏填充色
## （`Evt_stdPAINT2:21-33`，见 `WaitCover`）。
func _op_wait(p: Array) -> bool:
	var animation: StringName = &""
	if p[0] > 0:
		if p[0] > 255:
			push_error("原等待帧数超出场景时间轴支持范围")
			return false
		animation = StringName("wait_frames_%03d" % p[0])
	elif p[1] > 0:
		if p[1] > 255:
			push_error("原等待秒数超出场景时间轴支持范围")
			return false
		animation = StringName("wait_seconds_%03d" % p[1])
	else:
		push_error("原指令 %d 的空等待：原生会一直停在此处且不响应按键" % Op.WAIT)
		return false
	var cover_enabled := false
	var color := 0
	if p[2] == WaitCover.BLACK:
		cover_enabled = true
	elif p[2] == WaitCover.WHITE:
		cover_enabled = true
		color = 0xffffff
	_story._events._schedule(animation, {
		"kind": "wait",
		"cover_enabled": cover_enabled,
		"color": color,
	})
	return true


## 0x10 `Op.WAIT_ANIMATIONS`：挂起直到所有演员播完当前动画。
## 等待所有对象播完当前动画（`animation_id != 0` 即仍在播）。
func _op_wait_animations(_p: Array) -> bool:
	_story._events._gate("animations")
	return true


## 0x11 `Op.ADD_ITEM`：入包（数量取 `p[1]`）。
func _op_add_item(p: Array) -> bool:
	return _story._inventory._add_inventory_item(p[0], p[1])


## 0x12 `Op.REMOVE_ITEM`：扣道具（数量取 `p[1]`）。
func _op_remove_item(p: Array) -> bool:
	return _story._inventory._delete_inventory_item(p[0], p[1])


## 0x13 `Op.CAMERA`：设置镜头目标与模式；模式 2–4 挂起等镜头收敛。
## `Evt_stdPROC` case 0x13 → `Evt_camSET(x, y, 0, p[1])`：`p[0]` 是
## `瓦片 x * 100 + 瓦片 y`，`p[1]` 是 `CameraMode` 的模式号（不是帧数）。
func _op_camera(p: Array) -> bool:
	var s: Dictionary = _story.progress
	var camera_mode: int = p[1]
	if camera_mode > CameraMode.HALF_CONVERGE:
		# 原生 `Map_posFOCUS` 只认 1–4，其余取值两支都不置 `+32`，事件永远停在这一条。
		push_error("原指令 %d 的镜头模式 %d 在原版里永不释放" % [Op.CAMERA, camera_mode])
		return false
	if camera_mode <= CameraMode.FOLLOW:
		s["camera"] = null
	else:
		s["camera"] = _tile_point(p[0])
	if camera_mode <= CameraMode.INSTANT:
		# `n2 <= 0`（回到跟随）与 `n2 == 1`（当场 `Map_posFOCUS` 定位）都把 `+32` 置 1，
		# 所以这两条路径一步到位、不等待。
		var position: Variant = s["camera"]
		if position == null:
			position = s["player"]
		_story._emit("focus", {"position": position})
	else:
		# 模式 2／3／4 只写 `+10`／`+14`／`+26`，`+32` 留给逐帧回调；
		# 收敛判定要用视口与地图尺寸，只有 field 侧知道，所以由它回调 `complete_camera`。
		_story._events._gate("camera", _story._emit("camera-pan",
			{"position": s["camera"], "mode": camera_mode}))
	return true


## 0x14 `Op.DIALOGUE`：开对话窗，内容是 CHT 组的一页记录。
func _op_dialogue(p: Array) -> bool:
	var s: Dictionary = _story.progress
	var source := "evt/evt%04d.cht" % s["eventId"]
	var document: Dictionary = _story._load("load_dialogue", source)
	var groups: Variant = document.get("groups")
	# Native 0x804e8..0x804fa; also preserved by qst.validate_links.
	var group: int = p[0]
	if s["eventId"] == 2 and p[0] == 41:
		group = 42
	if not groups is Array or group < 0 or group >= groups.size() or \
			not groups[group].get("records") is Array or groups[group]["records"].is_empty():
		push_error("CHT 组不存在或为空")
		return false
	_story._events._gate("dialogue", _story._emit("dialogue", {"source": source, "group": group,
		"records": groups[group]["records"]}))
	return true


## 0x15 `Op.SET_QUEST`：设当前任务并推「接受」提示。
func _op_set_quest(p: Array) -> bool:
	var s: Dictionary = _story.progress
	s["quest"] = p[0]
	# 原生 `Evt_stdPROC@0x7EC3C:459-462`（case 0x15）：`Evt_stdQUEST(p)` 与
	# `ParamData.current_quest_progress = 0` 之后推 `Evt_msgSET(current_quest_text_resource, -1, 0)`，
	# 也就是 `Game_infoInit(0x94, "#C5"+任务标题+"(接受)")`（`Evt_msgSET@0x7CFC8:14-32`）。
	if p[0] >= 0:
		_story._quests.announce_event_accepted(p[0])
	return true


## 0x16 `Op.PAUSE_OBJECTS`：冻结／恢复整个对象池的逐帧推进（只有 1 冻结）。
## （`Evt_stdPROC:465`）：`EvtData+0x28`（`pause_objects`）整字节写入 `p[0]`，
## 立即推进下一条。消费点 `Object_procRUN:13` 是 `!= 1` 比较，所以只有恰好 1 冻结整个
## 对象池的逐帧推进，0 与其它取值都是恢复。
func _op_pause_objects(p: Array) -> bool:
	_story._map_state._set_pause_objects(p[0])
	return true


## 0x17 `Op.EMOTION`：给演员加情绪气泡。
func _op_emotion(p: Array) -> bool:
	var actor: Dictionary = _story._actor_pool._actor(p[0])
	if not actor.is_empty():
		_story._actor_pool._set_emotion(actor, p[1], p[2])
		_story._actor_pool._actors()
	return true


## 0x18 `Op.MUSIC`：写事件曲；与当前曲相同则不动，避免重播。
## （`Evt_stdPROC:473-476`）：`EvtData+0x4C`（`event_music_track`）与 `p[0]`
## 不同才写入并 `EFC_mdaFreeALL()`，所以同一首重复发指令不会重播。
func _op_music(p: Array) -> bool:
	var s: Dictionary = _story.progress
	if s[MUSIC_TRACK_KEY] != p[0]:
		_story._set_event_music_track(p[0])
	return true


## 0x19 `Op.REFRESH`：通知表现层重画一次。
func _op_refresh(_p: Array) -> bool:
	_story._emit("changed")
	return true


## `Evt_stdPROC` case 0x1A 只增删事件物件表，换图时 `Map_objCREATE` 才读取该表。
func _op_event_objects(p: Array) -> bool:
	if not _story._map_state._event_object_update(p):
		return false
	return true


## 0x1B `Op.MOVE_RECTS`：增删通行矩形表。
func _op_move_rects(p: Array) -> bool:
	if not _story._map_state._move_rect_update(p):
		return false
	_story._emit("map-collision", {"rects": _story.move_rects()})
	return true


## 0x1C `Op.NPC_RECORDS`：增删事件 NPC 记录表并通知表现层重挂演员。
## 事件 NPC 记录表（map_id、tile_x、tile_y、npc、direction_code），p[4] 非 0 时删除匹配项。
func _op_npc_records(p: Array) -> bool:
	if not _story._map_state._npc_record_update(p):
		return false
	_story._emit("actors")
	return true


## 0x1D `Op.HEAL_PARTY`：按百分比补出战队员的 HP／SP（只补当前值）。
func _op_heal_party(p: Array) -> bool:
	if not _story._party._heal_party(p[0], p[1]):
		return false
	return true


## 0x1E `Op.INIT_PARAMETERS`：新周目参数初始化，重建 `parameter`、清背包与队伍。
## `Param_stdInit` 只写金钱、能力、进度这几项，**不碰** `warp_saved_*`
## （那三项的初值来自 `Param_saveINIT` 的 memset 0），所以这里沿用已记录的上船位置。
func _op_init_parameters(p: Array) -> bool:
	var s: Dictionary = _story.progress
	var previous: Dictionary = {}
	if s["parameter"] is Dictionary:
		previous = s["parameter"]
	s["parameter"] = {"identity": p[0], "level": p[1], "moneyBalance": 0,
		"standardProgressPoints": 0, PREFERRED_MASTERY_KEY: _story._roll(MonsterAttribute.COUNT),
		EXP_BONUS_KEY: 0,
		"development": initial_development(),
		"warp_saved_map_id": int(previous.get("warp_saved_map_id", WARP_SAVED_MAP_INITIAL)),
		"warp_saved_tile_x": int(previous.get("warp_saved_tile_x", WARP_SAVED_TILE_INITIAL)),
		"warp_saved_tile_y": int(previous.get("warp_saved_tile_y", WARP_SAVED_TILE_INITIAL))}
	# 同一条 `Param_stdInit` 调用也把第三参数写进 `guild_code_bits`（0x98172），
	# 所以公会码跟着重置（`events.tres` 的两处用法是 (0, 1, 99) 与 (1, 78, 1)）。
	s["guildCode"] = p[2]
	s["inventory"] = {}
	s["monsters"] = []
	s.erase("partyOrder")
	return true


## 0x1F `Op.ADD_MONSTER`：事件送一只精灵，入包、清点任务、再入出战队伍。
func _op_add_monster(p: Array) -> bool:
	var s: Dictionary = _story.progress
	var catalog: GameplayData = _story._gameplay()
	if catalog == null or catalog.monster(int(p[0])) == null:
		push_error("缺少原物种 %d" % p[0])
		return false
	if s["monsters"].size() >= SaveData.monster_capacity(s):
		push_error("原怪物背包已满")
		return false
	# 同一支 `Ball_stdSet`：`feel_value` 与 `brain_current` 都传 0、`food_value` 写死 100、
	# `brain_limit` 写死 99（`Evt_stdPROC` 的 0x1F 分支）。
	if not _story._party._add_monster(catalog, {"species": p[0], "level": p[1],
		"nativeArguments": p.duplicate(), "nickname": MonsterTraits.roll_nickname(_story._roll), "experience": 0,
		"feel": 0, "food": MonsterState.FOOD_MAX,
		"brainCurrent": MonsterTraits.BRAIN_CURRENT_INITIAL, "brainLimit": MonsterTraits.BRAIN_LIMIT}):
		return false
	# 原生 `Evt_stdPROC:1079-1081`：入包后再 `Ball_stdPartyOn`——第 3 个出战位
	# 已占时先把 0 号踢下去。新手教程那三只临时精灵就是靠这一步顶满出战队伍。
	_story._party._join_party(s, s["monsters"].size() - 1)
	return true


## 0x20 `Op.MASTERY_SELECT`：初始精灵选择门，先六个流派，再所选流派的五只。
## Field_Basic_Capture() → GameCanvas_SetNext(GAME_STATE_CHARACTER_SELECT_15)
## → 状态 16。两级都在这道门里：先六个流派候选，再所选流派的五只初始精灵。
func _op_mastery_select(_p: Array) -> bool:
	_story._mastery_stage = MasteryStage.MASTERY
	_story._events._gate("mastery", _story._emit("mastery-select", {"species": mastery_species_choices(),
		"stage": _story._mastery_stage}))
	return true


## 0x21 `Op.BATTLE`：开战斗并挂起，等表现层跑完回调 `complete_battle`。
func _op_battle(p: Array) -> bool:
	return _story._battle._start_battle(p[0])


## 0x22 `Op.JUMP_AND_SAVE`：跳事件并立即存档。
## Heroine_Select 之后 Evt_stdINIT(选中 ? p[1] : p[0]) 并立即存档。
## 本移植没有 heroine 数据，按「未选择」走 p[0]，不伪造 p[1] 分支。
func _op_jump_and_save(p: Array) -> bool:
	if not _story._events._jump_event(p[0]):
		return false
	var snapshot: Dictionary = _story.progress.duplicate(true)
	for actor: Dictionary in snapshot.actors:
		actor.erase("wild")
	_story._emit("save", {"progress": snapshot})
	return true
