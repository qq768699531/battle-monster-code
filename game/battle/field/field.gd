extends Control
## 战斗场地：背景、站位、目标光标与受击表现。
## 背景和前景分别在 400×240 的透明视口内合成后整体缩放，避免非整数缩放时拼块露缝。
## 两个视口夹住战斗对象；顶层单图保留在视口外，使加色仍与场上对象混合。
## 镜头曲线与时钟归 CameraPlayer；换焦点保留当前连续位置，轨道每次采样同步移动所有世界表现，
## 不等战斗关键帧重画，避免背景先动、精灵和命中特效随后闪回。

signal target_pressed(index: int)
signal target_accepted(index: int)
signal content_hit_requested(hit_id: StringName, target: int)
signal content_clone_requested(clone_id: StringName)
signal content_sound_requested(sound_id: int)
signal content_sequence_finished
signal content_clone_finished(slot: int)
signal content_reaction_finished(actor: int)
## 战斗结果阶段：底部友方怪物信息按原生平方序列滑出屏幕后发出。
signal hud_exit_finished

const PoseScene = preload("res://game/battle/presentation/pose/pose.tscn")
const DamageNumberScene = preload("res://game/battle/presentation/damage_number/damage_number.tscn")
const HitEffectScene = preload("res://game/battle/presentation/hit_effect/hit_effect.tscn")
const HitEffect = preload("res://game/battle/presentation/hit_effect/hit_effect.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const ItemEffect = preload("res://game/battle/combat/item_effect/item_effect.gd")
## 原生站位表 `Battle_objGetPosition` 的 10 个世界坐标槽（rodata 0x97864），
## 选槽规则见 `Battle_objGetPosition2`：我方 8／10／12、敌方 3／5／7，各自减去实际人数，
## 因此 1～2 只在战时会被摆到整列中间。减去战斗镜头偏移后即 400×240 屏幕坐标。
const ACTOR_SLOT_WORLD := [
	Vector2(120, 182), Vector2(120, 203), Vector2(111, 223), Vector2(120, 243),
	Vector2(120, 264), Vector2(283, 182), Vector2(283, 203), Vector2(292, 223),
	Vector2(283, 243), Vector2(283, 264),
]
const ACTOR_SLOT_ENEMY := [3, 5, 7]
const ACTOR_SLOT_PARTY := [8, 10, 12]
## 捕获演出的槽位（`Battle_Capture_Action_init`）：目标被摆到 2 号槽，主角对象（`hero/h_b_01`）
## 建在 7 号槽，两者都按 `Battle_objGetPosition` 的 `distance 10` 往自己那一侧推。
const CAPTURE_TARGET_SLOT := 2
const CAPTURE_HERO_SLOT := 7
const CAPTURE_SLOT_DISTANCE := 10
## `Battle_Capture_Hide_mRun`：非目标对象每帧按 `-5 × run_counter` 的 `distance` 往外侧退。
const CAPTURE_HIDE_STEP := 5
## `Object_drawSPRITE` 的 `extended_state[535]`（淡出）档：1..3 → 192／128／64，4 起不画。
const CAPTURE_FADE_OUT := [192, 128, 64, 0]
## `extended_state[534]`（淡入）档：1..4 → 64／128／192／256，之后保持不透明。
const CAPTURE_FADE_IN := [64, 128, 192, 256]
## 主角投球：`Battle_Hero_resLOAD` 载入 `hero/h_b_01`，`Battle_Hero_procAction` 把
## animation_id 18 映射成 ANI 动作 1；场景帧距就是原生帧距（0.05 秒），播放倍率恒 1。
const CAPTURE_HERO_IDENTITY := "hero/h_b_01"
const CAPTURE_THROW_ACTION := 1
## 战斗加载的镜头焦点：`BattleCanvas_load:39-40` 把它写进 `BattleData + 41318／41319`
## 后调 `Battle_mapCAMERA(202, 244, 1)`。全库只有这一处写那份焦点（`probe_ida.writers`），
## `Battle_mapFOCUS:13-16` 固定读它——所以状态 25 POSITION 的镜头回到这个值。
const LOAD_FOCUS := Vector2(202, 244)
## 原生 `BattleCanvas_load` 把焦点设成 (202, 244) 后调用
## `Battle_mapCAMERA(202, 244, 1)`：400×240 下 x 取 `400 - width`、y 取 `320 - height`，
## 末尾再各加 2，得到相机原点 (2, 82)。背景四层与对象共用同一原点，见 `Battle_mapDraw`。
const BATTLE_CAMERA := Vector2(2, 82)
const BattleBackdrop = preload("res://game/battle/presentation/battle_backdrop/battle_backdrop.gd")
## 阵亡墓碑使用独立的表现标识，不占用物种号。原素材是「十字墓碑 + 英雄影子」，
## 32×40、只有一个动作。原生 `Object_drawSPRITE` 对 animation_id 19 的 kind 12 对象调用
## `Object_drawCOPY(..., 18, -1, 19, ...)`：十进制 18 即 0x12（`Battle_Cross` 加载
## `mon2/m_b_999_1`），并把原对象的 `direction_code` 原样交给副本；该 kind 仍按
## `direction_code == 1` 镜像，所以墓碑沿用对象自身朝向，不按阵营或槽位重算。
const GRAVE_IDENTITY := "special/battle_grave"
## 一次性表现（伤害数字、命中迸发、分身）的固定槽位数。原生每次命中都新建 kind 14 对象
## （`Param_dmgNUMBER`／`Param_atkEFFECT`）、每个敌人各建一具分身（`Object_objCreate`），
## 工程改成**开局建满、运行期只按序循环复用、不新建不销毁**：实例化与释放都会打断该帧的播放，
## 连续命中时表现为技能／攻击抖动（bm-P1-27）。战斗里同时受击的对象最多 6 个，
## 一步之内最多 6 处伤害数字、6 个命中迸发、6 具分身，所以每池 6 个槽。
## 层级：`field.tscn` 里 `Popups`（伤害数字）排在 `Foreground`／`Top` 之后——原版数字和战斗对象
## 一起走 `Battle_objDraw()`／`Object_procDRAW`，会被背景的前景／顶层层盖住；这里把数字上提到这两层
## 之上，保证任何贴图都不会吃掉数字（`Hits`、`Effects` 仍留在 `Actors` 之后、背景层之前）。
const TRANSIENT_SLOTS := 6
## 目标横幅文字的抖动（bm-P1-33）：原生 `Battle_Target_mPaint` 把文字基线偏移取成
## `*((_DWORD *)&unk_97C8C + 帧计数字段 + 30)`，帧计数字段是 `BattleData.run_counter` 的 +3 号槽：
## `BattleCanvas_SetNext` 进状态与 `Battle_Target_mKeyPressed` 换目标时清 0，`Battle_Target_mRun`
## 每帧 +1 到 9。表里 `0x97D08／0x97D0C／0x97D10` 三个 int32 是 −2、+2、−1（第 4 帧起不偏移）。
## 关键帧压缩在 `field.tscn` 的 `Hud/TargetShake`（0.05 秒一步，末帧回原位），脚本只在换目标时 `play()`。
const TARGET_SHAKE_OFFSETS: Array[int] = [-2, 2, -1]
const TARGET_SHAKE_CLIP := &"target_shake"
## 目标横幅淡入由场景的 TargetFade 按 `Battle_Target_mPaint` 的两帧半透明时序播放，
## 不依赖镜头或其他战斗画面刷新。
## 目标光标的横向距离：原生 `Battle_Target_mPaint` 传 `n40: 40` 给
## `Battle_objPOS`，我方（`direction_code == 1`）取 `x - 40`、敌方取 `x + 40`。
const TARGET_CURSOR_OFFSET := 40.0
## 位移数据的 `mode`（`Vector4(x, y, mode, dash)` 的 z）：1 = 相对受击者摆位（`x` 就是原生
## `Battle_Monster_procPosition` 的 a4，`code 0／1／2` → 160／17／0）；0 = 相对自己编队槽。
## 数值由行动模块（`battle_action`）从精灵场景的 `BattleMotion` 轨道取，本层只落地坐标。
const MOTION_TARGET := 1
## `$Effects` 里每个池化姿势当前画的是哪一具分身（`origin/target/action`），换对象时才重播动作。
const CLONE_KEY := &"clone_key"
## 技能态底图压暗的四档：原生 `Battle_mapDraw` 在 `n4 > 0` 时把 `n4` 折成 `v9 = {208, 160, 112, 64}`
## 的一档，交给 `JC_grpSetMODE(GRP_MODE_MULTIPLY_COLOR, 分量 << 16 | 分量 << 8 | 分量)`，只作用在底图
## 那四次 `Object_drawBASIC(…, 15, 0, 动画号, …)` 上——`Battle_objDraw()` 画在两次压暗之间、
## `JC_grpReset()` 之后，所以战斗对象不受影响，HUD 与伤害数字更不在 `Battle_mapDraw` 里。
## `EFC_pixel_MULTIPLY_COLOR_Proc` 逐通道乘 `分量 / 256`（5 位通道 `(分量 >> 3) / 32`、6 位通道
## `(分量 >> 2) / 64`，折算后都是 `/ 256`），所以底图节点的 `modulate` 直接取 `分量 / DIM_SCALE`
## （`modulate` 会乘到三个底图子树里的每个 Sprite2D 上，`self_modulate` 不会）。
## 档位值在这里具名，`field.tscn` 的 `dim` 轨道与它一致。
enum DimLevel {
	NONE = 255, ## 不进 `n4 > 0` 分支：不设 `GRP_MODE_MULTIPLY_COLOR`，等于原亮度
	FIRST = 208, ## `v9[0]`，原生 `n4 = 1`
	SECOND = 160, ## `v9[1]`，原生 `n4 = 2`
	THIRD = 112, ## `v9[2]`，原生 `n4 = 3`
	FOURTH = 64, ## `v9[3]`，原生 `n4 >= 4`（`n4 > 4` 被夹回这一档）
}
## `MULTIPLY_COLOR` 分量的分母（同 `JC_grpSetMODE` / `PixelData.mode_parameter_bits` 的 256 制）。
const DIM_SCALE := 256.0
## `Battle_Skill_mPaint` 的 `n4 = BattleData.run_counter_002c_bits - 2`，而 `run_counter` 由
## `BattleCanvas_mRun` 每帧 +1、技能态从 0 起算，所以第一档落在横幅帧号 3，四档各占 1 帧（0.05 秒）。
const DIM_FIRST_STEP := 3
## `field.tscn` 的 `DimPlayer` 里那条四档压暗动画：`Background`／`Ground`／`Foreground`／`Top` 四个底图
## 节点的 `modulate` 轨道，脚本只 `play()`／`stop()`，不逐帧算亮度。
const DIM_CLIP := &"dim"

## 当前战斗背景号（原生 `Battle_Map_resLOAD` 的 `n99`）；-1 = 还没装。
var backdrop_id := -1
var _species: Dictionary = {}
var _assets: Node
var _party_available: Array[bool] = [false, false, false]
var _has_party := false
var _resting_expanded := false
var _requested_expanded := false
var _transition_in_progress := false
var _card_base_offsets: Array[Vector2] = []
## 当前镜头原点（`MapData.camera_origin_*` 的存值口径：真原点 + (2, 2)），
## 背景、地面、前景与所有对象都减它换屏幕坐标。
var camera := BATTLE_CAMERA
var _focus := LOAD_FOCUS
var _camera_position := BATTLE_CAMERA
var _camera_from := BATTLE_CAMERA
var _camera_to := BATTLE_CAMERA
var camera_weight := 0.0:
	set(value):
		camera_weight = value
		if is_node_ready():
			_set_camera(_camera_from.lerp(_camera_to, value))
@onready var camera_player: AnimationPlayer = $CameraPlayer
## 最近一次 `present()` 的在场阵容，用来把对象序号换成编队世界坐标（镜头焦点从这里取）。
var _balls: Array = []
## 墓碑记住首次显示时的编队世界坐标。镜头与地面共用同一原点，捕获导致的重新排队不改墓位。
var _grave_positions: Dictionary[int, Vector2] = {}
## 目标光标当前指向的序号；换怪时按原生 `Battle_Target_mKeyPressed` 把帧计数清 0（重播 appear）。
var _cursor_target := -1
## 上方目标横幅当前显示的序号（−1 = 横幅没开）；换目标或重新进目标态时重播一次抖动。
var _banner_target := -1
## 进入目标态时只启动一次淡入；切换目标不重播淡入。
var _target_active := false
@onready var _target_fade: AnimationPlayer = $Hud/TargetFade
@onready var _target_caption: Control = $Hud/TargetInfo/Shake
## 结果阶段的 HUD 位移和结束时刻由场景动画共同驱动。
var _hud_exiting := false
@onready var _hud_exit_player: AnimationPlayer = $HudExitPlayer
@onready var _party_transition_player: AnimationPlayer = $Hud/TransitionPlayer
@onready var _bag_warning: Node2D = $Hud/BagWarning
## 槽位序号 → `$Actors` 的节点。绘制序按原生规则重排过（见 `_sort_actors()`），
## 所以任何地方都不能再用 `$Actors.get_child(序号)` 当代号。
var _actors: Array = []
var _scene_positions: Dictionary = {}
var _content_actor := -1
var _content_source_finished := false
var _content_clones: Dictionary = {}
## 一次性表现池的循环游标（严格轮转，不扫描空闲槽，见 `TRANSIENT_SLOTS`）。
var _popup_cursor := 0
var _hit_cursor := 0
## 底图是否正被技能态压暗（`DimPlayer` 的 `dim` 已在播），用来避免每帧重复 `play()`。
var _dimmed := false
## 捕获演出状态（原生 `Battle_Capture_Hide_*`／`Battle_Capture_Action_*` 的 extended_state 标志）：
## `_capture_target` = 被捕获对象的槽位（< 0 表示不在捕获演出里）、`_capture_hide_frame` =
## 退场帧号（< 0 表示已进入动作阶段）、`_capture_action_frame` = 动作阶段帧号（只用于前 4 帧淡入）。
var _capture_target := -1
var _capture_hide_frame := -1
var _capture_action_frame := 0
var _capture_hero := false
var _capture_throw_started := false
@onready var capture_hero: Node2D = $CaptureHero
@onready var skill_banner: Control = $SkillBanner
@onready var party_cards: Array[Control] = [$Hud/Party0, $Hud/Party1, $Hud/Party2]


func _skill_banner_finished() -> void:
	_dim_backdrop(-1)


func _ready() -> void:
	$BackdropBase/Viewport.world_2d = World2D.new()
	$BackdropFront/Viewport.world_2d = World2D.new()
	_party_transition_player.animation_finished.connect(_transition_finished)
	_hud_exit_player.animation_finished.connect(_hud_exit_finished)
	# 一次性表现的槽位开局建满：运行期只循环复用，不再临时创建／销毁。
	_fill_slots($Popups, DamageNumberScene, "Number")
	_fill_slots($Hits, HitEffectScene, "Hit")
	_fill_slots($Effects, PoseScene, "Effect")
	for node: Control in [$Hud/Current, $Hud/Skill]:
		_card_base_offsets.append(Vector2(node.offset_top, node.offset_bottom))
	for index in $Actors.get_child_count():
		var actor: Control = $Actors.get_child(index)
		_actors.append(actor)
		var slot := index
		actor.get_node("TargetHit").pressed.connect(func(): target_pressed.emit(slot))
		actor.battle_pose.monster.hit_requested.connect(_content_hit.bind(index, false))
		actor.battle_pose.monster.clone_requested.connect(_content_clone.bind(index, false))
		actor.battle_pose.monster.sound_requested.connect(_content_sound.bind(index, false))
		actor.battle_pose.monster.sequence_finished.connect(_content_finished.bind(index, false))
		actor.battle_pose.monster.animation_finished.connect(_reaction_finished.bind(index))
	for index in $Effects.get_child_count():
		var pose: Control = $Effects.get_child(index)
		pose.monster.hit_requested.connect(_content_hit.bind(index, true))
		pose.monster.clone_requested.connect(_content_clone.bind(index, true))
		pose.monster.sound_requested.connect(_content_sound.bind(index, true))
		pose.monster.sequence_finished.connect(_content_finished.bind(index, true))
	$Cursor/AnimationPlayer.animation_finished.connect(_cursor_finished)
	# 原生 ext[534] 在淡入完成后仍锁定对象 alpha，投球素材的图层透明档不能再次淡入。
	capture_hero.set_alpha_locked(true)
	capture_hero.animation_finished.connect(_capture_throw_finished)
	_set_camera(BATTLE_CAMERA)


func content_sequence_error(actor: int, clips: Array[StringName]) -> String:
	return _actors[actor].battle_pose.monster.content_sequence_error(clips)


func content_events(actor: int, clips: Array[StringName], clone_clips: Dictionary) -> Dictionary:
	return _actors[actor].battle_pose.monster.content_events(clips, clone_clips)


func play_content_sequence(actor: int, clips: Array[StringName]) -> bool:
	_content_actor = actor
	_content_source_finished = false
	_content_clones.clear()
	if not _actors[actor].battle_pose.monster.play_content_sequence(clips):
		return false
	return true


func register_content_clone(slot: int, target: int) -> void:
	_content_clones[slot] = target


func content_clone_capacity() -> int:
	return $Effects.get_child_count()


func play_content_clone(slot: int, clip: StringName) -> bool:
	var clips: Array[StringName] = [clip]
	return $Effects.get_child(slot).monster.play_content_sequence(clips)


func clear_content_sequence() -> void:
	_content_actor = -1
	_content_clones.clear()


func _content_event_active(index: int, clone: bool) -> bool:
	if not can_process() or _content_actor < 0:
		return false
	if clone:
		return _content_clones.has(index)
	return index == _content_actor


func _content_hit(hit_id: StringName, index: int, clone: bool) -> void:
	if _content_event_active(index, clone):
		var target := -1
		if clone:
			target = int(_content_clones[index])
		content_hit_requested.emit(hit_id, target)


func _content_clone(clone_id: StringName, index: int, clone: bool) -> void:
	if _content_event_active(index, clone):
		content_clone_requested.emit(clone_id)


func _content_sound(sound_id: int, index: int, clone: bool) -> void:
	if _content_event_active(index, clone):
		content_sound_requested.emit(sound_id)


func _content_finished(index: int, clone: bool) -> void:
	if not _content_event_active(index, clone):
		return
	if clone:
		_content_clones.erase(index)
		content_clone_finished.emit(index)
	else:
		_content_source_finished = true
	if _content_source_finished and _content_clones.is_empty():
		clear_content_sequence()
		content_sequence_finished.emit()


func _reaction_finished(index: int) -> void:
	if can_process() and _content_actor >= 0:
		content_reaction_finished.emit(index)


## 光标自己的动画链（原先挂在各只怪物身上）：appear 播完接循环，确认动作播完才回报选中。
func _cursor_finished(animation: StringName) -> void:
	match AniAction.action_of_clip(animation):
		AniAction.Icon.CURSOR_APPEAR:
			_play_cursor(AniAction.Icon.CURSOR_LOOP)
		AniAction.Icon.CURSOR_CONFIRM:
			target_accepted.emit(_cursor_target)


func _play_cursor(action: int) -> void:
	var player: AnimationPlayer = $Cursor/AnimationPlayer
	player.play(AniAction.clip_name(player, action))
	player.advance(0.0)


## 原生 `Battle_mapCAMERA` 的焦点→原点换算：400 宽视口把焦点 x 夹到 `[200, 200]`，
## 所以横向原点恒为 0；纵向 `clamp(focus_y, 120, 200) − 120`（舞台 320 高、可视 240）。
## 函数末尾统一 `+= 2` 存、读时 `− 2`，因此场上用的存值等于真原点 + (2, 2)。
func camera_target(focus: Vector2) -> Vector2:
	return Vector2(BATTLE_CAMERA.x, clampi(int(focus.y), 120, 200) - 118)


## 原生 Battle_mapCAMERA 每帧归还 1/4 误差；focus 场景轨道连续插值这些权重，重复焦点不重播。
## `snap` 对应 a3 != 0 的立即定位（战斗加载用 focus (202, 244) 直接落到 (2, 82)）。
func set_focus(focus: Vector2, snap: bool = false) -> void:
	_focus = focus
	var target := camera_target(focus)
	if snap:
		camera_player.stop(true)
		_camera_from = target
		_camera_to = target
		_set_camera(target)
	elif target != _camera_to:
		camera_player.stop(true)
		_camera_from = _camera_position
		_camera_to = target
		camera_player.play(&"focus")
		camera_player.advance(0.0)


func _camera_finished(_animation: StringName) -> void:
	_set_camera(_camera_to)


## 战斗加载：`BattleCanvas_load` 用 focus `LOAD_FOCUS` 立即定位到 (2, 82)。
func reset_camera() -> void:
	_grave_positions.clear()
	set_focus(LOAD_FOCUS, true)


## 加载时的焦点：`Battle_mapFOCUS` 只认这一份，状态 25 POSITION 的镜头要插回它。
func load_focus() -> Vector2:
	return LOAD_FOCUS


func camera_settled() -> bool:
	return is_equal_approx(camera.y, camera_target(_focus).y)


func _set_camera(value: Vector2) -> void:
	var previous := camera
	_camera_position = value
	camera = Vector2(Vector2i(value))
	for host: Node2D in [$BackdropBase/Viewport/Background, $BackdropBase/Viewport/Ground,
			$BackdropFront/Viewport/Foreground, $Top]:
		host.position = -camera
	var shift := previous - camera
	for actor: Control in _actors:
		actor.position += shift
	for pool: Control in [$Effects, $Popups]:
		for visual: Control in pool.get_children():
			visual.position += shift
	for visual: Node2D in $Hits.get_children():
		visual.position += shift
	$Cursor.position += shift
	capture_hero.position += shift


## 对象在本场战斗里的编队世界坐标（未减镜头），镜头焦点就是从这里取的。
## 选槽规则与 `_place_actors()` 相同：我方 8／10／12、敌方 3／5／7，各减同侧实际人数。
func slot_position(index: int) -> Vector2:
	if index < 0 or index >= _balls.size() or _balls[index].is_empty():
		return LOAD_FOCUS
	var first := 0
	var bases: Array = ACTOR_SLOT_ENEMY
	if index >= 3:
		first = 3
		bases = ACTOR_SLOT_PARTY
	var order := 0
	for other in range(first, index):
		if other < _balls.size() and not _balls[other].is_empty():
			order += 1
	return ACTOR_SLOT_WORLD[bases[order] - _side_count(_balls, first)]


func configure(assets: Node) -> void:
	_species.clear()
	for species: MonsterDefinition in assets.load_gameplay_catalog().monsters:
		_species[species.id] = species
	_assets = assets


## 原生 `BattleCanvas_load:56`：当前地图的世界地图图标决定两套候选背景，每场随机取一套，
## 再由 `Battle_Map_resLOAD` 装 a／b／c／d 四层。必须排在 `reset_camera()` 前面。
func present_backdrop(map_id: int) -> bool:
	var world_map: Variant = null
	if _assets != null and _assets.has_method("load_world_map"):
		world_map = _assets.call("load_world_map")
	backdrop_id = BattleBackdrop.id_for_icon(
		BattleBackdrop.icon_for_map(world_map, map_id), randi() % 2)
	return _fill_backdrop()


## `BattleCanvas_load` 在联网战斗中从九种背景选择，而不读取地图图标。
func present_network_backdrop() -> bool:
	backdrop_id = BattleBackdrop.id_for_network(randi() % BattleBackdrop.NETWORK_TABLE.size())
	return _fill_backdrop()


func _fill_backdrop() -> bool:
	for host: Node2D in [$BackdropBase/Viewport/Background, $BackdropBase/Viewport/Ground,
			$BackdropFront/Viewport/Foreground, $Top]:
		for child: Node in host.get_children():
			# 背景是被动图层，同帧切换后第一个子节点必须是新图层。
			child.free()
	var loaded := 0
	for role: String in BattleBackdrop.ROLES:
		var host := _backdrop_host(role)
		if host == null or not BattleBackdrop.has_layer(backdrop_id, role):
			continue
		var packed: Variant = load(BattleBackdrop.scene_path(backdrop_id, role))
		if not packed is PackedScene:
			push_error("战斗背景场景缺失：%d/%s" % [backdrop_id, role])
			continue
		var scene: Node = packed.instantiate()
		if role == "ground":
			# 离树时推进动画会留下没有退出通知可清理的纹理缓存。
			scene.ready.connect(_pick_ground_action.bind(scene), CONNECT_ONE_SHOT)
		host.add_child(scene)
		loaded += 1
	return loaded > 0


func _backdrop_host(role: String) -> Node2D:
	match role:
		"back": return $BackdropBase/Viewport/Background
		"ground": return $BackdropBase/Viewport/Ground
		"front": return $BackdropFront/Viewport/Foreground
		"top": return $Top
	return null


## 原生 `Battle_mapDraw:35-37` 的第三参是 `BattleData+82668 = rand() % 2`：2 组、4 组的地面
## 动作各有两帧，每场随机取一帧；只有一帧的（其余组）不用动。
func _pick_ground_action(scene: Node) -> void:
	var player: AnimationPlayer = scene.get_node_or_null("AnimationPlayer")
	if player == null:
		return
	var clips: Array[String] = []
	for clip: StringName in player.get_animation_list():
		if String(clip).begins_with("action_"):
			clips.append(String(clip))
	if clips.size() > 1:
		player.play(clips[randi() % clips.size()])
		player.advance(0.0)


## 原生 `Battle_Character_mRun`（状态 11）的后移是**回合开始**的抬手动作，不是行动之后：
## 「轮到这个怪物作指令」时（`Battle_Character_init` 选完行动者）每帧按 `run_counter` 重排行动方一侧，
## `Battle_objGetPosition2(序号, &x, &y, a4)` 给行动者 `a4 = -run_counter`、同侧其余
## `a4 = -5 * run_counter`；`Battle_objGetPosition` 对我方（槽 > 4）取 `x - a4`、
## 敌方取 `x + a4`，所以两边都是**后退**——行动者 1 像素／帧、其余 5 像素／帧，
## 行动者在阵型里凸出、其余让出指令窗口的位置。`run_counter > 5` 切状态 12 POISON，
## 之后 MENU／TARGET／ATTACK 都不再重排。**状态 25 POSITION 才是回位**：每帧
## `x = (编队槽 + 当前x) / 2`、`y = (槽y + 当前y) / 2` 半程收敛（整数除法向 0 截断），
## `run_counter > 10` 才切下一位行动者，所以后移位是「滑」回槽位的（25 → 12 → 6 → 3 → 1 → 0）。
## 工程回槽的半程关键帧与时长由 `battle_action.tscn` 定义。
## `animation_id` 13／19 不在场时不参与。
##
## 受击回弹是原生唯一会挪动战斗对象的逐帧位移：`Battle_Monster_procCurr` 只在
## `animation_id == 12`（受击）时先把坐标写回编队槽 `Battle_objGetPosition2(序号, …, a4: 0)`，
## 再按 `n4 = same_animation_request_count * frame_count + frame_index` 查表 `{8,6,4,2,0}`
## 推开：`direction_code == 1`（我方）`x += knock`、`== 2`（敌方）`x -= knock`，所以受击方被
## **打离攻击者**，而且这一步是覆盖式的——回合开始的 1／5 像素后移会被抹掉，回到编队槽；
## 第 5 帧 `knock = 0` 归槽，`n4 > 4` 时回到 `animation_id = 0`。`recoil` 就是这个带符号的
## knock 值（`null` 表示不在受击中），由 `battle_view` 按行动步数（一步 = 原生一帧）算好传进来。
## `dash` 是该段冲刺的累计横向位移（原生 `case 20／21` 的 `x += dash * (n + k)`，
## 见 `BattleModel.dash_offset`）。
func _seat(display: Control, index: int, actor: int, run_counter: float, recoil = null,
		returning = null, motion := Vector4.ZERO, command_target := -1) -> void:
	# Battle_Character_mRun 跳过倒下的对象，墓碑也不继承最后一击的回弹或回槽位移。
	if _grave_positions.has(index):
		display.motion_offset = Vector2.ZERO
		return
	if _scene_positions.has(index):
		return
	if recoil != null:
		display.motion_offset.x = float(recoil)
		return
	# 状态 25 POSITION 的回槽偏移优先级最高：动作已经播完，逐帧定位指令不再生效，
	# 但攻击帧留下的位移要跟着一起收回去（原生收敛的是当前坐标）。
	if returning != null:
		display.motion_offset = returning
		return
	# 移动由行动模块算好（`Vector4(x, y, mode, dash)`）：mode 1 = 相对受击者（`x` 是 a4），
	# mode 0 = 相对自己编队槽。横纵轴的应用由演员场景负责。
	# form 2（固定槽）在 212 份 ANI 里没出现过，不实现。
	if int(motion.z) == MOTION_TARGET:
		display.motion_offset = _target_offset(index, command_target, motion.x) + \
			Vector2(motion.w, motion.y)
		return
	var steps := 0.0
	if run_counter > 0 and (index < 3) == (actor < 3):
		steps = 5 * run_counter
		if index == actor:
			steps = run_counter
	# 我方在右（+x）、敌方在左（−x），后退方向因此相反。
	if index < 3:
		steps = -steps
	display.motion_offset = Vector2(steps + motion.x + motion.w, motion.y)


## mode 1 的落点：原生 `Battle_Monster_procPosition` 的 `Battle_objGetPosition2(受击者序号, a4)`——
## 我方槽（> 4）取 `x − a4`、敌方槽取 `x + a4`，y 取受击者槽 y；随后 `Object_objPOS(本体, x, y + 1, 0, -1)`。
## a4 由动作数据给（原生 code 0/1/2 → 160／17／0），这里只换算成相对自己槽的偏移。
func _target_offset(index: int, target: int, a4: float) -> Vector2:
	if target < 0 or target >= _balls.size() or _balls[target].is_empty():
		return Vector2.ZERO
	var victim := slot_position(target)
	var side := -1.0
	if target < 3:
		side = 1.0
	return Vector2(victim.x + side * a4, victim.y + 1.0) - slot_position(index)


## 分身的位置：原生生成时 `Object_objPOS(分身, 本体 x, 本体 y + 1, 0, -1)` 贴在本体当前位置，
## 之后每帧 `Battle_Monster_procPosition` 按**该分身自己动作**的 form／code 把它摆到
## 「自己的目标那一槽 ± a4」——`all` 段（每个敌人各建一具）因此各自贴到自己那个敌人身前，
## 不再全叠在攻击者槽位上。冲刺量（`case 20／21`）再叠在落点上；`offset` 的 y（原生 `y + 1`）
## 只在 mode 0 用得上（mode 1 的落点自己带 `y + 1`）。
## 位移由行动模块带在 `aux["motion"]` 里，与本体同一份数据（`BattleMotion` 轨道或过渡期的表）。
func _clone_position(balls: Array, aux: Dictionary) -> Vector2:
	var origin := int(aux.get("origin", -1))
	if origin < 0 or origin >= balls.size() or balls[origin].is_empty():
		return Vector2.ZERO
	var offset: Vector2 = aux.get("offset", Vector2.ZERO)
	var motion: Vector4 = aux.get("motion", Vector4.ZERO)
	var target := int(aux.get("target", -1))
	if int(motion.z) == MOTION_TARGET and target >= 0 and target < _balls.size() \
			and not _balls[target].is_empty():
		var victim := slot_position(target)
		var side := -1.0
		if target < 3:
			side = 1.0
		return Vector2(victim.x + side * motion.x, victim.y + 1.0 + motion.y) - camera \
			+ Vector2(offset.x + motion.w, 0.0)
	return actor_render_position(origin) + offset + Vector2(motion.x + motion.w, motion.y)


## 行动与回槽之间的画面采样不重跑伤害、特效或 UI，只更新精灵位移。
func present_motion(poses: Array[Dictionary], actor: int, run_counter: float,
		recoil: Dictionary, shifts: Dictionary, command_target: int,
		deferred_graves: Dictionary, auxiliary: Array[Dictionary] = []) -> void:
	for index in range(mini(_actors.size(), _balls.size())):
		var display: Control = _actors[index]
		if not display.visible or _balls[index].is_empty():
			continue
		var pose_state := {}
		if index < poses.size():
			pose_state = poses[index]
		if int(_balls[index].get("hp", 1)) <= 0 and not deferred_graves.has(index):
			pose_state = {}
		var motion: Variant = pose_state.get("motion", Vector4.ZERO)
		if not motion is Vector4:
			motion = Vector4.ZERO
		_seat(display, index, actor, run_counter, recoil.get(index, null),
			shifts.get(index, null), motion, command_target)
		_present_beams(display.battle_pose, pose_state, _balls[index],
			actor_render_position(index))
	_sort_actors(_balls)
	for index in mini(auxiliary.size(), $Effects.get_child_count()):
		var clone: Node = $Effects.get_child(index)
		if clone.visible and not auxiliary[index].is_empty():
			clone.position = _clone_position(_balls, auxiliary[index])
			_present_beams(clone, auxiliary[index], _balls[int(auxiliary[index].origin)],
				clone.position)


## 阵亡换墓碑的时序：`Ball_stdHP` 在命中帧就把血扣到 0，但攻击动作要等
## `Battle_Monster_procNext` 收尾才切 POSITION，所以墓碑等动画播完再换。
func present(balls: Array, poses: Array[Dictionary],
		auxiliary: Array[Dictionary], acting_actor: int, phase: String,
		actor: int, target: int, candidates: Array = [], popups: Array = [],
		run_counter: float = 0.0, recoil: Dictionary = {}, fade: Dictionary = {},
		shifts: Dictionary = {}, command_target: int = -1,
		_deferred_graves: Dictionary = {}, effect: Dictionary = {},
		flashes: Array = [], action_step: int = -1) -> void:
	_place_actors(balls, _deferred_graves)
	for index in range(_actors.size()):
		var display: Control = _actors[index]
		display.visible = index < balls.size() and not balls[index].is_empty()
		display.get_node("TargetHit").visible = phase == "target" and candidates.has(index)
		if display.visible:
			var shown: Dictionary = balls[index]
			var pose_state := {}
			if index < poses.size():
				pose_state = poses[index]
			if _grave_positions.has(index):
				shown = shown.duplicate()
				shown["presentation_identity"] = GRAVE_IDENTITY
				# 原生死亡动作优先于变蛙替身；这里只清表现副本，不改战斗状态。
				shown["statuses"] = {}
				# 墓碑沿用对象自身的 direction（原生复制 direction_code）；不固定为 0，
				# 也不按槽位重算，否则被技能翻转朝向的个体也会画错。
				pose_state = {"action": AniAction.Clip.IDLE, "frame": 0}
			display.present(shown, pose_state)
			display.modulate.a = _capture_alpha(index)
			var pose: Control = display.battle_pose
			# 原生 `Object_drawSPRITE` 用 `alpha = 256 − 12 * extended_state[541]`。
			pose.modulate.a = (256.0 - 12.0 * float(fade.get(index, 0))) / 256.0
			# 只隐藏绘制，不能隐藏节点：本体动画须继续播放至末帧。
			if bool(pose_state.get("body_hidden", false)):
				pose.modulate.a = 0.0
			var motion: Variant = pose_state.get("motion", Vector4.ZERO)
			if not motion is Vector4:
				motion = Vector4.ZERO
			_seat(display, index, actor, run_counter, recoil.get(index, null),
				shifts.get(index, null), motion, command_target)
			_present_beams(display.battle_pose, pose_state, shown, actor_render_position(index))
	_sort_actors(balls)
	_place_target_cursor(balls, phase, target)
	for index in range($Effects.get_child_count()):
		var pooled: Node = $Effects.get_child(index)
		pooled.visible = index < auxiliary.size() and not auxiliary[index].is_empty()
		if not pooled.visible:
			# 槽位空出来时清掉身份，下次占槽要重新从头播（见下面的 `fresh`）。
			pooled.set_meta(CLONE_KEY, "")
			continue
		var aux: Dictionary = auxiliary[index]
		pooled.position = _clone_position(balls, aux)
		# 原生每个分身都是独立对象（`Object_procCURR` 每游戏帧推进一帧 ANI），所以只在它**首次占住
		# 这个槽**的那一步从动作头播起，之后交给 AnimationPlayer 按真实时间推进；每步都重播会让
		# 分身永远停在第 1 帧（帧序列就不再是 clones 段给的那一段了）。
		var key := "%d/%d/%d" % [int(aux.get("origin", -1)), int(aux.get("target", -1)),
			int(aux.action)]
		var fresh: bool = pooled.get_meta(CLONE_KEY, "") != key
		pooled.set_meta(CLONE_KEY, key)
		var source: Dictionary = balls[int(aux.origin)]
		if aux.has("direction") and aux.direction != source.direction:
			source = source.duplicate()
			source.direction = aux.direction
		pooled.present(source, int(aux.action), 1.0, true, fresh)
		pooled.set_shadow_visible(aux.get("beams", {}).is_empty())
		_present_beams(pooled, aux, source, pooled.position)
	_show_popups(popups, balls)
	_show_capture_effect(effect, balls)
	_show_action_effects(flashes, balls)
	_present_skill_banner(balls, poses, acting_actor, action_step)
	# 结果阶段（原生状态 26）不再画战斗 HUD：友方信息正在按平方序列滑出，顶部血条已经收掉。
	if _hud_exiting or not $Hud.visible:
		return
	var highlighted := actor
	if phase == "target":
		highlighted = target
	for index in mini(3, balls.size()):
		var enemy: Control = $Hud.get_node("Enemy%d" % index)
		enemy.visible = not balls[index].is_empty()
		if enemy.visible:
			enemy.present(balls[index], index == highlighted)
	_has_party = false
	for index in 3:
		var card: Control = party_cards[index]
		_party_available[index] = index + 3 < balls.size() and not balls[index + 3].is_empty()
		if _party_available[index]:
			_has_party = true
			card.present(balls[index + 3], _species[int(balls[index + 3].species)],
				index + 3 == actor)
			_present_food(card, int(balls[index + 3].get("food", ItemEffect.FOOD_MAX)))
	var expanded: bool = phase == "command" and actor >= 3 and actor < balls.size() \
		and not balls[actor].is_empty()
	if not _has_party:
		_set_neutral_pose()
	else:
		_request_pose(expanded)
	_apply_layer_visibility()
	if expanded:
		var ball: Dictionary = balls[actor]
		$Hud/Current.present(ball, _species[int(ball.species)])
		_present_food($Hud/Current, int(ball.get("food", ItemEffect.FOOD_MAX)))
		var skill := _skill_text(ball)
		$Hud/Skill/Name.text = skill[0]
		$Hud/Skill/Description.text = ""
		if skill.size() > 1:
			$Hud/Skill/Description.text = skill[1]
	$Hud/TargetInfo.visible = phase == "target"
	if phase == "target":
		if not _target_active:
			_target_active = true
			_target_fade.play("target_fade")
			_target_fade.advance(0.0)
		var ball: Dictionary = balls[target]
		var nickname := int(ball.nickname)
		var prefix := ""
		if nickname > 0:
			prefix = _assets.text_message(Msg.SOURCE, Msg.Id.NICKNAME_PREFIX + nickname) + " "
		var level := "Lv.%d " % ball.level
		# 1 像素黑描边在场景里声明（`Hud/TargetInfo/Shake/Name` 的 `outline`）：原生
		# `Battle_Target_mPaint` 先用 `#P000#P000` 调色板配 `JC_fntSetBOLD(1)` 画一遍文字，
		# 而 `JC_fntDrawBUFF` 的 bold=1 把字模区域四周各扩 1 像素（`x-1, y-1, w+2, h+2`）。
		var label: Control = $Hud/TargetInfo/Shake/Name
		label.text = level + "%s%s" % [prefix,
			_species[int(ball.species)].name_text(_assets)]
		var level_color := Color.WHITE
		if int(ball.level) > int(balls[actor].level):
			level_color = Color.RED
		elif int(ball.level) < int(balls[actor].level):
			level_color = Color.GREEN
		var arguments: Array = ball.get("native_arguments", [])
		var name_color := Color.WHITE
		if arguments.size() == 10 and arguments[5] == 1:
			name_color = Color.YELLOW
		var markup := "[color=#%s]%s[/color][color=#%s]%s[/color]" % [level_color.to_html(false),
			level, name_color.to_html(false), label.text.substr(level.length())]
		var layout := TextLayout.layout(markup, label.theme.default_font,
			label.theme.default_font_size)
		if not layout.error.is_empty():
			push_error(layout.error)
			return
		label.set_line(layout.lines[0])
		if _banner_target != target:
			_banner_target = target
			$Hud/TargetShake.play(TARGET_SHAKE_CLIP)
	else:
		_banner_target = -1
		_target_active = false


## 原生 `Game_monDraw@0x41360:22` 给每张友方卡片画的第一项是底部 FOOD 条：
## `Game_monDrawGage(x + 2, y + 34, 75, 3, food_value, 100, 0, 0xFFFF55, 0xE1B2F)`。
## `Game_monDrawGage@0x4116C` 用 1 像素黑框（行 y+34／y+36）包一行填充：亮黄 `0xFFFF55`
## 按 `food_value / 100` 占满 73 像素，其余是底色 `0xE1B2F`。卡片 77×37 时条落在
## 400×240 屏幕的第 236～238 行、x+2 起 75 像素宽，正好在血条下方、底边留 1 像素。
func _present_food(card: Control, food: int) -> void:
	var track: Control = card.get_node("Food/Track")
	var fill: Control = track.get_node("Fill")
	fill.offset_right = float(int(track.size.x) * food / ItemEffect.FOOD_MAX)


## 目标光标是**单独一层**（`$Cursor` 排在 `$Actors`／`$Foreground` 之后、`$Hud` 之前）：
## 原生 `Battle_Target_mPaint` 也是先 `Battle_mapDraw(0)` 画完场地与所有对象、
## 再 `Object_drawBASIC(...)` 画光标，所以它不会被任何怪物或前景挡住。
## 位置取 `Battle_objPOS(obj, &x, &y, n40: 40)`：`direction_code == 1`（我方，见
## `Battle_objNextDirect` 给我方表 +20650 写 1）取 `obj.x - 40`、敌方取 `obj.x + 40`，
## 即永远落在怪物**朝屏幕中心那一侧** 40 像素处；`obj.x` 已含回合开始的后移量
## （`Battle_Character_mRun` 直接写 obj->x），所以锚 `actor_render_position()`。
## 换怪时原生把 `run_counter_002c_bits` 清 0，光标重播 appear（`AniAction.Icon.CURSOR_APPEAR`）。
func _place_target_cursor(balls: Array, phase: String, target: int) -> void:
	var shown: bool = phase == "target" and target >= 0 and target < balls.size() and \
		not balls[target].is_empty()
	$Cursor.visible = shown
	if not shown:
		_cursor_target = -1
		return
	var direction := int(balls[target].get("direction", 0))
	var offset := TARGET_CURSOR_OFFSET
	if direction == BattleSide.Code.PLAYER:
		offset = -TARGET_CURSOR_OFFSET
	$Cursor.position = actor_render_position(target) + Vector2(offset, 0.0)
	if _cursor_target != target:
		_cursor_target = target
		_play_cursor(AniAction.Icon.CURSOR_APPEAR)


func accept_target(index: int) -> void:
	_cursor_target = index
	_play_cursor(AniAction.Icon.CURSOR_CONFIRM)


func _request_pose(expanded: bool) -> void:
	_requested_expanded = expanded
	if _transition_in_progress or expanded == _resting_expanded:
		return
	_start_transition(expanded)


## 原生 `BattleCanvas_mon_DrawUI`：状态 19..33 里 `0x788B` 这些状态（含 26 WIN）
## 每次绘制都按「进入本状态的帧数平方」把底部 HUD 往下推——`destination_y = height − 23 + n²`，
## `n² > 50` 之后直接把底部条压到 `height + 27`，即整块友方怪物信息滑出屏幕。
## 顶部敌方血条不进这段滑出：状态 26 的 `Battle_Win_mPaint` 只画冻结底图与窗口，
## 所以这里一进结果阶段就收掉。
func start_hud_exit() -> void:
	if _hud_exiting:
		return
	_hud_exiting = true
	for index in 3:
		$Hud.get_node("Enemy%d" % index).hide()
	$Hud/TopShade.hide()
	_party_transition_player.stop()
	_hud_exit_player.play(&"exit")
	_hud_exit_player.advance(0.0)


func _hud_exit_finished(_animation: StringName) -> void:
	_hud_exiting = false
	$Hud.hide()
	hud_exit_finished.emit()


func hud_exited() -> bool:
	return not _hud_exiting


## 新的一场战斗要回到战斗 HUD 的原位（原生重进 BASIC 状态会重新画 HUD）。
func reset_hud() -> void:
	_hud_exit_player.stop()
	_hud_exiting = false
	$Hud.position.y = 0.0
	$Hud.show()
	$Hud/TopShade.show()
	for index in 3:
		$Hud.get_node("Enemy%d" % index).show()


func _start_transition(expanded: bool) -> void:
	_transition_in_progress = true
	_apply_layer_visibility()
	var player: AnimationPlayer = _party_transition_player
	var animation := "collapse"
	if expanded:
		animation = "expand"
	player.play(animation)
	player.advance(0.0)


func _transition_finished(animation: StringName) -> void:
	if animation == &"expand":
		_resting_expanded = true
	else:
		_resting_expanded = false
		_reset_card_offsets()
	_transition_in_progress = false
	_apply_layer_visibility()
	if _requested_expanded != _resting_expanded and _has_party:
		_start_transition(_requested_expanded)


## 满袋警示随队伍 HUD 退场，展开完成后隐藏，收起时恢复。
func _apply_layer_visibility() -> void:
	var transitional := _transition_in_progress
	_bag_warning.visible = transitional or not _resting_expanded
	for index in 3:
		party_cards[index].visible = _party_available[index] \
			and (transitional or not _resting_expanded)
	$Hud/Current.visible = _has_party and (transitional or _resting_expanded)
	$Hud/Skill.visible = _has_party and (transitional or _resting_expanded)


func _reset_card_offsets() -> void:
	for index in _card_base_offsets.size():
		var node: Control = $Hud/Skill
		if index == 0:
			node = $Hud/Current
		node.offset_top = _card_base_offsets[index].x
		node.offset_bottom = _card_base_offsets[index].y


func _set_neutral_pose() -> void:
	var player: AnimationPlayer = _party_transition_player
	player.stop()
	_transition_in_progress = false
	_resting_expanded = false
	_requested_expanded = false
	_bag_warning.show()
	_reset_card_offsets()
	for index in 3:
		party_cards[index].visible = _party_available[index]
	$Hud/Current.hide()
	$Hud/Skill.hide()


## 怪物在画面上的实际位置 = 编队槽 + `Battle_Character_mRun` 给的偏移。
func actor_render_position(index: int) -> Vector2:
	var display: Control = _actors[index]
	return display.position + display.motion_offset


## 当前横向偏移（`Battle_Character_mRun` 的回合后移量）；POSITION 的平滑回槽见 `battle_action.gd`。
## 状态 25 POSITION 的起点：对象**当前画出来的偏移**（本回合后移量，或攻击帧把本体摆到受击者
## 身前留下的位移）。原生 `Battle_Position_init` 只调 `Battle_objNextPosition`
## 抹掉 `Object_objPOS` 那份临时绘制偏移（`a4`／`a5` → `Object_objPOS(obj, obj->x, 0x18 + obj->y, 0, 0)`，
## **保留 x**），真正回槽是随后 `Battle_Position_mRun` 每帧
## `x = (槽 + 当前x) / 2`、`y = (槽y + 当前y) / 2` 的半程收敛。
## 所以这里读渲染后的实际位置，不能重算后移量。
func actor_shift(index: int) -> Vector2:
	return _actors[index].motion_offset


func scene_motion_targets(balls: Array, first: int = 0) -> Dictionary:
	var targets := {}
	for index in range(first, mini(_actors.size(), balls.size())):
		if not balls[index].is_empty() and int(balls[index].get("hp", 1)) > 0:
			targets[index] = _actors[index]
	return targets


func set_scene_motion_targets(targets: Dictionary) -> void:
	_scene_positions = targets.duplicate()


func _present_beams(pose: Control, state: Dictionary, ball: Dictionary, origin: Vector2) -> void:
	var beams: Dictionary = state.get("beams", {})
	pose.present_beams(beams, origin,
		not beams.is_empty() and int(ball.direction) == BattleSide.Code.PLAYER, size.x,
		int(state.get("counter", state.get("frame", 0))))


func actor_idle_return_shift(index: int, ball: Dictionary) -> Vector2:
	return _actors[index].idle_return_shift(ball)


## 怪物当前帧的实际绘制范围（含朝向翻转）；用于数字的竖向位置，横向定位使用对象坐标。
func actor_bounds(index: int) -> Rect2:
	var display: Control = _actors[index]
	var local: Rect2 = display.battle_pose.monster.bounds()
	return Rect2(actor_render_position(index) + local.position, local.size)


## 命中表现一律以【被击中的怪物】为准，不用攻击者的位置。
## 原生 `Param_atkEFFECT` 新建 kind 14 特效对象时写的是
## `x = victim.x + (direction_code == 2 ? -36 : +36)`、`y = victim.y + y_offset`，
## 绘制时还要加上 `Object_objPOS` 的图层基准 `20 - y_offset`，因此特效图层的 y 为 victim.y + 20。
## 这 ±36 是为了抵消 `b_effect` 图集
## 偏在原点右侧的 34 像素（配合我方的水平翻转），所以迸发绘制重心仍在受击者身上；
## 伤害数字由 `Param_activeDraw` 显式把这 ±36 减回去，横向基准是受击对象坐标，
## 不是动画帧的包围盒中心；后者会随贴图和朝向变化而偏移。
func _show_popups(popups: Array, balls: Array) -> void:
	for popup: Dictionary in popups:
		var index := int(popup.target)
		if index < 0 or index >= balls.size():
			continue
		var damage := int(popup.damage)
		var critical: bool = popup.get("critical", false) and damage > 0
		var direction := int(balls[index].get("direction", 0))
		var bounds := actor_bounds(index)
		var anchor := actor_render_position(index)
		# 起点由数字组件的场景曲线提供，宿主不复制上升几何。
		var number := _next_popup()
		var number_kind := &"miss"
		if damage < 0:
			number_kind = &"heal"
		elif critical:
			number_kind = &"critical"
		elif damage > 0:
			number_kind = &"damage"
		number.present(Vector2(anchor.x, bounds.position.y + number.initial_rise()), absi(damage),
			number_kind)
		if damage < 0:
			continue
		# 命中迸发 / MISS 闪光：原生 `Param_atkEFFECT` 把 kind 14 对象放在 `victim.x ± 36`——
		# `direction_code == 2`（敌方）取 −36、其余（我方）取 +36。`b_effect` 图集重心偏在原点
		# 右侧 +34，我方又会按 `direction == 1` 水平翻转，所以这 ±36 正好把迸发压回受击者身上。
		var effect := _next_hit()
		var offset_x := _hit_offset(direction)
		effect.position = Vector2(anchor.x + offset_x, anchor.y + HitEffect.OFFSET_Y)
		var action := HitEffect.MISS_ACTION
		if damage > 0:
			action = HitEffect.DAMAGE_ACTION
			if critical:
				action = HitEffect.CRITICAL_ACTION
		effect.present(action, direction)


## 复活／道具闪光：原生 `Battle_Die_mKeyPressed` 的 4／8 段与 `Battle_Target_mKeyPressed`
## 都用 `Param_atkEFFECT(obj.x, obj.y, 1, 动作, 0)` 在受术对象身上建一个 kind 14 对象，
## 动作 27 = HP 回复、28 = SP 回复、29 = 复活，图层基准与对象坐标合计偏移 20。
func _show_action_effects(flashes: Array, balls: Array) -> void:
	for flash: Dictionary in flashes:
		var slot := int(flash.get("slot", -1))
		if slot < 0 or slot >= balls.size() or balls[slot].is_empty():
			continue
		var direction := int(balls[slot].get("direction", 0))
		var anchor := actor_render_position(slot)
		var offset_x := _hit_offset(direction)
		var effect := _next_hit()
		effect.position = Vector2(anchor.x + offset_x, anchor.y + HitEffect.OFFSET_Y)
		effect.present(int(flash.get("action", 0)), direction)


## 捕获演出：原生 `Battle_Capture_Action_mRun` 在结果子状态第 0 帧调
## `Param_atkEFFECT(受击方 x, y, 1, 37／38, 0)`，也就是 `b_effect` 的 37（成功）／38（失败），
## 锚点与命中迸发同一套（`victim.x ± 36`、绘制 y 为 `victim.y + 20`，我方按 direction 镜像）。
func _show_capture_effect(effect: Dictionary, balls: Array) -> void:
	if effect.is_empty():
		return
	var index := int(effect.get("target", -1))
	if index < 0 or index >= balls.size() or balls[index].is_empty():
		return
	var direction := int(balls[index].get("direction", 0))
	var anchor := actor_render_position(index)
	var offset_x := _hit_offset(direction)
	var flash := _next_hit()
	flash.position = Vector2(anchor.x + offset_x, anchor.y + HitEffect.OFFSET_Y)
	flash.present(int(effect.get("effect", HitEffect.CAPTURE_ACTION)), direction)


static func _hit_offset(direction: int) -> float:
	if direction == BattleSide.Code.PLAYER:
		return HitEffect.OFFSET_X
	return -HitEffect.OFFSET_X


## 捕获退场（`Battle_Capture_Hide_init`）：记录目标并清掉上一场的残留。
func capture_begin(target: int) -> void:
	_capture_target = target
	_capture_hide_frame = 0
	_capture_action_frame = 0
	_capture_hero = false
	_capture_throw_started = false
	$CaptureHero.visible = false
	$CaptureHero.modulate.a = 1.0
	$CaptureHero.clear()
	_place_actors(_balls)


## 捕获演出的一帧：`stage` 取 `BattleModel.CaptureStage`，`frame` 是该分镜内的帧号。
## `HIDE` 每帧重算退场位移与淡出；进入 `WAIT`（`Battle_Capture_Action_init`）时退场结束，
## 目标摆到 2 号槽、主角对象就位；`THROW` 的首帧播放主角的投球 ANI 动作。
func capture_frame(stage: int, frame: int) -> void:
	if _capture_target < 0:
		return
	if stage == BattleModel.CaptureStage.HIDE:
		_capture_hide_frame = frame
		_place_actors(_balls)
		return
	if _capture_hide_frame >= 0:
		_capture_hide_frame = -1
		_capture_action_frame = 0
	else:
		# 淡入消费动作阶段的场景步骤，游标不能随每个分镜的局部帧号重置。
		_capture_action_frame += 1
	# `Battle_Capture_Action_init` 建出主角对象（kind 11）时就让它以待机姿势在场：
	# 退场结束的第一帧开始淡入，空跑 6 帧后才切投球动作。
	if not _capture_hero:
		_capture_hero = true
		$CaptureHero.visible = true
		$CaptureHero.present(CAPTURE_HERO_IDENTITY, AniAction.Clip.IDLE,
			BattleSide.Code.PLAYER, true)
	if stage == BattleModel.CaptureStage.THROW and not _capture_throw_started:
		_capture_throw_started = true
		$CaptureHero.present(CAPTURE_HERO_IDENTITY, CAPTURE_THROW_ACTION,
			BattleSide.Code.PLAYER, false)
	_place_actors(_balls)


## `Battle_Hero_procNext`：投球动作（animation_id 18）播完就 `Object_objANI(…, 0)` 回待机，
## 之后到 POSITION 之前主角都站在场上待机。
func _capture_throw_finished() -> void:
	if _capture_hero:
		$CaptureHero.present(CAPTURE_HERO_IDENTITY, AniAction.Clip.IDLE,
			BattleSide.Code.PLAYER, true)


## 离开捕获演出（结果窗关掉、切回 POSITION）：主角对象移除、退场偏移与淡入淡出复位。
func capture_end() -> void:
	_capture_target = -1
	_capture_hide_frame = -1
	_capture_action_frame = 0
	_capture_hero = false
	_capture_throw_started = false
	$CaptureHero.visible = false
	$CaptureHero.clear()
	for actor: Control in _actors:
		actor.modulate.a = 1.0
	_place_actors(_balls)


## 捕获演出的对象显隐：退场阶段非目标对象按 `ext[535]` 淡出 4 帧，动作阶段目标按 `ext[534]`
## 淡入 4 帧；目标以外的对象在动作阶段已经不画（`ext[535]` ≥ 4）。
func _capture_alpha(index: int) -> float:
	if _capture_target < 0:
		return 1.0
	if index == _capture_target:
		if _capture_hide_frame >= 0:
			return 1.0
		return _capture_fade_in_alpha()
	if _capture_hide_frame >= 0:
		var fade := mini(_capture_hide_frame, CAPTURE_FADE_OUT.size() - 1)
		return float(CAPTURE_FADE_OUT[fade]) / 256.0
	return 0.0


## `ext[534]` 的淡入档（1..4 → 64／128／192／256，之后不透明）。目标与主角共用这一档。
func _capture_fade_in_alpha() -> float:
	var step := mini(maxi(_capture_action_frame, 0), CAPTURE_FADE_IN.size() - 1)
	return float(CAPTURE_FADE_IN[step]) / 256.0


## 捕获演出期间的对象位置：目标在动作阶段摆到 2 号槽（`Battle_Capture_Action_init` 的
## `Battle_objGetPosition(2, …, 10)`），其余对象在退场阶段每帧往外侧退 5 像素。
func _capture_position(index: int) -> Vector2:
	if _capture_target < 0:
		return slot_position(index)
	if index == _capture_target:
		if _capture_hide_frame < 0:
			return capture_slot_position(CAPTURE_TARGET_SLOT)
		return slot_position(index)
	var side := 1.0
	if index < 3:
		side = -1.0
	return slot_position(index) + Vector2(side * CAPTURE_HIDE_STEP * maxi(_capture_hide_frame, 0), 0.0)


## `Battle_objGetPosition(槽, …, distance)`：敌方（≤ 4）取 x + distance、我方取 x − distance。
func capture_slot_position(slot: int) -> Vector2:
	var distance := CAPTURE_SLOT_DISTANCE
	if slot > 4:
		distance = -CAPTURE_SLOT_DISTANCE
	return ACTOR_SLOT_WORLD[clampi(slot, 0, ACTOR_SLOT_WORLD.size() - 1)] + Vector2(distance, 0.0)


## 技能横幅：原生 `Battle_Skill_mPaint`。技能态期间（`action_step` = 原生 `run_counter`）在画面上方
## 画一条半透明黑带 + 技能名 + 两侧装饰，并把施术者精灵画在黑带里；普攻的
## `Battle_Attack_mPaint` 没有这一段，横幅随即收起。
func _present_skill_banner(balls: Array, poses: Array, acting_actor: int, step: int) -> void:
	var banner: Control = $SkillBanner
	if step < 0 or acting_actor < 0 or acting_actor >= balls.size() \
			or acting_actor >= poses.size() or balls[acting_actor].is_empty():
		banner.clear()
		_dim_backdrop(-1)
		return
	# 短技能回到待机后，横幅播放器仍自行走完退出段，场地刷新不再决定动画位置。
	var content_skill := bool(poses[acting_actor].get("content_skill", false))
	if int(poses[acting_actor].get("action", -1)) != AniAction.Clip.SKILL \
			and not content_skill and not banner.visible:
		banner.clear()
		_dim_backdrop(-1)
		return
	banner.show_skill(balls[acting_actor], step, _skill_text(balls[acting_actor])[0])
	var dim_step := -1
	if banner.visible:
		dim_step = step
		if content_skill:
			dim_step = DIM_FIRST_STEP
	_dim_backdrop(dim_step)


## 技能态底图压暗：原生在 `Battle_Skill_mPaint` 里把 `run_counter - 2` 交给 `Battle_mapDraw`，
## 后者按四档 `MULTIPLY_COLOR` 压暗底图那四次 `Object_drawBASIC`。四档关键帧在 `field.tscn` 的
## `DimPlayer/dim`（每档 1 帧），这里只切状态：横幅跨过第一档帧号后 `play()`，横幅收起时
## `stop()` 并把四个底图节点复位到原亮度（`DimLevel.NONE` 那支：原生根本不设
## `GRP_MODE_MULTIPLY_COLOR`）。原生状态 25 还有 4 帧回亮（`Battle_Position_mPaint` 的
## `n4 = 5 - run_counter`），按本轮口径（横幅结束即复位）不实现。
func _dim_backdrop(step: int) -> void:
	if step >= DIM_FIRST_STEP:
		if not _dimmed:
			_dimmed = true
			$DimPlayer.play(DIM_CLIP)
		return
	if not _dimmed:
		return
	_dimmed = false
	$DimPlayer.stop()
	# 原生 `else` 分支连 `GRP_MODE_MULTIPLY_COLOR` 都不设，底图保持原亮度。
	for backdrop: CanvasItem in [$BackdropBase/Viewport/Background, $BackdropBase/Viewport/Ground,
			$BackdropFront/Viewport/Foreground, $Top]:
		backdrop.modulate = Color.WHITE


## 该物种当前技能的文本：原生 `Ball_datBasic`（记录类型 4 → `ItemRes.skill_definitions`）
## 把技能记录的 `detail_text` 填成「技能名/说明」，`Battle_Skill_mPaint` 再把 `/` 换成换行、
## 用 `JC_fntGetPage(…, 0, 1, 1)` 只取第一行 ⇒ 第一段就是技能名。没有技能记录的物种原生画空串。
func _skill_text(ball: Dictionary) -> PackedStringArray:
	return _species[int(ball.species)].skill_text(_assets).split("/", true, 1)


## 开局把池子建满（见 `TRANSIENT_SLOTS`）：运行期只循环复用，不再实例化／释放。
func _fill_slots(pool: Node, scene: PackedScene, prefix: String) -> void:
	while pool.get_child_count() < TRANSIENT_SLOTS:
		var slot: Node = scene.instantiate()
		slot.name = "%s%d" % [prefix, pool.get_child_count()]
		pool.add_child(slot)


## 下一个伤害数字槽：严格轮转，不扫描空闲、不新建。
func _next_popup() -> Control:
	var slot: Control = $Popups.get_child(_popup_cursor)
	_popup_cursor = (_popup_cursor + 1) % $Popups.get_child_count()
	return slot


## 下一个命中迸发／闪光槽：与数字分开轮转，同一步的迸发不会顶掉同一步的数字。
func _next_hit() -> Node2D:
	var slot: Node2D = $Hits.get_child(_hit_cursor)
	_hit_cursor = (_hit_cursor + 1) % $Hits.get_child_count()
	return slot


## 按实际在场人数取原生槽位；空槽保持 Scene 里的参考位置，不参与站位。
func _place_actors(balls: Array, deferred_graves: Dictionary = {}) -> void:
	_balls = balls
	for index in range(mini(6, _actors.size())):
		var display: Control = _actors[index]
		if index >= balls.size() or balls[index].is_empty():
			_grave_positions.erase(index)
			continue
		if int(balls[index].get("hp", 1)) <= 0 and not deferred_graves.has(index):
			if not _grave_positions.has(index):
				_grave_positions[index] = slot_position(index)
			display.position = _grave_positions[index] - camera
		else:
			_grave_positions.erase(index)
			display.position = _capture_position(index) - camera
	if _capture_hero:
		$CaptureHero.position = capture_slot_position(CAPTURE_HERO_SLOT) - camera
		$CaptureHero.modulate.a = _capture_fade_in_alpha()


## 原生 `Object_procLIST` 的插入序就是绘制序：`draw_order_key`（`Object_objHigh` 才写，
## 战斗里恒 0）→ **y 升序** → 同 y 时 `object_kind == 1` 靠后 → 其余保持对象池顺序
## （`BattleCanvas_load` 先建我方再建敌方 ⇒ 同 y 时敌方画在我方之上）。
## `Battle_Monster_procPosition` 经 `Object_objPOS` 改的是对象 y，而非仅绘制偏移；
## 排序必须取演员当前的位移，连续回槽时也要重排。
## 这里只重排 `$Actors` 内部的子节点顺序（`move_child`），不动 `$Actions`／`$Hud` 兄弟层的层级，
## 所以不会像 `z_index` 那样把指令按钮压到怪物下面。
func _sort_actors(balls: Array) -> void:
	var order: Array = []
	for index in range(mini(_actors.size(), balls.size())):
		if balls[index].is_empty() or not _actors[index].visible:
			continue
		# `side` 是「同 y 时的次序」：原生对象池先建我方再建敌方，所以同 y 时敌方在上。
		var side := 0
		if index < 3:
			side = 1
		order.append({"index": index, "y": actor_render_position(index).y, "side": side})
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(a["y"], b["y"]):
			return a["y"] < b["y"]
		if a["side"] != b["side"]:
			return a["side"] < b["side"]
		return a["index"] < b["index"])
	for position in order.size():
		var actor: Control = _actors[int(order[position]["index"])]
		if actor.get_index() != position:
			$Actors.move_child(actor, position)


## 同侧在场的对象数：`Battle_objGetPosition2` 用「槽号 − 人数」换算真实槽位。
func _side_count(balls: Array, first: int) -> int:
	var count := 0
	for index in range(first, mini(first + 3, balls.size())):
		if not balls[index].is_empty():
			count += 1
	return count


