extends Node

## 一手行动的演出：时间轴、步骤游标与这一手期间的全部逐帧状态。
##
## 链路：`battle.act()` 生成行动步骤 → `play()` 创建时间轴（每步 0.05 秒一个 method key）→
## `_apply()` 在命中帧调用模型结算并更新显示状态，`emit stepped` 后宿主重画；行动播完
## `emit finished`，宿主进 POSITION；回槽的关键帧、连续进度与时长在 `battle_action.tscn`。
## 同一个 Timeline 播放器驱动回槽：场景权重关键帧绑定到实际控件的 position 轨，脚本只消费事件。
##
## 「一帧里怪站在哪、挨打弹多远、冲刺多少」这些数值只在本文件合成：
## - 定位（贴身／落点）：精灵场景的 `BattleMotion` 轨道（转换器从原生 `Battle_Monster_procPosition`
##   的帧附加字节烤入；原生手写精灵自己写轨道）；
## - 冲刺：片段元数据 `metadata/battle_dash` 的 `(dash, k)`，运行时按**动作内绝对帧号 n**
##   算 `dash * (n + k)`（原生 `Battle_Monster_00NN_procCurr` 的 `case 20／21`）。它不能逐帧
##   烤进轨道：片段会被 `procNext` 重播（绿海龟技能第二段 4 帧 × 4 遍），逐帧烤会在每遍回卷时
##   把位移弹回起点（表现为来回滚动）；
## - 受击回弹：`HIT_RECOIL`（原生 `Battle_Monster_procCurr` 的 `animation_id == 12` 分支）。
## 结果形态由 `field` 直接落地（`poses[槽].motion` 的 mode/x/y/dash），它不反查物种表。
##
## 宿主约定：`display` 数组由宿主持有、本模块就地改它的血／速度／状态／朝向（同一个数组对象），
## 所以宿主在行动期间读到的就是本帧的显示状态；`notes` 只给「该推哪条提示」的语义事件，
## 文案与文本资源仍归宿主。
## `procDraw` 的附加光柱不在 ANI 图层里：`beams` 按本体／分身自己的动作和绝对帧号
## 从物种资源取出，场地交给通用色带组件；不能仅播放 ANI 的光柱末端贴图。

signal stepped
signal finished
signal return_finished
signal return_revival_due
signal effect_requested(resource_id: int)
## 暴击命中要抖屏（原生把 `BattleData + 0x44` 置 6）：整屏偏移由宿主的播放器做。
signal hit_shake
## 捕获演出的分镜，交给宿主转发给场地（`$Field.capture_frame`）；`target` 是目标槽。
signal capture_stage(stage: int, frame: int, target: int)
## 一行提示事件：`{"kind": "attribute", "strength": 1|-1}` 或 `{"kind": "passive", "owner": 槽}`。
var notes: Array[Dictionary] = []

const BattleModel = preload("res://game/battle/combat/battle.gd")
const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
## 原生 `Battle._strength`（`Param_attrStrength`）的三档：1 有利、−1 不利、0 无关。
const ATTRIBUTE_ADVANTAGE := 1
const ATTRIBUTE_DISADVANTAGE := -1

## 原生每游戏帧 50 ms（`EFC_thrSPEED` 的基准档）；一个行动步就是一帧。
const STEP_SECONDS := FramePacing.NATIVE_FRAME_SECONDS
const RETURN_WEIGHT_TRACK := 0
const RETURN_POSITION_TRACK_BASE := 1
const RETURN_SLOT_COUNT := 6
## 场景的 POSITION 片段保留原生 `run_counter > 10` 的结束时机：11 帧（约 0.55 秒）。
## 回槽关键帧表达原版逐帧减半，第 11 帧清除剩余尾差，结束时机不变。
## 原生 `Battle_Monster_procCurr` 的受击回弹表：`animation_id == 12` 时按受击帧号取值，
## 第 5 帧起回槽（`n4 > 4` → `animation_id = 0`）。
const HIT_RECOIL := [8, 6, 4, 2, 0]

var steps: Array = []
var current_step := -1
## 每槽本帧姿态。`field` 直接读 `action`／`frame`／`motion`；`looped` 只允许非末轮重播。
var poses: Array[Dictionary] = []
## 本帧的分身／特效附属对象（原生 `Object_objCreate` 建出来的那些，带 `command`）。
var auxiliary: Array[Dictionary] = []
## 待画的伤害数字；宿主画完调 `clear_effects()`。
var popups: Array[Dictionary] = []
## 本帧要放的效果（`b_effect` 动作号）与道具特效。
var effect: Dictionary = {}
var flashes: Array[Dictionary] = []
## 受击回弹：槽 → 带符号的 knock 像素。
var recoil: Dictionary = {}
## 阵亡但还没换墓碑的槽（动作播完才换，见 `field.present`）。
var graves: Dictionary = {}
var return_weight := 1.0

var _recoil_start: Dictionary = {}
var _reported_strength: Dictionary = {}
var _balls: Array = []
var _display: Array = []
var _resolve_step: Callable
var _content_actor := -1

@onready var _timeline: AnimationPlayer = $Timeline


func _ready() -> void:
	# 初始化时各复制一次，避免动画库字典中的子资源在实例之间共享。
	var library := _timeline.get_animation_library(&"").duplicate(true) as AnimationLibrary
	var return_clip := library.get_animation(&"return").duplicate(true) as Animation
	library.remove_animation(&"return")
	library.add_animation(&"return", return_clip)
	_timeline.remove_animation_library(&"")
	_timeline.add_animation_library(&"", library)


## 重摆各槽的待机姿态（回合开始、回槽收尾用）。空槽保留空字典。
func reset_poses(balls: Array) -> void:
	poses.clear()
	for index in range(balls.size()):
		var ball: Dictionary = balls[index]
		if ball.is_empty():
			poses.append({})
		else:
			poses.append({"action": AniAction.Clip.IDLE, "frame": 0})


func set_idle_pose(index: int) -> void:
	if index < 0 or index >= poses.size():
		return
	poses[index] = {"action": AniAction.Clip.IDLE, "frame": 0}


func set_damaged_pose(index: int, revision: int) -> void:
	if index < 0 or index >= poses.size():
		return
	# `Param_dmgNUMBER` 扣血后给受击方 `Object_objANI(12)`，所以每一跳都是受击动作；
	# `revision` 变了才从第 0 帧重播（同一次受击的多帧不重头播）。
	poses[index] = {"action": AniAction.Clip.DAMAGED, "frame": 0, "revision": revision}


## 开演一手：`steps` 来自模型，`display` 是宿主持有的显示用球（本模块就地改它），
## `balls` 是模型侧的球（读朝向与状态）。步 0 立即应用，随后时间轴每 0.05 秒推一步。
func play(new_steps: Array, display: Array, balls: Array, resolve_step: Callable = Callable()) -> void:
	if _timeline.assigned_animation == &"return":
		stop()
	steps = new_steps
	_display = display
	_balls = balls
	_resolve_step = resolve_step
	current_step = -1
	auxiliary.clear()
	recoil.clear()
	graves.clear()
	_recoil_start.clear()
	_reported_strength.clear()
	clear_effects()
	notes.clear()
	if steps.is_empty():
		return
	_apply(0)
	_start_timeline()


## 内容动作由精灵场景的播放器驱动；此处只接收实际发生的命中事件。
func begin_content(display: Array, balls: Array, actor: int, skill: bool) -> void:
	play([], display, balls)
	current_step = 0
	_content_actor = actor
	set_idle_pose(actor)
	poses[actor]["content_skill"] = skill


func begin_item(display: Array, balls: Array, actor: int, effects: Array[Dictionary]) -> void:
	play([], display, balls)
	current_step = 0
	set_idle_pose(actor)
	flashes.assign(effects)
	stepped.emit()
	_timeline.play(&"item")
	_timeline.advance(0.0)


func apply_content_hits(hits: Array[Dictionary], sounds: Array) -> void:
	current_step += 1
	popups.clear()
	for resource_id: int in sounds:
		effect_requested.emit(resource_id)
	for hit: Dictionary in hits:
		var actor_pose: Dictionary = poses[_content_actor].duplicate()
		_apply_hit(hit)
		var target := int(hit.target)
		if target == _content_actor:
			poses[target] = actor_pose
		elif int(hit.damage) >= 0:
			poses[target]["looped"] = false
	_append_speed_flashes(hits)
	_recoil_start.clear()
	recoil.clear()
	stepped.emit()


func content_reaction_finished(index: int) -> void:
	if index >= 0 and index < poses.size() and \
			int(poses[index].get("action", -1)) == AniAction.Clip.DAMAGED:
		set_idle_pose(index)
		stepped.emit()


func add_content_clone(entry: Dictionary, capacity: int) -> int:
	for slot in capacity:
		if slot >= auxiliary.size():
			auxiliary.append(entry)
			return slot
		if auxiliary[slot].is_empty():
			auxiliary[slot] = entry
			return slot
	return -1


func remove_content_clone(slot: int) -> void:
	auxiliary[slot] = {}


func stop() -> void:
	# 默认停止会将旧片段求值到首帧，切换时必须保留当前画面。
	_timeline.stop(true)
	_content_actor = -1
	steps = []
	current_step = -1
	auxiliary.clear()
	recoil.clear()
	graves.clear()
	_recoil_start.clear()
	clear_effects()
	notes.clear()


## 行动播完后的收尾：清掉只在行动期间有意义的状态（宿主在 `finished` 里调）。
## `graves` 必须在这里清：原生 `Battle_Monster_procNext` 一收尾就换墓碑，
## 留着它会让 hp 0 的对象继续按本体画到下一手开始（表现为「死了不变墓碑」）。
func finish() -> void:
	auxiliary.clear()
	recoil.clear()
	_recoil_start.clear()
	graves.clear()
	clear_effects()


## 宿主画完一帧的特效后清场（伤害数字、道具特效、`b_effect`）。
func clear_effects() -> void:
	popups.clear()
	effect.clear()
	flashes.clear()


func drop_grave(index: int) -> void:
	graves.erase(index)


func show_passive_revival(index: int) -> void:
	drop_grave(index)
	set_idle_pose(index)
	flashes.append({"slot": index, "action": AniAction.Effect.REVIVE})


func step_count() -> int:
	return steps.size()


func is_playing() -> bool:
	return _timeline.is_playing() and current_step >= 0


## `from` 为各槽当前位移，`targets` 为对应演员；归位点是局部原点。
## 宿主在播放和暂停期间不能再写演员的 motion_offset。
func begin_return(from: Dictionary, targets: Dictionary) -> void:
	_timeline.stop(true)
	var clip := _timeline.get_animation(&"return")
	for slot in RETURN_SLOT_COUNT:
		clip.track_set_enabled(RETURN_POSITION_TRACK_BASE + slot, from.has(slot))
	for index: int in from:
		var track: int = RETURN_POSITION_TRACK_BASE + index
		var target: Control = targets[index]
		var start: Vector2 = from[index]
		clip.track_set_path(track, NodePath("%s:motion_offset" % get_path_to(target)))
		for key in clip.track_get_key_count(RETURN_WEIGHT_TRACK):
			var weight: float = clip.track_get_key_value(RETURN_WEIGHT_TRACK, key)
			clip.track_set_key_value(track, key, start * weight)
	_timeline.play(&"return")
	_timeline.advance(0.0)


func _start_timeline() -> void:
	_timeline.stop(true)
	var library := _timeline.get_animation_library(&"")
	var clip := Animation.new()
	clip.length = maxf(STEP_SECONDS, steps.size() * STEP_SECONDS)
	var track := clip.add_track(Animation.TYPE_METHOD)
	clip.track_set_path(track, NodePath("."))
	for index in steps.size():
		clip.track_insert_key(track, index * STEP_SECONDS, {"method": "_apply", "args": [index]})
	if library.has_animation(&"action"):
		library.remove_animation(&"action")
	library.add_animation(&"action", clip)
	_timeline.play(&"action")
	# 怪物动画启动时也会 advance(0)：两个播放器必须在同一帧完成首次求值，
	# 否则行动时间轴跳过首个 delta，怪物会提前回卷到动作首帧。
	_timeline.advance(0.0)


func _timeline_finished(animation: StringName) -> void:
	if animation == &"return":
		return_finished.emit()
		return
	if animation != &"action" and animation != &"item":
		return
	finish()
	finished.emit()


func _apply(index: int) -> void:
	if index <= current_step or index >= steps.size():
		return
	current_step = index
	_apply_step(steps[index])
	stepped.emit()


## 一帧的全部结算：姿态与位移、命中（血／速度／状态／朝向）、回弹、墓碑、数字、特效与提示。
func _apply_step(step: Dictionary) -> void:
	if _resolve_step.is_valid():
		step["hits"] = _resolve_step.call(step)
	for resource_id: int in step.get("sounds", []):
		effect_requested.emit(resource_id)
	var actor := int(step.actor)
	var action := int(step.action)
	var counter := int(step.get("counter", current_step))
	poses[actor] = {"action": action, "frame": int(step.frame), "counter": counter,
		"looped": bool(step.get("looped", action == AniAction.Clip.IDLE)),
		"body_hidden": bool(step.get("body_hidden", false)),
		"beams": _draw_at(actor, action),
		"motion": _motion_at(actor, action, counter, int(step.get("face_target", -1)))}
	if step.has("statuses"):
		_display[actor].statuses = step["statuses"].duplicate(true)
	auxiliary.assign(step.get("auxiliary", []).duplicate(true))
	for entry: Dictionary in auxiliary:
		entry["motion"] = _placement_at(int(entry.get("origin", -1)),
			int(entry.get("action", 0)), int(entry.get("frame", 0)))
		entry["beams"] = _draw_at(int(entry.origin), int(entry.action))
	popups.clear()
	for hit: Dictionary in step.hits:
		_apply_hit(hit)
	_refresh_recoil()
	effect.clear()
	var capture: Dictionary = step.get("capture", {})
	if not capture.is_empty():
		var stage := int(capture.get("stage", BattleModel.CaptureStage.RESULT))
		capture_stage.emit(stage, int(capture.get("frame", 0)), int(capture.get("target", -1)))
		if stage == BattleModel.CaptureStage.RESULT and capture.has("effect"):
			effect = {"target": int(capture.get("target", -1)), "effect": int(capture.effect)}
	flashes.assign(step.get("flash", []))
	_append_speed_flashes(step.hits)


func _append_speed_flashes(hits: Array) -> void:
	for hit: Dictionary in hits:
		var passive_status: Dictionary = hit.get("passive_status", {})
		var status_hit: Dictionary = passive_status.get("hit", {})
		for effect_hit: Dictionary in [hit, status_hit]:
			if int(effect_hit.get("speed_loss", 0)) > 0:
				flashes.append({"slot": int(effect_hit.target), "action": AniAction.Effect.SLOW})


func _apply_hit(hit: Dictionary) -> void:
	var index := int(hit.target)
	# 受击方切受击动作；`revision` 变了 `Pose` 才从头播（同一次受击的后续帧不重头）。
	if int(hit.damage) >= 0:
		poses[index] = {"action": AniAction.Clip.DAMAGED, "frame": 0, "revision": current_step + 1}
	# 受击回弹从这个命中步重新计时（原生重播受击动作会让 `same_animation_request_count` 进位）。
	if int(hit.damage) >= 0:
		_recoil_start[index] = current_step
	_display[index].hp = clampi(int(_display[index].hp) - int(hit.damage), 0,
		int(_display[index].max_hp))
	if int(_display[index].hp) <= 0:
		graves[index] = true
	_display[index].speed -= int(hit.get("speed_loss", 0))
	var damage := int(hit.damage)
	# 原生 `Param_dmg2BASIC` 的 `0x79056`：本次伤害 > 0 且相性有利／不利时推 407／408；**只有技能会推**
	# （`Param_dmg2BASIC` 的唯一调用点是 `Battle_Skill_init`），一次行动同一条只推一次。
	var strength := int(hit.get("strength", 0))
	if damage > 0 and bool(hit.get("skill", false)) and \
			(strength == ATTRIBUTE_ADVANTAGE or strength == ATTRIBUTE_DISADVANTAGE) and \
			not _reported_strength.has(strength):
		_reported_strength[strength] = true
		notes.append({"kind": "attribute", "strength": strength})
	var passive_status: Dictionary = hit.get("passive_status", {})
	if not passive_status.is_empty():
		var status_hit: Dictionary = passive_status.hit
		var status_target: int = int(status_hit.target)
		if status_hit.has("statuses"):
			_display[status_target].statuses = status_hit.statuses.duplicate(true)
		_display[status_target].speed -= int(status_hit.get("speed_loss", 0))
		if bool(status_hit.get("poison", false)):
			_display[status_target].hp = maxi(0, int(_display[status_target].hp) - int(status_hit.damage))
			if int(_display[status_target].hp) <= 0:
				graves[status_target] = true
			popups.append({"target": status_target, "damage": int(status_hit.damage), "critical": false})
	# 中毒的即时一跳（`Param_dmgPOISON` → `Param_dmgNUMBER`）也出红色数字。
	if damage >= 0 and (not hit.has("status") or bool(hit.get("poison", false))):
		popups.append({"target": index, "damage": damage,
			"critical": bool(hit.get("critical", false))})
		# 抖动只属于「暴击且真掉血」（原生 `v9 > 0` 且暴击倍率非 0），MISS 不抖。
		if damage > 0 and bool(hit.get("critical", false)):
			hit_shake.emit()
	elif damage < 0:
		popups.append({"target": index, "damage": damage, "critical": false})
	if hit.has("statuses"):
		_display[index].statuses = hit.statuses.duplicate(true)
	if not _has_later_hit(index):
		_display[index].direction = _ball_at(index).get("direction", _display[index].direction)


func _has_later_hit(index: int) -> bool:
	for later in range(current_step + 1, steps.size()):
		if index in steps[later].get("scheduled_targets", []):
			return true
		for other: Dictionary in steps[later].hits:
			if int(other.target) == index:
				return true
	return false


## 原生 `Battle_Monster_procCurr`：`n38->x = 编队槽` 之后按 `direction_code` 加减 knock，
## 所以受击方被打离攻击者（我方向 +x、敌方向 −x），第 5 帧回编队槽。
func _refresh_recoil() -> void:
	recoil.clear()
	for raw_index: int in _recoil_start.keys():
		var age := current_step - int(_recoil_start[raw_index])
		if age >= HIT_RECOIL.size():
			_recoil_start.erase(raw_index)
			# 原生 `n4 > 4` 分支 `Object_objANI(obj, 0)`：受击动作播完必须回待机。
			if not graves.has(raw_index):
				poses[raw_index] = {"action": AniAction.Clip.IDLE, "frame": 0}
			continue
		var direction := -1
		if raw_index >= 3:
			direction = 1
		recoil[raw_index] = int(HIT_RECOIL[maxi(age, 0)]) * direction


## 一帧的位移：定位读精灵场景的 `BattleMotion` 轨道，冲刺读片段的 `metadata/battle_dash`。
## 返回 `Vector4(x, y, mode, dash)`，`dash` 已按阵营取好符号（我方朝 −x、敌方朝 +x）。
##
## 冲刺为什么不能烤进轨道：原生 `case 20／21` 按**动作内绝对帧号 n** 累计
## （`x += dash * (n + k)`），而片段会被 `procNext` 重播（绿海龟技能第二段 4 帧 × 4 遍），
## n 跨遍增长、`frame_index` 每遍回卷；逐帧烤会在每遍回卷时把位移弹回起点（来回滚动）。
## 没轨道就是「这一手不动」（例如墓碑只播待机），并报一次错。
func _motion_at(index: int, action: int, counter: int, face_target := -1) -> Vector4:
	var ball := _ball_at(index)
	if ball.is_empty():
		return Vector4.ZERO
	var identity := MonsterAnimation.battle_identity_for(int(ball.species), BattleModel.is_awakened(ball))
	var frames: Variant = MonsterAnimation.motion_frames(identity).get(action, [])
	if not frames is Array or (frames as Array).is_empty():
		_warn_missing_motion(identity, action)
		return Vector4.ZERO
	var value: Vector4 = frames[counter % (frames as Array).size()]
	# Battle_Monster_procPosition:39–46 在 form 1 按目标槽转向，先于 procCurr 冲刺。
	# 目标已在状态递减前选定，不能再根据魅惑是否仍在判断。
	if int(value.z) == 1 and face_target >= 0:
		_display[index].direction = BattleModel.direction_toward_slot(face_target)
	var dash := 0.0
	var pair: Vector2i = MonsterAnimation.battle_dash(identity).get(action, Vector2i.ZERO)
	if pair.x != 0:
		dash = float(pair.x * (counter + pair.y))
	# 轨道里的 `w` 是作者写的追加位移（幅值，两边共用），与冲刺一样按方向取符号。
	var sign := 1.0
	if int(_display[index].direction) == BattleSide.Code.PLAYER:
		sign = -1.0
	return Vector4(value.x, value.y, value.z, (dash + value.w) * sign)


func _draw_at(index: int, action: int) -> Dictionary:
	var ball := _ball_at(index)
	if ball.is_empty():
		return {}
	return BattleActionProfile.draw_animation_frames(
		int(ball.species), action, BattleModel.is_awakened(ball))


## 只取定位（不含冲刺）：分身用——它的冲刺已经由模型算在 `aux["offset"]` 里了。
func _placement_at(index: int, action: int, frame: int) -> Vector4:
	var ball := _ball_at(index)
	if ball.is_empty():
		return Vector4.ZERO
	var identity := MonsterAnimation.battle_identity_for(int(ball.species), BattleModel.is_awakened(ball))
	var frames: Variant = MonsterAnimation.motion_frames(identity).get(action, [])
	if not frames is Array or (frames as Array).is_empty():
		_warn_missing_motion(identity, action)
		return Vector4.ZERO
	var value: Vector4 = frames[frame % (frames as Array).size()]
	return Vector4(value.x, value.y, value.z, 0.0)


static var _warned_motion: Dictionary = {}


static func _warn_missing_motion(identity: String, action: int) -> void:
	var key := "%s#%d" % [identity, action]
	if _warned_motion.has(key):
		return
	_warned_motion[key] = true
	push_error("缺少战斗位移轨道：%s 的动作 %d 没有 `BattleMotion:position`，这一手将原地不动。"
		% [identity, action])


func _ball_at(index: int) -> Dictionary:
	if index < 0 or index >= _balls.size():
		return {}
	return _balls[index]



func _emit_return_revival() -> void:
	return_revival_due.emit()
