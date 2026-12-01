extends Node

## 一手行动的演出：时间轴、步骤游标与这一手期间的全部逐帧状态。
##
## 链路：`battle.act()` 出一整手 `steps`（模型只算数值）→ `play()` 生成时间轴（每步 0.05 秒
## 一个 method key）→ `_apply()` 每步更新本模块的状态并 `emit stepped`，宿主重画；行动播完
## `emit finished`，宿主进 POSITION；回槽滑行也由这里的 `return` 片段逐帧推进。
##
## 「一帧里怪站在哪、挨打弹多远、冲刺多少」这些公式只在本文件：
## - 定位形态：`BattleActionProfile.command()`（原生 `Battle_Monster_procPosition` 读 ANI 帧附加字节）；
## - 冲刺：`BattleModel.dash_offset` 的 `dash * (n + k)`（原生 `Battle_Monster_00NN_procCurr` 的
##   `case 20／21`），系数由 `BattleActionProfile.segments()` 反查该段；
## - 受击回弹：`HIT_RECOIL`（原生 `Battle_Monster_procCurr` 的 `animation_id == 12` 分支）。
## 结果形态由 `field` 直接落地（`poses[槽].command`／`.dash`／`shifts`），它不再反查物种表。
##
## 宿主约定：`display` 数组由宿主持有、本模块就地改它的血／速度／状态／朝向（同一个数组对象），
## 所以宿主在行动期间读到的就是本帧的显示状态；`notes` 只给「该推哪条提示」的语义事件，
## 文案与文本资源仍归宿主。

signal stepped
signal finished
signal return_stepped(frame: int)
signal return_finished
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
## 原生状态 25 POSITION（`Battle_Position_mRun`）：每帧 `x = (编队槽 + 当前x) / 2` 的半程收敛，
## `run_counter > 10` 才切下一位行动者，所以是 11 帧滑回去（0.05 秒/帧 ≈ 0.55 秒）。
const RETURN_FRAMES := 11
## 原生 `Battle_Monster_procCurr` 的受击回弹表：`animation_id == 12` 时按受击帧号取值，
## 第 5 帧起回槽（`n4 > 4` → `animation_id = 0`）。
const HIT_RECOIL := [8, 6, 4, 2, 0]

var steps: Array = []
var current_step := -1
## 每槽本帧姿态。`field` 直接读：`action`／`frame`／`command`（定位形态）／`dash`（冲刺位移）。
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
func play(new_steps: Array, display: Array, balls: Array) -> void:
	steps = new_steps
	_display = display
	_balls = balls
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
func finish() -> void:
	auxiliary.clear()
	recoil.clear()
	_recoil_start.clear()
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
	var actor := int(step.actor)
	var action := int(step.action)
	var counter := int(step.get("counter", current_step))
	poses[actor] = {"action": action, "frame": int(step.frame), "counter": counter,
		"command": _command_of(actor, action, int(step.frame)),
		"dash": _dash_of(actor, action, counter)}
	# 原生手写精灵把「一帧站在哪」写在自己的场景动画里（`BattleMotion` 轨道）：有就用它，
	# 没这条轨道（老 ANI 场景）才走表里的 form／code 与 dash。两者互斥，`field` 不必判断。
	var motion := _motion_of(actor, action)
	if not motion.is_empty():
		poses[actor]["offset"] = motion[counter % motion.size()]
	if step.has("statuses"):
		_display[actor].statuses = step["statuses"].duplicate(true)
	auxiliary.assign(step.get("auxiliary", []).duplicate(true))
	for entry: Dictionary in auxiliary:
		entry["command"] = _command_of(int(entry.get("origin", -1)),
			int(entry.get("action", 0)), int(entry.get("frame", 0)))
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
	poses[index] = {"action": AniAction.Clip.DAMAGED, "frame": 0, "revision": current_step + 1}
	# 受击回弹从这个命中步重新计时（原生重播受击动作会让 `same_animation_request_count` 进位）。
	_recoil_start[index] = current_step
	_display[index].hp = maxi(0, int(_display[index].hp) - int(hit.damage))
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
	if hit.has("statuses"):
		_display[index].statuses = hit.statuses.duplicate(true)
	if not _has_later_hit(index):
		_display[index].direction = _ball_at(index).get("direction", _display[index].direction)


func _has_later_hit(index: int) -> bool:
	for later in range(current_step + 1, steps.size()):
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


func _command_of(index: int, action: int, frame: int) -> Vector2i:
	var ball := _ball_at(index)
	if ball.is_empty():
		return Vector2i.ZERO
	return BattleActionProfile.command(
		MonsterAnimation.battle_identity(int(ball.species)), action, frame)


## 该帧的冲刺位移：原生 `Battle_Monster_00NN_procCurr` 的 `case 20／21` 每帧把 x 推
## `dash * (n + k)`，系数与 k 只取决于 (物种, animation_id)，所以按动作号反查分段。
## `n` 是动作内绝对帧号（换段清 0，由模型带在 `counter` 里），不是整回合步号。
func _dash_of(index: int, action: int, counter: int) -> float:
	var ball := _ball_at(index)
	if ball.is_empty():
		return 0.0
	for skill: bool in [false, true]:
		for segment: Dictionary in BattleActionProfile.segments(int(ball.species), skill):
			if AniAction.action_of(int(segment["animation"])) != action:
				continue
			return BattleModel.dash_offset(int(ball.direction), counter,
				int(segment["dash"]), int(segment["dash_addend"]))
	return 0.0


func _ball_at(index: int) -> Dictionary:
	if index < 0 or index >= _balls.size():
		return {}
	return _balls[index]


## 该物种该动作的逐帧位移（原生精灵自带）；没有声明就返回空数组，表示走表里的定位指令。
func _motion_of(index: int, action: int) -> Array:
	var ball := _ball_at(index)
	if ball.is_empty():
		return []
	var frames: Variant = MonsterAnimation.motion_frames(
		MonsterAnimation.battle_identity(int(ball.species))).get(action, [])
	return frames if frames is Array else []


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
