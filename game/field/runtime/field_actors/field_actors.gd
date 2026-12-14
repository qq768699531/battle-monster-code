extends Node2D

## Scene animation view for actors and MIF objects, sharing native foot ordering.
## Actor dictionaries are retained by reference (including finite emotion state).
## ANI layers support native multiply/screen/lighten; other modes remain reported.
## Optionally set_visible_world_rect(camera_bounds) to freeze offscreen emotions.
## 脚点只在成员／纵坐标变化时排序；位移先合并，到 sync()/advance() 绘制前落地。
## 单帧循环物件保持 present() 摆好的静态姿态；一次性受击仍推进并回报末帧。

const HERO := "hero/h_f_01"
const TILE := 16.0
const ACTOR_SCENE = preload("res://game/field/actors/actor/actor.tscn")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")
# 地图物件只需要绘制体，不需要 actor 场景里的 Emotion（它内部还会再实例化一套 ANI）。
## 地图物件外壳：`Shake` 层承载 Scene 抖动动画，`Shake/Body` 仍是 `actor_layers` 绘制体。
const MAP_OBJECT_SCENE = preload("res://game/field/runtime/map_object/map_object.tscn")
## MIF 物件 `frame_id` 里不走 `% 100` 取图的那几个码：传送门由 `Map_portalCREATE` 单独处理。
const PORTAL_FRAME_IDS := [164, 165]
## 物件绘制锚点按尺寸分档（原生 `Map_objCREATE`）：16×8 与 12×5 两组，其余 8×8。
const WIDE_FRAME_IDS := [152, 153, 154, 155]
## 宝箱物件的两帧：`Map_objCREATE` 按 `Map_boxIsExist(map_id)` 选 176（未开）／177（已开），
## `Field_Basic_mKeyPressed` 的 `Object_objHIT` 命中 176 后调 `Object_objANI(obj, 177)`。
const CHEST_FRAME_CLOSED := 176
const CHEST_FRAME_OPEN := 177
const CHEST_FRAME_IDS := [CHEST_FRAME_CLOSED, CHEST_FRAME_OPEN]
## 公共物件图组的选择器（`obj_f_99`）：动作码 <=99 用本图组对应的 `obj_f_01..07`，其余统一走它。
const COMMON_OBJECT_SELECTOR := 99
## 本图组映射到 `obj_f_01..07` 的有效选择器（其余回落到 `obj_f_00`）。
const GROUP_OBJECT_SELECTORS := [1, 2, 3, 4, 7, COMMON_OBJECT_SELECTOR]
## 公共帧 156–163（`obj_f_99`）的原生绘制序为 -1，其余物件为 0。
const COMMON_BACK_FRAME_FIRST := 156
const COMMON_BACK_FRAME_LAST := 163
## 原生 `Object_procDRAW:165-215` 的遮挡淡出：0 序物件中 `resource_id == 1`（第 0 组，
## 即 `obj/obj_f_01`）且当前动画码 ≤ 14 的树木，在被主角绘制之后又与主角的绘制矩形相交时
## 每帧 +1 档（上限 7），离开后每帧 −1 档；alpha = (256 − 12×档位) / 256。
## 档位存在物件自己的字节里，不写档。
const OCCLUSION_FADE_MAX_STEPS := 7
const OCCLUSION_FADE_ALPHA_STEP := 12
const OCCLUSION_FADE_ACTION_MAX := 14
const TREE_OBJECT_PATH := "obj/obj_f_01"
## 英雄 `action` → 待机／走跑基帧（原生 `Field_Hero_procAction`）：基帧后两帧是「朝上」「朝侧」
## 变体，朝下直接用基帧本身。action 1／6 都是走路，10／11 是剧情用动作。
const HERO_ACTION_BASES := {0: 0, 1: 3, 6: 3, 2: 6, 3: 9, 4: 12, 10: 25, 11: 24}
## 场景帧距就是原生帧距（`FramePacing.NATIVE_FRAME_SECONDS`，50 ms/帧），所以播放倍率恒 1；
## 采集命中帧与物件受击反应读的都是 `metadata/frame_index`，不按动作号补偿。

## NPC 定义的 animation_next 描述原生专用末帧回调；仅 CALLBACK_OR_RESTART 模式读取。
const NEXT_IDLE := -1
const NEXT_HOLD := -2
const NEXT_REMOVE := -3


var _catalog: Object
var _collision_map: BattleMap
var _actors: Dictionary = {}
var _map_objects: Array[Dictionary] = []
var _next_map_object_index: int = 0
var _limits: Array[String] = []
var _visible_world_rect: Variant = null
var _dialogue_speaker := -1
var _story_presentation_active := false
## 原生 `Field_Basic_mRun:24` 的「当前面向对象」：`Object_objNEAR(3, -1, -1, hero.x, hero.y,
## direction_code, 900)` 选出的最近 NPC（30 px 内的朝向上半平面）；名字条与对话目标都读它。
var _facing_id := -1

## 最近一次 `sync()` 的入参：末帧回调要在 `advance()` 里重摆姿态，只能靠这份副本。
var _synced_actors: Array = []
var _bindings: Array = []
## 已播完、等 `advance()` 接手的专用末帧回调（actor id → animation_next 的值）。
var _pending_next: Dictionary = {}
var _feet_dirty := false


signal motion_position_changed(actor_id: int, effect_id: int, position: Vector2)
signal motion_arrived(actor_id: int, effect_id: int)
signal motion_cancelled(actor_id: int, effect_id: int)
signal motion_blocked(actor_id: int, effect_id: int)


func configure(catalog: Object) -> void:
	clear()
	_catalog = catalog


func set_collision_map(map: BattleMap) -> void:
	_collision_map = map
	for view: Dictionary in _actors.values():
		var group: FieldActor = view["group"]
		group.set_collision_map(map)


## 按 MIF 的 map_objects 建立动态绘制体（树冠、石柱、建筑、公共装饰等）。
## `extras` 是 opcode 26 增删的事件物件（原生 event_map_object 表），按同一套规则绘制。
## `map_state` 给两处需要存档状态的帧：`warps` 是原生 `warpEnabled`（目标地图号 → 是否开放，
## `Map_warpIsEnableTile` 查的就是它），`boxes` 是已开宝箱的地图号。
## 只建绘制体本身：地图物件不会说话，因此不实例化 actor 场景里的 Emotion。
func set_map_objects(info: Dictionary, extras: Array = [], map_state: Dictionary = {}) -> bool:
	_clear_map_objects()
	var records: Array = info.map_objects.duplicate()
	records.append_array(extras)
	for index in records.size():
		var record: Dictionary = records[index]
		var body: Dictionary = _create_map_object(_next_map_object_index, record, info, map_state)
		if body.is_empty():
			_clear_map_objects()
			return false
		_map_objects.append(body)
		_next_map_object_index += 1
	_sort_feet()
	return true


func _create_map_object(index: int, record: Dictionary, info: Dictionary,
		map_state: Dictionary) -> Dictionary:
	var action := _frame_for(record, info, map_state)
	var selector := COMMON_OBJECT_SELECTOR
	if action <= COMMON_OBJECT_SELECTOR:
		selector = int(info.map_group) + 1
	var object_selector := 0
	if selector in GROUP_OBJECT_SELECTORS:
		object_selector = selector
	var path := "obj/obj_f_%02d" % object_selector
	var resting_action := action
	if path == TREE_OBJECT_PATH:
		resting_action = MapItemInteraction.tree_resting_action(action)
	var reacting := resting_action != action
	var group: Node2D = MAP_OBJECT_SCENE.instantiate()
	group.name = "MapObject_%d" % index
	# 与 actor.tscn 根节点保持一致的原生绘制层级。
	group.z_index = 30
	var body: Node2D = group.get_node("Shake/Body")
	add_child(group)
	body.animation_finished.connect(_on_map_object_animation_finished.bind(group))
	var anchor := Vector2(8, 8)
	if int(record.frame_id) in WIDE_FRAME_IDS:
		anchor = Vector2(16, 8)
	elif int(record.frame_id) in CHEST_FRAME_IDS:
		anchor = Vector2(12, 5)
	group.position = Vector2(record.tile_x, record.tile_y) * 16 + anchor
	# 公共帧 156–163 的原生 order 为 -1，其余物件为 0。
	var order := 0
	if selector == COMMON_OBJECT_SELECTOR and \
			action >= COMMON_BACK_FRAME_FIRST and action <= COMMON_BACK_FRAME_LAST:
		order = -1
	group.set_meta("draw_order_key", order)
	group.set_meta("map_object_index", index)
	# Object_objPOS keeps the drawing offset separate from the sorting foot.
	body.position = -anchor
	var drawing: Dictionary = {}
	var scene_path := MonsterAnimation.scene_path(path)
	var packed: PackedScene = null
	if ResourceLoader.exists(scene_path):
		packed = load(scene_path) as PackedScene
	var frames := {}
	if packed != null:
		frames = MonsterAnimation.frame_counts(path)
	# Map_objCREATE → Object_objFRAME → Field_Object_procAction → Object_procFRONT：
	# 已加载的物件 ANI 越界或空动作保留对象，Object_drawSPRITE 不绘制；
	# 没有加载到场景仍交给 present 报资源错误。
	if packed == null or int(frames.get(action % 100, 0)) > 0:
		drawing = body.present(
			{"path": path, "action": action % 100, "direction": 0}, not reacting)
		if drawing.is_empty():
			push_error("Cannot draw map object %d: %s action %d." % [index, path, action % 100])
			remove_child(group)
			group.free()
			return {}
	return {"group": group, "body_node": body, "body": drawing, "record": record,
		"action": action, "path": path, "resting_action": resting_action, "reacting": reacting,
		"harvests": 0, "hidden": false, "hide_when_idle": false,
		"occlusion_steps": 0}


## 该格上的地图物件当前的动作号（`Object_objHIT` 命中后看 `animation_id`），没有就返回 −1。
func object_action_at(tile: Vector2i) -> int:
	for view: Dictionary in _map_objects:
		var record: Dictionary = view.record
		if int(record.tile_x) == tile.x and int(record.tile_y) == tile.y and \
				not bool(view.get("hidden", false)):
			return int(view.action)
	return -1


## 原生 `Object_objHIT(hero.x, hero.y, direction_code, 1200)`：主角脚下是**像素**坐标，
## 不是格子。命中集合与朝向窗口都在像素上判，最后取距离² < `range_sq` 的最近一个。
## 返回物件 view（`record` 里仍有格坐标，给打开／反应帧用）。
func object_at(pixel: Vector2, direction_code: int, range_sq: int = 1200) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := range_sq
	for view: Dictionary in _map_objects:
		if bool(view.get("hidden", false)) or not _interactive_action(int(view.action)):
			continue
		var target: Vector2 = view.group.position
		if not _facing_window(pixel, target, direction_code):
			continue
		var distance := int(pixel.distance_squared_to(target))
		if distance >= best_distance:
			continue
		best = view
		best_distance = distance
	return best


## `Object_objHIT` 的命中集合：只有这四类帧会被按确认键命中。
static func _interactive_action(action: int) -> bool:
	return action in MapItemInteraction.TREE_FRAMES or action in [MapItemInteraction.ORE_FRAME,
		MapItemInteraction.GLOW_FRAME_FROM, MapItemInteraction.CHEST_FRAME_CLOSED]


## `Object_objHIT` 的朝向窗口：左右看 |dy| ≤ 8px、向上／下的 0..32px；上下看 |dx| ≤ 8px。
static func _facing_window(hero: Vector2, target: Vector2, direction_code: int) -> bool:
	var delta := target - hero
	match direction_code:
		FieldAction.Facing.LEFT:
			return absf(delta.y) <= 8.0 and delta.x <= 0.0 and -delta.x <= 32.0
		FieldAction.Facing.RIGHT:
			return absf(delta.y) <= 8.0 and delta.x >= 0.0 and delta.x <= 32.0
		FieldAction.Facing.UP:
			return absf(delta.x) <= 8.0 and delta.y <= 0.0 and -delta.y <= 32.0
		FieldAction.Facing.DOWN:
			return absf(delta.x) <= 8.0 and delta.y >= 0.0 and delta.y <= 32.0
	return false


## 该格采集点是否还能给道具：矿石／树都有本次访问的收获上限，矿石耗尽后隐藏。
## 计数不写档；换图重建物件即归零，对应原版“暂时消失／下次再来”的阅读。
func can_harvest_at(tile: Vector2i, kind: int) -> bool:
	var view := _map_object_at(tile)
	if view.is_empty():
		return false
	var limit := MapItemInteraction.harvest_limit(kind)
	return limit > 0 and int(view.get("harvests", 0)) < limit


## 记一次成功采集；矿石到上限后隐藏，等重生计时走完再显现。
func consume_harvest_at(tile: Vector2i, kind: int) -> void:
	var view := _map_object_at(tile)
	if view.is_empty():
		return
	var limit := MapItemInteraction.harvest_limit(kind)
	if limit <= 0:
		return
	var count := mini(int(view.get("harvests", 0)) + 1, limit)
	view["harvests"] = count
	if kind == MapItemInteraction.Kind.ORE and count >= limit:
		view["hide_when_idle"] = true
		if not bool(view.get("reacting", false)):
			_hide_map_object(view)


func _map_object_at(tile: Vector2i) -> Dictionary:
	for view: Dictionary in _map_objects:
		var record: Dictionary = view.record
		if int(record.tile_x) == tile.x and int(record.tile_y) == tile.y:
			return view
	return {}


func _hide_map_object(view: Dictionary) -> void:
	view["hidden"] = true
	view["hide_when_idle"] = false
	view.group.visible = false


## 原生 `Field_Basic_mKeyPressed` 的 `case 166: Object_objANI(obj, 167)`：只把这一格的物件
## 换成另一帧，没有存档、没有掉落。绘制沿用建对象时算好的 `obj/obj_f_XX` 资源。
func switch_object_at(tile: Vector2i, from_action: int, to_action: int) -> bool:
	for view: Dictionary in _map_objects:
		var record: Dictionary = view.record
		if int(record.tile_x) != tile.x or int(record.tile_y) != tile.y or \
				int(view.action) != from_action:
			continue
		var drawing: Dictionary = view.body_node.present(
			{"path": str(view.get("path", "obj/obj_f_00")), "action": int(to_action) % 100,
				"direction": 0}, true)
		if drawing.is_empty():
			return false
		view["action"] = to_action
		view["body"] = drawing
		return true
	return false


## 物件真正播放的帧号：
## - 164／165 传送门：`Map_portalCREATE` 按 `Map_warpIsEnableTile(格)` 选 164（开放）／165。
##   本工程的地图 Scene 只有 warp 的目标地图号，而原生那一位也是按目标地图号索引的
##   （`Map_warpIsEnable` 的 id 就是 warp 记录的 +2 uint16），所以用 `warps` 的开关。
## - 176／177 宝箱：`Map_objCREATE` 按 `Map_boxIsExist(MapData.map_id)` 选 176（未开）／177。
func _frame_for(record: Dictionary, info: Dictionary, map_state: Dictionary) -> int:
	var frame := int(record.frame_id)
	if frame in PORTAL_FRAME_IDS:
		if _portal_enabled(record, info, map_state):
			return 164
		return 165
	if frame in CHEST_FRAME_IDS:
		var boxes: Variant = map_state.get("boxes", [])
		var opened: bool = boxes is Array and boxes.has(int(map_state.get("map_id", -1)))
		if opened:
			return CHEST_FRAME_OPEN
		return CHEST_FRAME_CLOSED
	return frame


func _portal_enabled(record: Dictionary, info: Dictionary, map_state: Dictionary) -> bool:
	var warps: Dictionary = map_state.get("warps", {})
	for warp: Dictionary in info.get("warps", []):
		if int(warp.tile_x) != int(record.tile_x) or int(warp.tile_y) != int(record.tile_y):
			continue
		return bool(warps.get(str(int(warp.destination_map_id)), false))
	return false


## 剧情改变开放状态后，只重选传送门帧；其他物件的动画与交互状态不能重建。
func refresh_portals(info: Dictionary, map_state: Dictionary) -> bool:
	for view: Dictionary in _map_objects:
		var record: Dictionary = view.record
		if int(record.frame_id) not in PORTAL_FRAME_IDS:
			continue
		var action := _frame_for(record, info, map_state)
		if action == int(view.action):
			continue
		var drawing: Dictionary = view.body_node.present(
			{"path": view.path, "action": action % 100, "direction": 0}, true)
		if drawing.is_empty():
			push_error("Cannot update portal at (%d, %d): action %d." % [
				int(record.tile_x), int(record.tile_y), action])
			return false
		view["action"] = action
		view["resting_action"] = action
		view["body"] = drawing
	return true


## 按剧情刷新时刻的记录同步门，保留其余物件及正在播放的动画。
func sync_portals(info: Dictionary, extras: Array, map_state: Dictionary) -> bool:
	var records: Array = info.map_objects.duplicate()
	records.append_array(extras)
	var unmatched: Array[Dictionary] = []
	for view: Dictionary in _map_objects:
		if int(view.record.frame_id) in PORTAL_FRAME_IDS:
			unmatched.append(view)
	var additions: Array[Dictionary] = []
	for record: Dictionary in records:
		if int(record.frame_id) not in PORTAL_FRAME_IDS:
			continue
		var match_index: int = _matching_portal(unmatched, record)
		if match_index >= 0:
			unmatched.remove_at(match_index)
			continue
		var view: Dictionary = _create_map_object(_next_map_object_index, record, info, map_state)
		if view.is_empty():
			for added: Dictionary in additions:
				remove_child(added.group)
				added.group.free()
			return false
		_next_map_object_index += 1
		additions.append(view)
	if not refresh_portals(info, map_state):
		for added: Dictionary in additions:
			remove_child(added.group)
			added.group.free()
		return false
	for view: Dictionary in unmatched:
		_map_objects.erase(view)
		remove_child(view.group)
		view.group.free()
	_map_objects.append_array(additions)
	if not unmatched.is_empty() or not additions.is_empty():
		_feet_dirty = true
		_sort_feet()
	return true


func _matching_portal(views: Array[Dictionary], record: Dictionary) -> int:
	for index in views.size():
		var existing: Dictionary = views[index].record
		if int(existing.tile_x) == int(record.tile_x) and int(existing.tile_y) == int(record.tile_y):
			return index
	return -1


func _clear_map_objects() -> void:
	for view: Dictionary in _map_objects:
		remove_child(view.group)
		view.group.free()
	_map_objects.clear()
	_next_map_object_index = 0
	_feet_dirty = true


## 宝箱交互（原生 `Field_Basic_mKeyPressed` 的 `Object_objHIT` 命中 `animation_id == 176`）：
## 该格上是否还有未开的宝箱。
func has_unopened_box(tile: Vector2i) -> bool:
	for view: Dictionary in _map_objects:
		var record: Dictionary = view.record
		if int(record.tile_x) == tile.x and int(record.tile_y) == tile.y and \
				int(view.action) == CHEST_FRAME_CLOSED:
			return true
	return false


## 原生 `Field_Object_procNext`：树和矿石的受击动作播完收回对应静止帧。
func react_at(tile: Vector2i, from_action: int, reaction_action: int) -> bool:
	for view: Dictionary in _map_objects:
		var record: Dictionary = view.record
		if int(record.tile_x) != tile.x or int(record.tile_y) != tile.y or bool(view.get("reacting", false)):
			continue
		if int(view.action) != from_action:
			continue
		# 上一段反应播完、还没到下一帧收回静止帧时再按一次：先把 152 换回来再起新反应。
		_apply_map_object_revert(view)
		var drawing: Dictionary = view.body_node.present(
			{"path": str(view.get("path", "obj/obj_f_99")), "action": int(reaction_action) % 100,
				"direction": 0}, false)
		if drawing.is_empty():
			return false
		view["reacting"] = true
		view["action"] = reaction_action
		view["body"] = drawing
		return true
	return false


## 主角当前显示帧（原生 `Object_procCURR` 的 `frame_index`）：采集命中帧判定用。
func hero_frame() -> int:
	var view: Dictionary = _actors.get(0, {})
	var body: Dictionary = view.get("body", {})
	return int(body.get("frame", -1))


func _on_map_object_animation_finished(group: Node2D) -> void:
	for view: Dictionary in _map_objects:
		if view.group != group or not bool(view.get("reacting", false)):
			continue
		view["reacting"] = false
		# 不在动画回调栈里重建层：只登记要收回的静止帧，下一帧 advance 开头再换。
		view["revert_action"] = int(view.get("resting_action", int(view.action)))
		return


## 树与矿石反应动作播完的收回点（`Field_Object_procNext`）。
func _apply_map_object_revert(view: Dictionary) -> void:
	var revert := int(view.get("revert_action", -1))
	if revert < 0:
		return
	view.erase("revert_action")
	# 耗尽矿石不再画一帧静止图：反应一结束就直接隐藏。
	if bool(view.get("hide_when_idle", false)):
		_hide_map_object(view)
		return
	var drawing: Dictionary = view.body_node.present(
		{"path": str(view.get("path", "obj/obj_f_99")), "action": revert % 100,
			"direction": 0}, true)
	if drawing.is_empty():
		return
	view["action"] = revert
	view["body"] = drawing


## 原生 `Object_objANI(obj, 177)`：宝箱换成打开的那一帧（`obj_f_99` 动作 77）。
func open_box_at(tile: Vector2i) -> bool:
	for view: Dictionary in _map_objects:
		var record: Dictionary = view.record
		if int(record.tile_x) != tile.x or int(record.tile_y) != tile.y or \
				int(view.action) != CHEST_FRAME_CLOSED:
			continue
		var drawing: Dictionary = view.body_node.present(
			{"path": "obj/obj_f_99", "action": CHEST_FRAME_OPEN % 100, "direction": 0}, true)
		if drawing.is_empty():
			return false
		view["action"] = CHEST_FRAME_OPEN
		view["body"] = drawing
		return true
	return false


func get_limits() -> Array[String]:
	return _limits.duplicate()


func set_visible_world_rect(rect: Rect2) -> void:
	_visible_world_rect = rect


func clear_visible_world_rect() -> void:
	_visible_world_rect = null


func set_dialogue_speaker(portrait: int) -> void:
	if _dialogue_speaker == portrait:
		return
	_dialogue_speaker = portrait
	for view: Dictionary in _actors.values():
		_sync_emotion(view)


func set_story_presentation_active(active: bool) -> void:
	if _story_presentation_active == active:
		return
	_story_presentation_active = active
	for view: Dictionary in _actors.values():
		_sync_emotion(view)


func _limit(message: String) -> void:
	if not _limits.has(message):
		_limits.append(message)


static func field_artwork(actor: Dictionary, bindings: Array = []) -> Dictionary:
	var id := int(actor.get("id", -1))
	var action := int(actor.get("action", 0))
	var direction := int(actor.get("direction", 32))
	var default_direction: int = FieldAction.Facing.DOWN
	if direction & FieldAction.VERTICAL_MASK:
		default_direction = direction & FieldAction.VERTICAL_MASK
	var last_direction := int(actor.get("lastDirection", default_direction))
	var sprite_direction := 0
	if last_direction == 2:
		sprite_direction = 1
	if id == 0:
		var variant := _field_direction_variant(last_direction)
		var selected := action % 100
		if HERO_ACTION_BASES.has(action):
			selected = int(HERO_ACTION_BASES[action])
			if action not in [10, 11]:
				selected += variant
		return {"path": HERO, "action": selected, "direction": sprite_direction}
	if id >= 1000:
		if actor.get("party_follower", false) or actor.has("wild"):
			action = _field_direction_variant(last_direction)
		return {"path": "mon1/m_f_%03d" % int(actor.get("species", id % 1000)),
			"action": action % 100, "direction": sprite_direction}
	for binding: Dictionary in bindings:
		if int(binding.get("record_index", -1)) != id:
			continue
		var vertical := direction & FieldAction.VERTICAL_MASK
		var selected := action % 100
		var fallback := 0
		if vertical == FieldAction.Facing.UP:
			fallback = 1
		if action == 0:
			selected = fallback
		elif action in [5, 6]:
			if vertical == FieldAction.Facing.UP:
				selected = 3
			elif vertical == FieldAction.Facing.DOWN:
				selected = 2
		return {"path": "npc/n_f_%02d" % int(binding["field_sprite_id"]),
			"action": selected, "fallback": fallback,
			"direction": (direction >> 1) & 1}
	return {}


static func _field_direction_variant(direction: int) -> int:
	if direction == FieldAction.Facing.DOWN:
		return 0
	if direction == FieldAction.Facing.UP:
		return 1
	return 2


## Object_drawBUFFER0/1 -> JC_fbmMirrorRotateINFO; pixel edges are integer/floored.
static func layer_rect(version: int, layer: Dictionary, image: Dictionary, direction: int) -> Dictionary:
	var mirror := int(layer.get("slot_flags", 0)) >> 6
	var flip := (int(image.get("sprite_flag", image.get("flag", 0))) ^ direction ^ mirror) & 3
	var x := int(layer.get("x", 0))
	var y := int(layer.get("y", 0))
	var origin_mirror: int
	var percent := 100
	var quarter_turn := 0
	if version == 0:
		if mirror & 1:
			x = ~x
		if mirror & 2:
			y = ~y
		origin_mirror = flip
	elif version == 1:
		var code := int(layer.get("transform", 1))
		quarter_turn = code >> 4
		if quarter_turn > 3 or (quarter_turn != 0 and (code & 15) > 1):
			return {}
		if quarter_turn != 0 and direction == 1:
			quarter_turn = 4 - quarter_turn
		if (code & 15) > 1:
			percent += 10 * ((code & 15) - 1)
		origin_mirror = direction
	else:
		return {}
	var iw := int(image["width"])
	var ih := int(image["height"])
	var offset_x := int(image.get("x_offset", image.get("xOffset", 0)))
	var offset_y := int(image.get("y_offset", image.get("yOffset", 0)))
	var ox := offset_x
	var oy := offset_y
	if origin_mirror & 1:
		ox = iw - offset_x
	if origin_mirror & 2:
		oy = ih - offset_y
	var source_width := iw
	var source_height := ih
	if quarter_turn & 1:
		source_width = ih
		source_height = iw
	var width := floori(float(source_width) * percent / 100.0)
	var height := floori(float(source_height) * percent / 100.0)
	var ax := x
	if direction == 0:
		ax = -x
	var draw_x := ax - ox
	if (percent > 100 or quarter_turn != 0) and direction == 1:
		draw_x = ax + ox - width
	return {"x": draw_x,
		"y": -y - oy, "width": width, "height": height,
		"flipX": bool(flip & 1), "flipY": bool(flip & 2), "rotation": quarter_turn}


## 取演员视图：没有就建。创建与信号连接都归这里，`sync()` 每帧都会走这条路，
## 调用方不再自己 has() 判断再取一次。
func _actor_view(id: int) -> Dictionary:
	if _actors.has(id):
		return _actors[id]
	var group := ACTOR_SCENE.instantiate() as FieldActor
	group.name = "Actor_%d" % id
	add_child(group)
	group.configure(id)
	group.set_collision_map(_collision_map)
	var body: Node2D = group.get_node("Body")
	var emotion: Node2D = group.get_node("Emotion")
	if id >= 1000:
		emotion.use_monster_anchor()
	_actors[id] = {"group": group, "body_node": body, "emotion_node": emotion,
		"body": {}, "emotion": {}, "actor": {}, "name_text": "", "npc_code": 0}
	_feet_dirty = true
	body.animation_finished.connect(_on_body_animation_finished.bind(id))
	group.motion_position_changed.connect(_on_actor_motion_position_changed.bind(id))
	group.motion_arrived.connect(_on_actor_motion_arrived.bind(id))
	group.motion_cancelled.connect(_on_actor_motion_cancelled.bind(id))
	group.motion_blocked.connect(_on_actor_motion_blocked.bind(id))
	group.motion_pose_changed.connect(_on_actor_motion_pose_changed.bind(id))
	return _actors[id]

func sync(actors: Array, bindings: Array = []) -> void:
	_synced_actors = actors
	_bindings = bindings
	if _catalog == null:
		_catalog = get_node_or_null("/root/AssetCatalog")
	if _catalog == null:
		_limit("AssetCatalog is unavailable.")
		return
	var retained: Dictionary = {}
	for actor: Dictionary in actors:
		var id := int(actor["id"])
		if retained.has(id):
			_limit("Duplicate field actor id: %d" % id)
			continue
		retained[id] = true
		var view: Dictionary = _actor_view(id)
		_sync_actor_view(view, actor, bindings)
	for id: int in _actors.keys():
		if not retained.has(id):
			remove(id)
	_sort_feet()


## 任一角色的动作播完（转发 `actor_layers.animation_finished`，附带角色号）。
signal animation_finished(actor_id: int)
## 专用末帧回调要求移除该对象（原生 `Object_objRemove`）；宿主负责从剧情对象表里删掉。
signal actor_removed(actor_id: int)


static func _bind_npc(view: Dictionary, bindings: Array, id: int) -> Dictionary:
	for binding: Dictionary in bindings:
		if int(binding.get("record_index", -1)) != id:
			continue
		var prompt_name: Variant = binding.get("name_text")
		if prompt_name is String and not prompt_name.is_empty():
			view["name_text"] = prompt_name
		view["npc_code"] = int(binding.get("interaction_code", 0))
		return binding
	return {}


func _sync_actor_view(view: Dictionary, actor: Dictionary, bindings: Array) -> void:
	var id := int(actor["id"])
	view["actor"] = actor
	view["name_text"] = ""
	var npc_binding := _bind_npc(view, bindings, id)
	var artwork_actor := actor
	var group: FieldActor = view["group"]
	var detour_facing := group.manual_detour_facing()
	if id == 0 and detour_facing != 0:
		artwork_actor = actor.duplicate()
		artwork_actor["lastDirection"] = detour_facing
	var art := field_artwork(artwork_actor, bindings)
	var end_mode := int(actor.get("animationEndMode",
		StoryRuntime.AnimationEndMode.CALLBACK_OR_RESTART))
	var next := 0
	if id > 0 and id < 1000 and end_mode == StoryRuntime.AnimationEndMode.CALLBACK_OR_RESTART:
		next = npc_next_action(npc_binding, int(actor.get("action", 0)))
	var revision := int(actor.get("animationRevision", 0))
	var request := [art, actor.get("action", 0), end_mode, next, revision]
	if view.get("body_request") != request:
		# 末帧回调延迟到下一次对象推进；中途换动作后旧回调不再拥有这个演员。
		_pending_next.erase(id)
		var replay_requested: bool = view.has("body_request") and \
			int(view.body_request[4]) != revision
		var preserve_phase: bool = id == 0 and int(actor.get("action", 0)) in [1, 2] \
			and not view.body.is_empty() and int(view.body_request[1]) in [1, 2]
		view["body_request"] = request
		view["next_action"] = next
		view["body"] = view.body_node.present(art, animation_repeats(next, end_mode),
			preserve_phase)
		if replay_requested and not view.body.is_empty():
			view.body_node.replay()
			view.body.frame = view.body_node.frame_index()
		if art.is_empty():
			_limit("NPC %d has no confirmed artwork binding." % id)
	_sync_emotion(view)
	_sync_actor_position(view, actor)


func _on_body_animation_finished(actor_id: int) -> void:
	# 一次播完：只有带专用末帧回调的动作需要接手（重播与停末帧都不用额外动作）。
	var view: Dictionary = _actors.get(actor_id, {})
	var next := int(view.get("next_action", 0))
	if next != 0:
		_pending_next[actor_id] = next
	animation_finished.emit(actor_id)


func _sync_emotion(view: Dictionary) -> void:
	var actor: Dictionary = view["actor"]
	var actor_id := int(actor.id)
	var speaker_id := actor_id
	if actor_id == 0:
		speaker_id = 1
	var speaking := _dialogue_speaker >= 0 and actor_id < 1000 and \
		speaker_id == maxi(1, _dialogue_speaker)
	view.emotion_node.present(actor, speaking, actor_id == _facing_id,
		str(view.get("name_text", "")), int(view.get("npc_code", 0)), _dialogue_speaker >= 0,
		_story_presentation_active)
	view.emotion = view.emotion_node.drawing()


## 原生 `Field_Basic_mRun` 的每帧面向对象判定：只找 kind 3（NPC，id 不为 0 且 < 1000），
## 按 `direction_code` 的半平面筛候选（上：y ≤ 主角 y；下：≥；左：x ≤；右：≥），
## 距离平方 < 900（30 px）取最近。
func _refresh_facing() -> void:
	var hero_view: Dictionary = _actors.get(0, {})
	if hero_view.is_empty() or hero_view.get("actor", {}).is_empty():
		_facing_id = -1
		return
	var hero: Dictionary = hero_view.actor
	var facing := int(hero.get("lastDirection", int(hero.get("direction", FieldAction.Facing.DOWN))))
	var picked := -1
	var best := 900.0
	for id: int in _actors:
		if id == 0 or id >= 1000:
			continue
		var actor: Dictionary = _actors[id].actor
		var dx := (float(actor.x) - float(hero.x)) * TILE
		var dy := (float(actor.y) - float(hero.y)) * TILE
		if (facing == FieldAction.Facing.UP and dy > 0.0) or \
				(facing == FieldAction.Facing.DOWN and dy < 0.0) or \
				(facing == FieldAction.Facing.LEFT and dx > 0.0) or \
				(facing == FieldAction.Facing.RIGHT and dx < 0.0):
			continue
		var distance := dx * dx + dy * dy
		if distance >= best:
			continue
		picked = id
		best = distance
	_facing_id = picked


## `quest_status` 这类由外部写进 actor 的字段变化后重画表情层（`present` 会跳过没变的请求）。
func refresh_emotions() -> void:
	_refresh_facing()
	for view: Dictionary in _actors.values():
		_sync_emotion(view)


func update_position(actor: Dictionary) -> void:
	_update_position(actor)


func nearby_actor_ids(actor_id: int) -> Variant:
	var view: Dictionary = _actors.get(actor_id, {})
	if view.is_empty():
		return null
	for actor_view: Dictionary in _actors.values():
		var actor_group: FieldActor = actor_view["group"]
		if not actor_group.interaction_ready():
			return null
	var group: FieldActor = view["group"]
	return group.nearby_actor_ids()


func start_motion(actor_id: int, effect_id: int, start: Vector2,
		destination: Vector2, speed_pixels_per_second: float = 0.0,
		action: int = FieldActorState.Action.SCRIPT_WALK) -> bool:
	var view: Dictionary = _actors.get(actor_id, {})
	if view.is_empty():
		push_error("通用演员移动引用了不存在的演员：%d" % actor_id)
		return false
	var group: FieldActor = view["group"]
	var actor: Dictionary = view.get("actor", {})
	if actor.is_empty():
		push_error("通用演员移动引用的角色状态尚未同步：%d" % actor_id)
		return false
	if not group.start_motion(effect_id, actor, start, destination, speed_pixels_per_second,
			action):
		return false
	if view.has("body_request"):
		_sync_actor_view(view, actor, _bindings)
	return true


func start_continuous_motion(actor_id: int, effect_id: int, start: Vector2,
		direction: Vector2, speed_pixels_per_second: float, action: int) -> bool:
	var view: Dictionary = _actors.get(actor_id, {})
	if view.is_empty():
		push_error("通用演员移动引用了不存在的演员：%d" % actor_id)
		return false
	var group: FieldActor = view["group"]
	var actor: Dictionary = view.get("actor", {})
	if actor.is_empty():
		push_error("通用演员移动引用的角色状态尚未同步：%d" % actor_id)
		return false
	if not group.start_continuous_motion(effect_id, actor, start, direction,
			speed_pixels_per_second, action):
		return false
	if view.has("body_request"):
		_sync_actor_view(view, actor, _bindings)
	return true


func update_continuous_motion(actor_id: int, effect_id: int, direction: Vector2,
		speed_pixels_per_second: float, action: int) -> bool:
	var view: Dictionary = _actors.get(actor_id, {})
	if view.is_empty():
		push_error("通用演员移动引用了不存在的演员：%d" % actor_id)
		return false
	var group: FieldActor = view["group"]
	return group.update_continuous_motion(effect_id, direction, speed_pixels_per_second, action)


func cancel_motion(actor_id: int, effect_id: int, commit_position: bool = true) -> bool:
	var view: Dictionary = _actors.get(actor_id, {})
	if view.is_empty():
		return false
	var group: FieldActor = view["group"]
	return group.cancel_motion(effect_id, commit_position)


func set_motions_paused(paused: bool) -> void:
	for view: Dictionary in _actors.values():
		var group: FieldActor = view["group"]
		group.set_motion_paused(paused)


func set_actor_motion_paused(actor_id: int, effect_id: int, paused: bool) -> void:
	var view: Dictionary = _actors.get(actor_id, {})
	if view.is_empty():
		return
	var group: FieldActor = view["group"]
	if group.active_motion_id() == effect_id:
		group.set_motion_paused(paused)


func set_actor_visible(actor_id: int, visible: bool) -> bool:
	var view: Dictionary = _actors.get(actor_id, {})
	if view.is_empty():
		return false
	var group: Node2D = view["group"]
	group.visible = visible
	return true


func _update_position(actor: Dictionary) -> void:
	var view: Dictionary = _actors.get(int(actor["id"]), {})
	if view.is_empty():
		return
	var group: FieldActor = view["group"]
	if group.has_active_motion():
		return
	var foot := _actor_foot(actor)
	if group.position.y != foot.y:
		_feet_dirty = true
	group.motion_position = foot


func _sync_actor_position(view: Dictionary, actor: Dictionary) -> void:
	var group: FieldActor = view["group"]
	var foot := _actor_foot(actor)
	if group.has_active_motion():
		if group.committed_position().is_equal_approx(foot):
			return
		group.cancel_motion(group.active_motion_id(), false)
	_update_position(actor)


func _actor_foot(actor: Dictionary) -> Vector2:
	return Vector2(float(actor["x"]) * TILE + TILE / 2.0,
		float(actor["y"]) * TILE + TILE / 2.0)


func _on_actor_motion_position_changed(effect_id: int, position: Vector2,
		actor_id: int) -> void:
	motion_position_changed.emit(actor_id, effect_id, position)


func _on_actor_motion_arrived(effect_id: int, actor_id: int) -> void:
	motion_arrived.emit(actor_id, effect_id)


func _on_actor_motion_cancelled(effect_id: int, actor_id: int) -> void:
	motion_cancelled.emit(actor_id, effect_id)


func _on_actor_motion_blocked(effect_id: int, actor_id: int) -> void:
	motion_blocked.emit(actor_id, effect_id)


func _on_actor_motion_pose_changed(_effect_id: int, actor_id: int) -> void:
	var view: Dictionary = _actors.get(actor_id, {})
	if view.is_empty():
		push_error("通用演员姿态更新引用了不存在的演员：%d" % actor_id)
		return
	var actor: Dictionary = view.get("actor", {})
	if actor.is_empty():
		push_error("通用演员姿态更新引用的状态尚未同步：%d" % actor_id)
		return
	_sync_actor_view(view, actor, _bindings)


func _sort_feet() -> void:
	if not _feet_dirty:
		return
	_feet_dirty = false
	var views: Array = _actors.values()
	views.append_array(_map_objects)
	views.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_order := int(a.group.get_meta("draw_order_key", 0))
		var b_order := int(b.group.get_meta("draw_order_key", 0))
		if a_order != b_order:
			return a_order < b_order
		if a.group.position.y != b.group.position.y:
			return a.group.position.y < b.group.position.y
		if a.has("actor") != b.has("actor"):
			return not a.has("actor")
		if a.has("actor"):
			return int(a.actor.id) != 0 and int(b.actor.id) == 0
		return int(a.group.get_meta("map_object_index")) > int(b.group.get_meta("map_object_index")))
	for index in range(views.size()):
		var group: Node2D = views[index]["group"]
		if group.get_index() != index:
			move_child(group, index)


func set_monster_running(value: bool) -> void:
	for view: Dictionary in _actors.values():
		view.body_node.set_monster_running(value)


func advance_hero_motion(distance: float) -> void:
	var view: Dictionary = _actors[0]
	view.body_node.advance_motion(distance)
	view.body.frame = view.body_node.frame_index()


func hero_pushing_terrain() -> bool:
	var view: Dictionary = _actors.get(0, {})
	if view.is_empty():
		return false
	var group: FieldActor = view["group"]
	return group.manual_pushing_terrain()


## 让主角当前动作从第一帧重播一次（采集两遍用）。同一条 `present()` 请求会被去重，
## 所以第二遍只能走 `actor_layers.replay()`。
func restart_hero_action() -> bool:
	var view: Dictionary = _actors.get(0, {})
	if view.is_empty() or view.get("body", {}).is_empty():
		return false
	return bool(view.body_node.replay())


## 该动作的专用末帧回调（0 = 没有，按通用 `Field_Npc_procNext` 重播）。
static func npc_next_action(binding: Dictionary, action: int) -> int:
	var actions: Dictionary = binding.get("animation_next", {})
	return int(actions.get(action, 0))


## 片段该不该循环：停末帧、以及「播一遍后由回调接手」都不循环，其余（含 RESTART）循环。
static func animation_repeats(next: int, end_mode: int) -> bool:
	if end_mode == StoryRuntime.AnimationEndMode.HOLD_LAST_FRAME:
		return false
	return next == 0


## 专用末帧回调的后半段：接下一段／回待机／移除对象。放在 `advance()` 开头应用，
## 不在 AnimationPlayer 的回调栈里重摆动作（与 `_apply_map_object_revert` 同一条理由）。
func _apply_pending_animation_next() -> void:
	if _pending_next.is_empty():
		return
	var pending := _pending_next
	_pending_next = {}
	for actor_id: int in pending:
		var view: Dictionary = _actors.get(actor_id, {})
		if view.is_empty():
			continue
		var actor: Dictionary = view["actor"]
		match int(pending[actor_id]):
			NEXT_REMOVE:
				actor_removed.emit(actor_id)
				continue
			NEXT_HOLD:
				continue
			NEXT_IDLE:
				actor["action"] = FieldAction.Hero.IDLE
				actor.erase("animationEndMode")
			_:
				actor["action"] = int(pending[actor_id])
	sync(_synced_actors, _bindings)


func advance(delta: float, animate_bodies: bool = true, animate_hero: bool = true) -> void:
	if not is_finite(delta) or delta < 0:
		return
	_apply_pending_animation_next()
	_sort_feet()
	_refresh_facing()
	for view: Dictionary in _map_objects:
		_apply_map_object_revert(view)
		if animate_bodies and not view.body.is_empty() and \
				(bool(view.reacting) or int(view.body.frames) > 1):
			view.body_node.advance(delta)
			view.body.frame = view.body_node.frame_index()
	for view: Dictionary in _actors.values():
		var actor: Dictionary = view["actor"]
		var body: Dictionary = view["body"]
		if animate_bodies and (animate_hero or int(actor.id) != 0) and not body.is_empty():
			view.body_node.advance(delta)
			body.frame = view.body_node.frame_index()
		if _visible_world_rect != null and not body.is_empty():
			var body_bounds: Rect2 = view["group"].get_global_transform() * body["bounds"]
			if not body_bounds.intersects(_visible_world_rect, true):
				continue
		# 名字条的相位与朝向每帧都要重算，所以即使当前没有气泡／任务图标也推进并同步。
		var emotion_delta := 0.0
		if animate_bodies:
			emotion_delta = delta
		view.emotion_node.advance(emotion_delta)
		_sync_emotion(view)
	_apply_occlusion_fade()


## 原生 `Object_procDRAW` 的遮挡淡出：只处理第 0 组（`obj/obj_f_01`）且动画码 ≤14 的
## 0 序树木，且必须绘制在主角之后（脚点更靠下）。档位每帧 ±1，alpha = (256−12×档位)/256。
func _apply_occlusion_fade() -> void:
	var hero_view: Dictionary = _actors.get(0, {})
	if hero_view.is_empty() or hero_view.get("body", {}).is_empty():
		return
	var hero_rect: Rect2 = hero_view.group.get_global_transform() * hero_view.body["bounds"]
	var hero_index: int = int(hero_view.group.get_index())
	for view: Dictionary in _map_objects:
		var body: Dictionary = view.get("body", {})
		if bool(view.get("hidden", false)) or \
				int(view.group.get_meta("draw_order_key", 0)) != 0 or \
				str(view.get("path", "")) != TREE_OBJECT_PATH or \
				int(view.get("resting_action", 0)) % 100 > OCCLUSION_FADE_ACTION_MAX or \
				body.is_empty():
			continue
		var steps := int(view.get("occlusion_steps", 0))
		var overlapping: bool = view.group.get_index() > hero_index and \
			(view.group.get_global_transform() * body["bounds"]).intersects(hero_rect, true)
		if overlapping:
			steps = mini(steps + 1, OCCLUSION_FADE_MAX_STEPS)
		else:
			steps = maxi(steps - 1, 0)
		view["occlusion_steps"] = steps
		view.group.modulate.a = float(256 - OCCLUSION_FADE_ALPHA_STEP * steps) / 256.0


func clear_emotions() -> void:
	for view: Dictionary in _actors.values():
		var actor: Dictionary = view["actor"]
		if actor.get("emotion") != null:
			actor["emotion"] = null
			actor["emotionFrame"] = 0
			actor["emotionRepeats"] = 0
			actor["emotionRevision"] = int(actor.get("emotionRevision", 0)) + 1
		view["emotion"] = {}
		view.emotion_node.clear_layers()
		_sync_emotion(view)


func remove(actor_id: int) -> void:
	_pending_next.erase(actor_id)
	if not _actors.has(actor_id):
		return
	var group: FieldActor = _actors[actor_id]["group"]
	if group.has_active_motion():
		group.cancel_motion(group.active_motion_id(), false)
	_actors.erase(actor_id)
	_feet_dirty = true
	remove_child(group)
	group.free()


func clear() -> void:
	_dialogue_speaker = -1
	_story_presentation_active = false
	_clear_map_objects()
	for id: int in _actors.keys():
		remove(id)


func snapshot() -> Array[Dictionary]:
	_sort_feet()
	var result: Array[Dictionary] = []
	for id: int in _actors:
		var view: Dictionary = _actors[id]
		result.append({"actor": id, "position": view["group"].position,
			"body": view["body"].duplicate(), "emotion": view["emotion"].duplicate(),
			"emotion_position": view["group"].position + view["emotion_node"].position,
			"order": view["group"].get_index()})
	return result
