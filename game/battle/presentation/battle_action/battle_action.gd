extends Node

## 一手行动的演出：时间轴、步骤游标与这一手期间的全部逐帧状态。
##
## 链路：`battle.act()` 生成行动步骤 → `play()` 创建时间轴（每步 0.05 秒一个 method key）→
## `_apply()` 在命中帧调用模型结算并更新显示状态，`emit stepped` 后宿主重画；行动播完
## `emit finished`，宿主进 POSITION；回槽滑行也由这里的 `return` 片段逐帧推进。
##
## 「一帧里怪站在哪、挨打弹多远、冲刺多少」这些数值只在本文件合成：
## - 定位（贴身／落点）：精灵场景的 `BattleMotion` 轨道（转换器从原生 `Battle_Monster_procPosition`
##   的帧附加字节烤入；原生手写精灵自己写轨道）；
## - 冲刺：片段元数据 `metadata/battle_dash` 的 `(dash, k)`，运行时按**动作内绝对帧号 n**
##   算 `dash * (n + k)`（原生 `Battle_Monster_00NN_procCurr` 的 `case 20／21`）。它不能逐帧
##   烤进轨道：片段会被 `procNext` 重播（绿海龟技能第二段 4 帧 × 4 遍），逐帧烤会在每遍回卷时
##   把位移弹回起点（表现为来回滚动）；
## - 受击回弹：`HIT_RECOIL`（原生 `Battle_Monster_procCurr` 的 `animation_id == 12` 分支）。
## 结果形态由 `field` 直接落地（`poses[槽].motion` 的 mode/x/y/dash 与 `shifts`），它不反查物种表。
##
## 宿主约定：`display` 数组由宿主持有、本模块就地改它的血／速度／状态／朝向（同一个数组对象），
## 所以宿主在行动期间读到的就是本帧的显示状态；`notes` 只给「该推哪条提示」的语义事件，
## 文案与文本资源仍归宿主。
## `procDraw` 的附加光柱不在 ANI 图层里：`beams` 按本体／分身自己的动作和绝对帧号
## 从物种资源取出，场地交给通用色带组件；不能仅播放 ANI 的光柱末端贴图。

signal stepped
signal finished
signal return_stepped(frame: int)
signal return_finished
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
const CosineMotion = preload("res://engine/anim/cosine_motion/cosine_motion.gd")
## 原生 `Battle._strength`（`Param_attrStrength`）的三档：1 有利、−1 不利、0 无关。
const ATTRIBUTE_ADVANTAGE := 1
const ATTRIBUTE_DISADVANTAGE := -1

## 原生每游戏帧 50 ms（`EFC_thrSPEED` 的基准档）；一个行动步就是一帧。
const STEP_SECONDS := FramePacing.NATIVE_FRAME_SECONDS
## 原生状态 25 POSITION（`Battle_Position_mRun`）：每帧 `x = (编队槽 + 当前x) / 2` 的半程收敛，
## `run_counter > 10` 才切下一位行动者，所以是 11 帧滑回去（0.05 秒/帧 ≈ 0.55 秒）。
const RETURN_FRAMES := 11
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
## POSITION 阶段每槽的滑回偏移（`field` 的 `shifts`）。
var shifts: Dictionary = {}
var return_frame := 0

var _return_offsets: Dictionary = {}
var _recoil_start: Dictionary = {}
var _reported_strength: Dictionary = {}
var _reported_passive: Dictionary = {}
var _balls: Array = []
var _display: Array = []
var _resolve_step: Callable

@onready var _timeline: AnimationPlayer = $Timeline


func _ready() -> void:
	_timeline.animation_finished.connect(_timeline_finished)


## 重摆各槽的待机姿态（回合开始、回槽收尾用）。空槽保留空字典。
func reset_poses(balls: Array) -> void:
	poses.clear()
	for index in range(balls.size()):
		var ball: Dictionary = balls[index]
		poses.append({} if ball.is_empty() else {"action": AniAction.Clip.IDLE, "frame": 0})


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
	steps = new_steps
	_display = display
	_balls = balls
	_resolve_step = resolve_step
	current_step = -1
	auxiliary.clear()
	recoil.clear()
	graves.clear()
	shifts.clear()
	_recoil_start.clear()
	_reported_strength.clear()
	_reported_passive.clear()
	clear_effects()
	notes.clear()
	if steps.is_empty():
		return
	_apply(0)
	_start_timeline()


func stop() -> void:
	steps = []
	current_step = -1
	auxiliary.clear()
	recoil.clear()
	graves.clear()
	shifts.clear()
	_recoil_start.clear()
	clear_effects()
	notes.clear()
	_timeline.stop()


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


func step_count() -> int:
	return steps.size()


func is_playing() -> bool:
	return _timeline.is_playing() and current_step >= 0


## 表现插值只读行动时间轴，不改变结算帧；定位模式切换仍在关键帧瞬时生效。
func visual_poses() -> Array[Dictionary]:
	var result: Array[Dictionary] = poses.duplicate()
	if _timeline.current_animation != &"action" or current_step < 0 \
			or current_step + 1 >= steps.size():
		return result
	var current: Dictionary = steps[current_step]
	var next: Dictionary = steps[current_step + 1]
	var actor := int(current.actor)
	if int(next.actor) != actor or int(next.action) != int(current.action) \
			or actor < 0 or actor >= poses.size() or not poses[actor].has("motion"):
		return result
	var from: Vector4 = poses[actor].motion
	var to := _motion_at(actor, int(next.action), int(next.get("counter", current_step + 1)))
	if int(from.z) != int(to.z):
		return result
	var amount := CosineMotion.weight(_frame_progress(current_step))
	result[actor] = poses[actor].duplicate()
	result[actor]["motion"] = from.lerp(to, amount)
	return result


func visual_recoil() -> Dictionary:
	var result := recoil.duplicate()
	if _timeline.current_animation != &"action" or current_step < 0:
		return result
	var amount := CosineMotion.weight(_frame_progress(current_step))
	for index: int in recoil:
		var next_age := current_step - int(_recoil_start[index]) + 1
		var next := 0.0
		if next_age < HIT_RECOIL.size():
			next = float(HIT_RECOIL[next_age]) * (1.0 if index >= 3 else -1.0)
		result[index] = lerpf(float(recoil[index]), next, amount)
	return result


func visual_auxiliary() -> Array[Dictionary]:
	var result: Array[Dictionary] = auxiliary.duplicate()
	if _timeline.current_animation != &"action" or current_step < 0 \
			or current_step + 1 >= steps.size():
		return result
	var next: Array = steps[current_step + 1].get("auxiliary", [])
	var progress := _frame_progress(current_step)
	for index in mini(auxiliary.size(), next.size()):
		var from: Dictionary = auxiliary[index]
		var target: Dictionary = next[index]
		if int(from.get("origin", -1)) != int(target.get("origin", -1)) \
				or int(from.get("target", -1)) != int(target.get("target", -1)) \
				or int(from.get("action", 0)) != int(target.get("action", 0)):
			continue
		var motion: Vector4 = from.motion
		var next_motion := _placement_at(int(target.get("origin", -1)),
			int(target.get("action", 0)), int(target.get("frame", 0)))
		if int(motion.z) != int(next_motion.z):
			continue
		result[index] = from.duplicate()
		result[index]["motion"] = motion.lerp(next_motion, CosineMotion.weight(progress))
		result[index]["offset"] = CosineMotion.between(from.get("offset", Vector2.ZERO),
			target.get("offset", Vector2.ZERO), progress)
	return result


func visual_shifts() -> Dictionary:
	var result := shifts.duplicate()
	if _timeline.current_animation != &"return":
		return result
	var progress := _frame_progress(return_frame)
	for index: int in shifts:
		var from: Vector2 = shifts[index]
		var to := Vector2(float(int(from.x / 2.0)), float(int(from.y / 2.0)))
		result[index] = CosineMotion.between(from, to, progress)
	return result


func _frame_progress(frame: int) -> float:
	return clampf((_timeline.current_animation_position - frame * STEP_SECONDS) / STEP_SECONDS,
		0.0, 1.0)


## 开始 POSITION 回槽：`from` 是各槽当前画出来的偏移（宿主的 `$Field.actor_shift`）。
func begin_return(from: Dictionary) -> void:
	shifts.clear()
	_return_offsets.clear()
	for index: int in from.keys():
		shifts[index] = from[index]
		_return_offsets[index] = from[index]
	return_frame = 0
	_start_return_clip()
	_timeline.play(&"return")


func _start_timeline() -> void:
	var library := AnimationLibrary.new()
	var clip := Animation.new()
	clip.length = maxf(STEP_SECONDS, steps.size() * STEP_SECONDS)
	var track := clip.add_track(Animation.TYPE_METHOD)
	clip.track_set_path(track, NodePath("."))
	for index in steps.size():
		clip.track_insert_key(track, index * STEP_SECONDS, {"method": "_apply", "args": [index]})
	library.add_animation(&"action", clip)
	_add_return_clip(library)
	_timeline.stop()
	if _timeline.has_animation_library(&""):
		_timeline.remove_animation_library(&"")
	_timeline.add_animation_library(&"", library)
	_timeline.play(&"action")
	# 怪物动画启动时也会 advance(0)：两个播放器必须在同一帧完成首次求值，
	# 否则行动时间轴跳过首个 delta，怪物会提前回卷到动作首帧。
	_timeline.advance(0.0)


func _add_return_clip(library: AnimationLibrary) -> void:
	var glide := Animation.new()
	glide.length = RETURN_FRAMES * STEP_SECONDS
	var track := glide.add_track(Animation.TYPE_METHOD)
	glide.track_set_path(track, NodePath("."))
	for index in range(1, RETURN_FRAMES + 1):
		glide.track_insert_key(track, index * STEP_SECONDS,
			{"method": "_apply_return_step", "args": [index]})
	library.add_animation(&"return", glide)


func _start_return_clip() -> void:
	if _timeline.has_animation(&"return"):
		return
	var library := AnimationLibrary.new()
	_add_return_clip(library)
	if _timeline.has_animation_library(&""):
		_timeline.remove_animation_library(&"")
	_timeline.add_animation_library(&"", library)


func _timeline_finished(animation: StringName) -> void:
	if animation != &"action":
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
		"beams": _draw_at(actor, action),
		"motion": _motion_at(actor, action, counter)}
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
	# 被动发动（原生 `Param_dmg1PASSIVE` 的两处 `Param_atkPASSIVE`）：按「一次行动每只一条」推。
	for owner: int in hit.get("activated_passives", []):
		if _reported_passive.has(owner):
			continue
		_reported_passive[owner] = true
		notes.append({"kind": "passive", "owner": owner})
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
		recoil[raw_index] = int(HIT_RECOIL[maxi(age, 0)]) * (1 if raw_index >= 3 else -1)


## 一帧的位移：定位读精灵场景的 `BattleMotion` 轨道，冲刺读片段的 `metadata/battle_dash`。
## 返回 `Vector4(x, y, mode, dash)`，`dash` 已按阵营取好符号（我方朝 −x、敌方朝 +x）。
##
## 冲刺为什么不能烤进轨道：原生 `case 20／21` 按**动作内绝对帧号 n** 累计
## （`x += dash * (n + k)`），而片段会被 `procNext` 重播（绿海龟技能第二段 4 帧 × 4 遍），
## n 跨遍增长、`frame_index` 每遍回卷；逐帧烤会在每遍回卷时把位移弹回起点（来回滚动）。
## 没轨道就是「这一手不动」（例如墓碑只播待机），并报一次错。
func _motion_at(index: int, action: int, counter: int) -> Vector4:
	var ball := _ball_at(index)
	if ball.is_empty():
		return Vector4.ZERO
	var identity := MonsterAnimation.battle_identity(int(ball.species))
	var frames: Variant = MonsterAnimation.motion_frames(identity).get(action, [])
	if not frames is Array or (frames as Array).is_empty():
		_warn_missing_motion(identity, action)
		return Vector4.ZERO
	var value: Vector4 = frames[counter % (frames as Array).size()]
	var dash := 0.0
	var pair: Vector2i = MonsterAnimation.battle_dash(identity).get(action, Vector2i.ZERO)
	if pair.x != 0:
		dash = float(pair.x * (counter + pair.y))
	# 轨道里的 `w` 是作者写的追加位移（幅值，两边共用），与冲刺一样按方向取符号。
	var sign := -1.0 if int(ball.direction) == BattleSide.Code.PLAYER else 1.0
	return Vector4(value.x, value.y, value.z, (dash + value.w) * sign)


func _draw_at(index: int, action: int) -> Dictionary:
	var ball := _ball_at(index)
	return {} if ball.is_empty() else BattleActionProfile.draw_animation_frames(int(ball.species), action)


## 只取定位（不含冲刺）：分身用——它的冲刺已经由模型算在 `aux["offset"]` 里了。
func _placement_at(index: int, action: int, frame: int) -> Vector4:
	var ball := _ball_at(index)
	if ball.is_empty():
		return Vector4.ZERO
	var identity := MonsterAnimation.battle_identity(int(ball.species))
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



## 状态 25 的每一帧：半程收敛（原生整数除法向 0 截断），`run_counter > 10` 才收尾。
func _apply_return_step(frame_number: int) -> void:
	return_frame = frame_number
	for index: int in _return_offsets.keys():
		var offset: Vector2 = _return_offsets[index]
		_return_offsets[index] = Vector2(float(int(offset.x / 2.0)), float(int(offset.y / 2.0)))
		shifts[index] = _return_offsets[index]
	# 原生要 `run_counter > 10` 才切下一位，所以恰好归零也不提前结束。
	if return_frame >= RETURN_FRAMES:
		_timeline.stop()
		shifts.clear()
		_return_offsets.clear()
		return_frame = 0
		return_finished.emit()
		return
	return_stepped.emit(frame_number)
