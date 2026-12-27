extends Control
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
## The caller supplies the encounter and resources; settlement remains caller-owned.
## Godot players animate poses and schedule display steps; results await confirmation.
##
## 分工：本页只管相位机（指令／目标／道具／捕获／结算／败北）与按钮、窗口、文案；
## 一手行动的时间轴、逐帧姿态与位移（冲刺／受击回弹／回槽）全在 `battle_action.gd`，
## 「这个物种怎么打」（分段、命中帧、逐帧定位指令、物种特例）全在 `battle_action_profile.gd`。
## 新增精灵不需要改本文件。

signal completed(outcome: Dictionary)
## 逃跑／放弃：结局是回野外地图（`field_runtime._battle_abandoned()`）；事件战由系统菜单
## 回标题（`title_requested`）。
## 道具和捕获个体在战斗内写入内存存档。
signal abandoned(outcome: Dictionary)
## 原生 `Battle_MainMenu_mRun` 返回码 1 的 `Game_out()`：离开这一战**回标题**，
## 与 `abandoned` 是两条不同结局（`wiki\battle\battle-exit.md`）。`outcome` 与 `completed` 同形：
## 道具和捕获个体已写入内存存档。
signal title_requested(outcome: Dictionary)
## 战斗内系统菜单的环境设定改值当场生效（原生 `Menu_Setup_mKeyPressed` 的
## `EFC_mdaVOLUME`／`EFC_mdaPlayDATA(123)`／`EFC_mdaVIBRATE`）。音频所有者与总线音量都在启动层，
## 所以本 Scene 只把 `sys_menu` 的请求原样转出去，由 `main.gd` 接（见 `wiki\battle\battle-sysmenu.md`）。
signal setting_changed(settings: Dictionary, key: String, previous_value: int)
## 结算窗口打开后发放本场奖励。
signal settlement_ready(settlement: RefCounted)
signal network_defeat_ready
signal effect_requested(resource_id: int)
signal exclusive_effect_requested(resource_id: int)
signal audio_stop_requested
signal battle_music_requested

const Battle = preload("res://game/battle/combat/battle.gd")
const MemberState = preload("res://game/monsters/battle_member_state/battle_member_state.gd")
const Resources = preload("res://game/field/world_resources/world_resources.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")
const Presentation = preload("res://game/battle/presentation/presentation.gd")
const Settlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const HitEffect = preload("res://game/battle/presentation/hit_effect/hit_effect.gd")
const Box2Prompt = preload("res://game/field/runtime/box2_prompt/box2_prompt.gd")
const BattleAction = preload("res://game/battle/presentation/battle_action/battle_action.gd")
const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")
const STEP_SECONDS := FramePacing.NATIVE_FRAME_SECONDS
## 原生 Battle_Defence_init、Battle_Capture_Action_*、Battle_Win_init。
enum Sound {
	VICTORY = 115,
	CAPTURE_START = 116,
	CAPTURE_SUCCESS = 117,
	CAPTURE_FAILURE = 118,
	DEFENCE = 134,
}
## 状态 12 POISON 空跑 16 帧（`Battle_Poison_mRun` 的 `run_counter > 15` 才切 MENU）。
## 战斗页触控键（`battle.tscn` 的 `TouchExtras` 子按钮；按钮挂在页面根上、不进 `TouchControls`
## 实例内部，否则二进制导出会把它们丢掉）。键码就是原生 `EFC_mainTouch` 的数值
## （同一个数字在地图页含义不同，所以按本页命名；方向盘与 OK／CLR 沿用负数码）：
## `EFC_mainTouchDRAW:117-123` 画 MON INFO **42** 于 `(25,45)`、CAPTURE **35** 于 `(width−25,45)`；
## `:138-163` 画 AUTO **48** 于 `(n75,n45)`（width>399 时 30／90），`BattleData+24` 置 1 时按
## `GRP_MODE_BRIGHT` 常亮（`BattleCanvas_mKeyPressed:24-27` 也是 48 翻转这个标志）。
enum TouchKey {
	MON_INFO = 42,
	CAPTURE = 35,
	AUTO = 48,
}

## 触控组合（`EFC_mainTouch` 的 style 位掩码）：指令／行动／回位＝方向盘＋OK＋CLR＋三个常驻键，
## 目标／逃跑／入场／道具只留方向盘＋OK＋CLR，说明页只有方向盘＋CLR。
enum TouchStyle {
	COMMAND = 0x63,
	SELECT = 0x23,
	INFO = 0x3,
}

## 战斗提示只有一条文本通道：`Game_infoInit` 推进全局提示栈，`Game_infoDraw` 每条先铺半透明
## 黑底再画字（见 `wiki\ui\message-stack.md`）。战斗侧的调用点见 `Battle_Menu_mKeyPressed`、
## `Battle_Target_mKeyPressed`、`Battle_Capture_Action_mRun`、`Battle_Win_mRun`（饱食度）、
## `Battle_Character_init`（被动／开场）；边界态也走这里，不再单独开浮层。
## EXIT 是没有可用复活方式时的单键确认，RETURN 则可以取消并返回上一页。
enum DefeatPage { ITEM, FREE_REVIVE, REVIVED, RETURN, NETWORK, EXIT }
## 本场战斗的动作演出（时间轴、步骤、逐帧姿态与位移）。动作相位的全部逻辑在
## `battle_action.gd`，本页只接信号并把状态落到节点上；`_action` 在 `_ready` 里就绪。
@onready var _action: BattleAction = $BattleAction
@onready var _field: Control = $Field
## 原生 `Battle_Menu_mHide`／`Battle_Taget_mHide` 的淡出帧数上限 7：
## `Object_drawSPRITE` 按 `alpha = 256 − 12 * n` 画，所以最低到 172/256。
const FADE_STEPS := 7
## `common/msg.fxt` 407／408 的正文换色（407 黄 `0xFFFF00`、408 红 `0xF00000`）由翻译资源
## `zh_CN.tres` 内联的 `[color=#RRGGBB]…[/color]` 标记携带（`script\export_text_colors.py`
## 从原生 `#C`／`#P` 的调色板语义展开），所以相克提示直接取记录正文，不再在这里补控制码。
## `Battle._strength`（原生 `Param_attrStrength`）的三档：1 有利、−1 不利、0 无关。
const ATTRIBUTE_ADVANTAGE := 1
const ATTRIBUTE_DISADVANTAGE := -1

## 原生 `Param_atkPASSIVE`（`:87-95`）的「被动发动」提示：先写一行 `"[%s] %s"`
## ——第一个 `%s` 是被动记录名（`Item_datBasic` 类型 31 的 `name_text`，
## 正文在 `common/item_skill.dat` 的 `item_skill.group.<被动号>.name`，与
## `menu/book_skill.gd` 的 `SKILL_TEXT_SOURCE` 同一份文本），第二个是 `JC_fxt2Return(556)` 的正文「发动」。
## 行首 `#P…` 是 `JC_fntSetPALETTE` 的调色板定义、`#C0` 取第 0 号色，两串都由
## `MessageStack.text_segments` 解析。分档看 `v7 = Battle_objINDEX(对象) > 2`：序号 3–5 是我方
## （`Battle_objFIND` 的 `+20650` 链）写 `#PFF0`（`JC_fntSetPALETTE` 的 `(r<<20)|(g<<12)|(16*b)`，
## 即 `0xF0F000` 黄），0–2 的敌方写 `#PF00`（`0xF00000` 红）。
const PASSIVE_NAME_SOURCE := "common/item_skill.dat"
const PASSIVE_NAME_RECORD := "item_skill.group.%d.name"
const PASSIVE_NOTICE_ALLY_COLOR := "#PFF0#C0"
const PASSIVE_NOTICE_ENEMY_COLOR := "#PF00#C0"

var battle: RefCounted
@export var message_stack_position: Vector2
var _previous_message_position: Vector2
var _previous_message_bottom: float
var _message_position_applied := false
var phase := "loading"
var target := 0
var selected_action := "attack"
var _resources: RefCounted
var _assets: Node
var _frame_counts: Dictionary = {}
## 物种 → {动作号: 原生该段总帧数}（片段帧数 × `procNext` 的重播遍数，见
## `MonsterAnimation.segment_frames`）。只有本体连播多遍的段才在这里，其余按片段帧数播。
var _segment_frames: Dictionary = {}
var _display_balls: Array = []
var _acting_actor := -1
## 本回合行动真正打的那个目标（原生 `Object_objTARGET` 存进对象的目标号），
## 敌人自动行动时也有效；`Battle_Monster_procPosition` 的落点就用它换算。
var _action_target := -1
## 本次演出的行动种类（attack／skill／guard／item／capture）。`battle.actor` 在行动结算后就指向
## 下一位，`selected_action` 又只记玩家的选择，所以镜头要按这份记录区分 DEFENCE 与 ATTACK／SKILL。
var _action_kind := "attack"
var _selection_pending := false
var _return_revivals_pending := false
var _content_monster: MonsterContent
var _content_candidates: Array[int] = []
var _buttons: Array[Button] = []
## 本次回合的 `Battle_Character_mRun` 的 `run_counter`（0..5）；状态 25 POSITION 收完后归 0。
var _turn_steps := 0.0
## 状态 12 POISON 的 16 帧等待由战斗场景播放器持有，结束事件切 MENU。
@onready var _poison_player: AnimationPlayer = $PoisonPlayer
@onready var _fade_player: AnimationPlayer = $ObjectFade
var _fade_targets_active: Array = []
var _fade_from: Dictionary = {}
var object_fade_frame := 0.0:
	set(value):
		object_fade_frame = value
		for index: int in _fade_from:
			_fade[index] = minf(float(_fade_from[index]) + value, FADE_STEPS)
## 指令／目标窗口期间被淡出的对象（序号 → 原生 `extended_state[541]` 的帧数 0..7）。
var _fade: Dictionary = {}
## 已经写进 `Field` 的步骤，用来避免每帧重复刷新。
var _applied_steps := 0.0
var _started := false
## 原生 `Battle_Die_mPaint` 的窗口文本取自 `common/msg.fxt`（`Msg.Id`）。
var _closed := false
## 原生 `BattleData + 24`（`BattleCanvas_mKeyPressed:27` 翻转）：**整场战斗持续的 AUTO 开关**，
## 不是一次性的「帮我打一手」。`Battle_Menu_Auto:52-53` 每帧读它（唯一调用点
## `Battle_Menu_mPaint:57`），置 1 时直接替当前行动者选动作，指令菜单因此不再等输入。
var auto_mode := false
## 剧情宿主按战后触发器 8 指定败北返回；普通战仍进入原有复活／回标题流程。
var continue_after_defeat := false
## 原生 `BattleData + 25`：本场是否启用过 AUTO，提示最多一次，结算也读取此标志。
var _auto_announced := false
## AUTO／敌方 AI 的轮盘时序：原生 `Battle_Menu_mPaint` 的子状态 0 先把轮盘入场动画完整播完，
## 末尾才调 `Battle_Menu_Auto`；`_auto_pending` 标记「等入场动画结束再选招」，
## `_auto_choice` 暂存选出来的动作与目标。
var _auto_pending := false
var _auto_choice: Dictionary = {}
## 逃跑窗（原生状态 18 RUN）的两段：`_flee_escaped` = 本次判定结果，`_flee_after_close`
## 是关窗后要做的事（`command` 取消回指令窗、`result` 重开窗显示结果、`finish` 成功回地图、
## `position` 失败进回位）。
var _flee_escaped := false
var _flee_after_close := ""
var _pending_command := ""
var selected_item: Dictionary = {}
var _progress: Dictionary = {}
var _consume_item: Callable
var _capture_monster: Callable
var _presentation: RefCounted
## 胜利结算（原生状态 26）：`Battle_Win_SetResult` 一次算好的经验／金币／掉落，
## 由 `Result` 窗口展示，窗口打开后由调用方发放奖励。
var settlement: RefCounted
var _result_opened: bool = false
var _settlement_announced := false
## `Evt_stdSET(3, 物种)` 的事件掉落查询（由 `field_runtime` 接到 `story.event_drop_for`）。
var event_drop: Callable = Callable()
var _capture_caught := false
## 原生状态 28 DIE 的 Box2 页（见 `DefeatPage`）；`_defeat_previous` 是「返回主菜单吗?」
## 选「否」时退回的那一页，`_defeat_after_close` 是关窗后要做的事（继续战斗／回标题）。
var _defeat_page := DefeatPage.ITEM
var _defeat_previous := DefeatPage.ITEM
var _defeat_after_close := ""
## 战斗内系统菜单（原生状态 30 CLEAR → 31／32／33）是否建好；建不好就只提示、不开覆盖层。
var _sys_ready := false


func _ready() -> void:
	_action.stepped.connect(_action_stepped)
	_action.finished.connect(_action_finished)
	_action.return_revival_due.connect(_return_revival_due)
	_action.return_finished.connect(_finish_return)
	_action.hit_shake.connect(_shake_hit)
	_action.effect_requested.connect(effect_requested.emit)
	var sequence: Node2D = _field.capture_sequence
	sequence.entered.connect(_capture_entered)
	sequence.thrown.connect(_capture_thrown)
	sequence.obtained.connect(_settle_capture)
	sequence.failed.connect(_settle_capture)
	sequence.finished.connect(_open_capture_result)
	$TouchControls.key_pressed.connect(_touch_command)
	$TouchControls.set_extra_buttons($TouchExtras)
	$Flee.chosen.connect(_flee_chosen)
	$Flee.confirmed.connect(_flee_confirmed)
	$Flee.transition_finished.connect(_flee_transition_finished)
	$Actions.command_finished.connect(_command_finished)
	$Actions.intro_finished.connect(_wheel_intro_finished)
	$Field.target_pressed.connect(_target_pressed)
	$Field.target_accepted.connect(_target_accepted)
	$Field.content_hit_requested.connect(_content_hit)
	$Field.content_clone_requested.connect(_content_clone)
	$Field.content_sound_requested.connect(effect_requested.emit)
	$Field.content_sequence_finished.connect(_action_finished)
	$Field.content_clone_finished.connect(_content_clone_finished)
	$Field.content_reaction_finished.connect(_content_reaction_finished)
	$Info.closed.connect(func():
		if phase == "info":
			phase = "target"
			_refresh_display())
	$Items.cancelled.connect(_next)
	$Items.chosen.connect(_item_chosen)
	$CaptureBox.confirmed.connect(_capture_box_confirmed)
	$CaptureBox.transition_finished.connect(_capture_box_finished)
	$Defeat.chosen.connect(_defeat_chosen)
	$Defeat.confirmed.connect(_defeat_confirmed)
	$Defeat.transition_finished.connect(_defeat_transition_finished)
	$SysMenu.closed.connect(_sys_menu_closed)
	$SysMenu.title_requested.connect(_exit_to_title)
	$SysMenu.setting_changed.connect(setting_changed.emit)
	$Result.effect_requested.connect(effect_requested.emit)
	if battle != null and not _started:
		start(battle, _resources, _assets)
	_refresh_display()


func start(model: RefCounted, resources: RefCounted = null, assets: Node = null,
		progress: Dictionary = {}, consume_item: Callable = Callable(),
		capture_monster: Callable = Callable()) -> bool:
	if battle != null and battle.passive_activated.is_connected(_say_effect_activated):
		battle.passive_activated.disconnect(_say_effect_activated)
	battle = model
	_resources = resources
	_assets = assets
	if assets == null:
		_assets = get_node_or_null("/root/AssetCatalog")
	if not battle.passive_activated.is_connected(_say_effect_activated):
		battle.passive_activated.connect(_say_effect_activated)
	_progress = progress
	_consume_item = consume_item
	_capture_monster = capture_monster
	_selection_pending = false
	$Info.hide()
	$Items.hide()
	$Result.reset()
	$CaptureBox.hide()
	$Defeat.hide()
	_defeat_page = DefeatPage.ITEM
	_defeat_previous = DefeatPage.ITEM
	_defeat_after_close = ""
	$Actions.show()
	$Field.reset_hud()
	settlement = null
	_result_opened = false
	_settlement_announced = false
	_field.capture_sequence.reset()
	_capture_caught = false
	_action.clear_effects()
	_closed = false
	_auto_announced = false
	_auto_pending = false
	_auto_choice = {}
	# 原生 `Battle_Win_SetResult:373` 把 `BattleData + 24` 起 0x60 字节清零，
	# 所以新一场从手操开始。
	auto_mode = false
	_started = true
	_action.stop()
	$Field.set_scene_motion_targets({})
	phase = "loading"
	# 原生没有「载入本战动作」这类提示（`Game_infoInit` 的战斗调用点里没有加载分支），所以不上屏。
	_frame_counts.clear()
	_segment_frames.clear()
	_action.reset_poses(battle.balls)
	_display_balls.clear()
	_turn_steps = 0
	_applied_steps = -1
	_poison_player.stop()
	_fade_player.stop()
	_fade_targets_active.clear()
	_fade_from.clear()
	_fade.clear()
	_presentation = Presentation.new(_assets)
	if _resources == null:
		_resources = Resources.new()
		_resources.initialize(_assets)
	$Field.configure(_assets)
	if not _message_position_applied:
		_previous_message_position = Messages.message_position
		_previous_message_bottom = Messages.bottom_limit
		_message_position_applied = true
	# 暴击时 Field 整体向上抖动 3 像素，全局提示层不随之移动。
	var hud: Control = _field.party_cards[0]
	Messages.place_at(message_stack_position, hud.get_global_transform_with_canvas().origin.y - 3.0)
	if battle.kind in [Battle.Kind.QUICK, Battle.Kind.RANKED, Battle.Kind.FRIENDLY,
			Battle.Kind.CHALLENGE, Battle.Kind.REMATCH]:
		$Field.present_network_backdrop()
	else:
		$Field.present_backdrop(int(_progress.get("mapId", 0)))
	$Field.reset_camera()
	$SysMenu.reset()
	_sys_ready = $SysMenu.configure(_assets)
	_display_balls = battle.presentation_balls()
	for index in range(battle.balls.size()):
		var ball: Dictionary = battle.balls[index]
		if ball.is_empty():
			continue
		var species := int(ball.species)
		ball.direction = 1
		if index < 3:
			ball.direction = 0
		# 待机／受击必播；攻击段、技能段与分身段按该物种导出的动作表取，
		# 所以 20／21 乃至物种自带的 22、23 都由数据决定，不再按物种写死。
		if not _load_monster_actions(species):
			return false
	_display_balls = battle.presentation_balls()
	_announce_opening_passive()
	_begin_turn()
	return not _closed


func _load_monster_actions(species: int) -> bool:
	var actions := [AniAction.Clip.IDLE, AniAction.Clip.DAMAGED]
	for awakened: bool in [false, true]:
		var variant_actions: Array = actions.duplicate()
		variant_actions.append_array(BattleActionProfile.clip_actions(species, awakened))
		var identity := MonsterAnimation.battle_identity_for(species, awakened)
		for action: int in variant_actions:
			if not _load_action(identity, action):
				return false
	return true


func _load_action(identity: String, action: int) -> bool:
	# 帧数由 `MonsterAnimation` 从 ANI 场景状态里一次性读出并静态缓存，
	# 不再为「物种 × 动作」各实例化一份场景。
	var count := int(MonsterAnimation.frame_counts(identity).get(action, 0))
	# 动作不在该 ANI 里就不登记帧数：真要用到它时 `act()` 会报「缺少有效动画帧数」，
	# 而不会被这一条无关动作挡住整场战斗（物种 106 的分身动作 22／23 就是原 ANI 里没有的）。
	if count <= 0:
		return true
	if not _frame_counts.has(identity):
		_frame_counts[identity] = {}
	_frame_counts[identity][action] = count
	var budget := int(MonsterAnimation.segment_frames(identity).get(action, 0))
	if budget > count:
		if not _segment_frames.has(identity):
			_segment_frames[identity] = {}
		_segment_frames[identity][action] = budget
	return true


## 一步已应用：把模块算好的状态落成提示，再重画。本页不再逐帧算姿态／位移。
func _action_stepped() -> void:
	if phase != "action" or _closed or process_mode == Node.PROCESS_MODE_DISABLED:
		return
	var pending: Array = _action.notes.duplicate()
	_action.notes.clear()
	for note: Dictionary in pending:
		match String(note.get("kind", "")):
			"attribute":
				var strength := int(note.get("strength", 0))
				var message := Msg.Id.DAMAGE_DISADVANTAGE
				if strength == ATTRIBUTE_ADVANTAGE:
					message = Msg.Id.DAMAGE_ADVANTAGE
				MessageStack.say_record(message)
	_refresh_display()


func _action_finished() -> void:
	if phase == "action" and not _closed and process_mode != Node.PROCESS_MODE_DISABLED:
		_content_monster = null
		_applied_steps = -1
		_state_25()


## 原生状态 25 POSITION 的入场：`BattleCanvas_SetNext(BATTLE_STATE_POSITION)` →
## `Battle_Position_init` → `Battle_objNextPosition`。
## 活着的战斗对象保留 x；HP 为零的对象回到槽位，清除主动状态并切换墓碑动作。
## 原版回槽是 `Battle_Position_mRun` 每帧 `x = (槽 + 当前x) / 2`、`y = (槽y + 当前y) / 2`
## （整数除法向 0 截断）的**半程收敛**，`run_counter > 10` 才切下一位——所以是逐帧滑回去的动画，
## 不是瞬移。动作切换由 `Battle_Monster_procNext`（14／15 播完 → `Object_objANI(obj, 0)`）
## 与 `Object_objANI(obj, 19)` 负责，19 映射 ANI 动作 0（待机），于是滑回期间是待机姿势。
## 工程衔接还将动作图层相对待机的横向锚点差移交给回位起点（见 `pose.idle_return_shift`），
## 只保留站位会丢掉 ANI 图层内部的整体平移，造成身体与阴影瞬间横跳。
## 工程回槽曲线由 `battle_action.tscn` 的半程关键帧定义。
func _state_25() -> void:
	# ITEM2 与攻击、技能、防御一样，在进入 POSITION 时结算，回位复活检查后再选人。
	if phase == "action" and _action_kind in ["attack", "skill", "guard", "item"]:
		battle.finish_deferred_action()
		_selection_pending = true
	else:
		# 毒发等路径直接进入回位，没有待结算的行动。
		battle.clear_defeated_statuses()
	_display_balls = battle.presentation_balls()
	var from := {}
	var targets: Dictionary = $Field.scene_motion_targets(_display_balls)
	for index in range(mini(6, _display_balls.size())):
		if _display_balls[index].is_empty():
			continue
		# Battle_Position_init 调用 Battle_objNextDirect，回位待机已恢复阵营朝向。
		_display_balls[index].direction = BattleSide.Code.ENEMY if index < 3 else BattleSide.Code.PLAYER
		# 回位起点包含动作图层相对待机的横向平移，保证可见锚点在换姿态时不跳动。
		if targets.has(index):
			from[index] = $Field.actor_idle_return_shift(index, _display_balls[index])
		_action.set_idle_pose(index)
	phase = "position"
	_return_revivals_pending = true
	$Field.set_scene_motion_targets(targets)
	_action.begin_return(from, targets)
	_refresh_display()


## 场景事件与结束信号共用一次性检查，确保跳过方法轨时仍在胜败判断前结算。
func _return_revival_due() -> void:
	if phase != "position" or _closed or not _return_revivals_pending:
		return
	_return_revivals_pending = false
	var revived: Array[int] = battle.revive_by_passive()
	if not revived.is_empty():
		_display_balls = battle.presentation_balls()
	for owner: int in revived:
		_action.show_passive_revival(owner)
		_say_effect_activated(owner, Battle.REVIVE_PASSIVE)
	_refresh_display()


func _finish_return() -> void:
	_return_revival_due()
	# 全部对象已经回到编队槽，下一回合的后移从 0 重新数。
	$Field.set_scene_motion_targets({})
	_turn_steps = 0
	_applied_steps = -1
	if _selection_pending:
		_selection_pending = false
		battle.select_actor()
	_begin_turn()


## 开场 READY 和回位 POSITION 都经 BASIC → CHARACTER → POISON。
## 切换 AUTO、取消选目标等仅重开本回合菜单的路径直接走 _next，避免重复回血。
func _begin_turn() -> void:
	if not _begin_poison():
		_next()


## `Battle_Poison_init` 先通过 `Param_atkPASSIVE` 提示神之祝福。只有产生毒伤时
## 且存活才等待 Battle_Poison_mRun 的 16 帧，致死直接回位，单独回血进入 MENU。
func _begin_poison() -> bool:
	if battle == null or battle.result != null or battle.actor < 0:
		return false
	var index := int(battle.actor)
	var response: Dictionary = battle.settle_poison(index)
	if bool(response.get("passive_healed", false)):
		_say_effect_activated(index, Battle.POISON_HEAL_PASSIVE)
	var damage := int(response.get("damage", 0))
	if damage <= 0:
		return false
	_display_balls = battle.presentation_balls()
	# `Param_dmgNUMBER` 扣血后给受击方 `Object_objANI(12)`，所以毒发的这一跳也是受击动作。
	_action.set_damaged_pose(index, 1)
	_action.popups.assign([{"target": index, "damage": damage, "critical": false}])
	phase = "poison"
	_clear_buttons()
	# 毒发的这一跳在原生是场上数字（`Battle_Poison_init` → `Param_dmgPOISON` → `Param_dmgNUMBER`
	# 的 kind 14 对象），不进提示栈，也没有对应的文字提示；数字由 `popups` 画。
	_refresh_display()
	if response.get("died", false):
		_finish_poison()
	else:
		_poison_player.play(&"poison")
	return true


func _finish_poison() -> void:
	if _closed:
		return
	if battle.result == null:
		var index := int(battle.actor)
		if index >= 0 and not battle.balls[index].is_empty() and int(MemberState.value(battle.balls[index], "hp")) <= 0:
			# 被毒打倒：原生走 `BattleCanvas_SetNext(POSITION)` 让状态 25 处理阵亡并换下一位。
			_selection_pending = true
			_state_25()
			return
	_next()


func _restore_message_position() -> void:
	if _message_position_applied:
		Messages.place_at(_previous_message_position, _previous_message_bottom)
		_message_position_applied = false


func _exit_tree() -> void:
	_closed = true
	_restore_message_position()
	$Field.clear_content_sequence()
	$Field.set_scene_motion_targets({})
	_action.stop()


## 回合开始由场景播放器驱动友方后移；敌方仍沿用既有的指令帧定位。
func _process(_delta: float) -> void:
	if not _started or _closed or battle == null:
		return
	# 捕捉期间相机和演员由各自的场景轨道驱动，只在结算事件刷新战场。
	if phase in ["capture", "capture_result"]:
		return
	if phase == "command":
		var steps := _run_counter()
		var changed := steps != _applied_steps
		if changed:
			_applied_steps = steps
			_refresh_display()
		$Field.present_motion(_action.poses, int(battle.actor), steps,
			_action.recoil, {}, _action_target, _action.graves)
		if battle.actor >= 0:
			$Actions.place_commands(_position(int(battle.actor)))
		if changed:
			return
	# 状态 26 的进场：等待场景动画按平方序列滑出底部信息，再开窗口。
	if phase == "result" and not $Field.hud_exited():
		return
	# POISON 的 16 帧等待由场景片段结束事件推进，不按渲染帧累计或丢弃时间余量。
	if phase == "poison":
		_refresh_display()
		return
	# 行动期间镜头跟着行动模块的每一步走；POSITION 的滑回也由模块的 `return` 片段逐帧驱动；
	# 其余阶段只采样场景驱动的镜头和淡出，不再另建补步时钟。
	if phase in ["action", "position"]:
		var seat_actor: int
		if phase == "action":
			seat_actor = _acting_actor
		else:
			seat_actor = int(battle.actor)
		# 行动、分身和受击保持原生关键帧，只有结束后的回槽插值。
		$Field.present_motion(_action.poses, seat_actor, _run_counter(),
			_action.recoil, {},
			_action_target, _action.graves, _action.auxiliary)
		return
	if $Field.camera_settled() and _fade_settled():
		return
	_refresh_display()


## Battle_Poison_mRun 仍推进 Object_procRUN，Battle_Monster_procCurr 在 5 帧后结束受击。
## 此时图标恢复播放，16 帧的毒发等待仍由同一场景片段完成。
func _poison_reaction_finished() -> void:
	if phase == "poison" and battle != null and not _closed:
		_action.set_idle_pose(battle.actor)
		_refresh_display()


func _poison_finished(_animation: StringName) -> void:
	if phase == "poison":
		_finish_poison()


func _object_fade_finished(_animation: StringName) -> void:
	object_fade_frame = float(FADE_STEPS)
	_refresh_display()


func _next() -> void:
	phase = "command"
	_auto_pending = false
	_auto_choice = {}
	for index in range(battle.balls.size()):
		if battle.balls[index].is_empty():
			continue
		battle.balls[index].direction = 1
		if index < 3:
			battle.balls[index].direction = 0
	_action.reset_poses(battle.balls)
	_display_balls = battle.presentation_balls()
	_clear_buttons()
	if battle.result == null and int(battle.actor) >= 3 and _turn_steps == 0:
		var targets: Dictionary = $Field.scene_motion_targets(_display_balls, 3)
		# Battle_Character_mRun 跳过动作 13。回位仍须绑定所有存活对象。
		for slot: int in targets.keys():
			if StatusEffect.uses_control_pose(_display_balls[slot].statuses):
				targets.erase(slot)
		$Field.set_scene_motion_targets(targets)
		$Actions.bind_retreat(targets, int(battle.actor))
	if battle.result != null:
		phase = "result"
		if battle.result == "won":
			# 先按真实阵容摆好 HUD（原生进 WIN 时 HUD 画的是真实队伍），再开始滑出。
			_refresh_display()
			_begin_victory()
			return
		if battle.result == "lost":
			if continue_after_defeat:
				call_deferred("_finish")
				return
			_open_defeat()
			return
		elif battle.result == "escaped":
			# 逃跑成功也走同一个 Box2 结果窗（原生 `Battle_Run_mRun` 子状态 2 的
			# `Menu_win_Box2_DrawOk`），不再用「提示 + 确认结果按钮」的替身。
			phase = "flee"
			_flee_escaped = true
			_flee_after_close = ""
			$Flee.present_message(_assets.text_message(Msg.SOURCE, Msg.Id.FLEE_SUCCEEDED))
			$Flee.show()
			$Flee.open_window()
			_refresh_display()
			return
		else:
			_set_note("战斗结束 · 确认结果")
			_button(200, "确认结果", _finish)
	elif not _manual_command():
		# 原生 `Battle_Menu_mPaint` 子状态 0：轮盘先完整播入场（7 帧），末尾才 `Battle_Menu_Auto`。
		# 所以 AUTO／敌方 AI／强制自动回合也先摆出轮盘，等入场动画结束后再选招，之后同样走
		# 接受（1–5）／退出（6–10）动画与淡出。
		_auto_pending = true
		_command_buttons()
	else:
		phase = "command"
		_command_buttons()
	_refresh_display()


## 原生状态 26 的进场顺序：胜利判定后战斗对象不再更新（`Battle_Win_mPaint` 只 blit 冻结底图），
## 底部友方怪物信息按 `BattleCanvas_mon_DrawUI` 的平方序列滑出并隐藏，右侧常驻触控键
## （OK／MON INFO／AUTO／CAPTURE／CLR）由 `EFC_mainTouchINIT` 全部撤掉，滑完才开 228×240 窗口。
func _begin_victory() -> void:
	if not _prepare_settlement():
		return
	audio_stop_requested.emit()
	exclusive_effect_requested.emit(Sound.VICTORY)
	_clear_buttons()
	$Actions.hide()
	$Field.start_hud_exit()
	if $Field.hud_exited():
		_open_result()


## 原生状态 26 WIN：`Battle_Win_init` 先 `Battle_Win_SetResult` 算好经验／金币／掉落，
## 再载入 `common/ui_window.fbm` 开 228×240 窗口；标题按 `Battle_Win_Draw` 取
## `JC_fxt2Return(13)`（一般战斗）或 `(14)`（`GameState == GAME_STATE_FIELD`，即剧情事件战）。
## 窗口打开完成后先恢复栈位置，再依次显示被动提示并发放奖励；数字展示不决定发放时机。
func _open_result() -> void:
	if phase != "result" or battle == null or battle.result != "won" or _result_opened:
		return
	if not _prepare_settlement():
		return
	_result_opened = true
	var title_id: int = 14
	if battle.allow_flee:
		title_id = 13
	$Result.open(settlement, _presentation, _progress, title_id)


func _prepare_settlement() -> bool:
	if settlement != null:
		return true
	settlement = Settlement.create(battle, _progress, _presentation.catalog,
		battle._random, _auto_announced, event_drop)
	if settlement == null:
		process_mode = Node.PROCESS_MODE_DISABLED
		return false
	return true


func _result_display_finished() -> void:
	if _closed or phase != "result" or not _result_opened or settlement == null or _settlement_announced:
		return
	_settlement_announced = true
	_restore_message_position()
	for notice: Dictionary in settlement.passive_notices:
		_say_effect_activated(int(notice.owner), int(notice.effect))
	settlement_ready.emit(settlement)
	if settlement.applied and settlement.minimum_food < Settlement.LOW_FOOD_LIMIT:
		MessageStack.say_record(Msg.Id.LOW_FOOD, [settlement.minimum_food])


func _command_buttons() -> void:
	for command: Array in [[57, "攻击", "attack"], [153, "技能", "skill"],
			[249, "防御 ↑", "guard"], [345, "逃跑", "flee"], [200, "道具", "item"]]:
		_button(command[0], command[1], _request_command.bind(command[2]))


func _request_command(action: String) -> void:
	if phase != "command":
		return
	# 原生 `Battle_Menu_mKeyPressed` 只在子状态 1（入场动画已播完）接受按键；AUTO／敌方 AI
	# 的入场动画期间由 `_wheel_intro_finished` 选招，这里不再让手动输入插队。
	if _auto_pending or not _manual_command() or $Actions.is_intro_playing():
		return
	if action == "skill" and not Battle.skill_available(battle.balls[battle.actor]):
		_choose(action)
		return
	if action == "flee" and not battle.allow_flee:
		return
	_pending_command = action
	_auto_pending = false
	_auto_choice = {}
	phase = "command_exit"
	$Actions.select_command(action)
	_refresh_display()


func _command_finished() -> void:
	if phase != "command_exit" or _closed:
		return
	var action := _pending_command
	_pending_command = ""
	phase = "command"
	# AUTO／敌方 AI 的选招在入场结束时就已经定了目标（原生随后照常进 TARGET 并由 AUTO 确认），
	# 这里直接把那份目标交给行动解析；轮盘的接受／退出／淡出已经播完。
	if not _auto_choice.is_empty():
		var choice := _auto_choice
		_auto_choice = {}
		_run(String(choice.action), int(choice.target))
		return
	if action == "item":
		_open_items("item")
	elif action == "flee":
		_choose_flee()
	else:
		_choose(action)


## 轮盘入场动画（`obj/b_icon2` 动作 0）播完：原生 `Battle_Menu_mPaint` 的子状态 0 在这一刻
## 调 `Battle_Menu_Auto`，所以 AUTO／敌方 AI 与玩家看到的是同一套轮盘与退场动画。
func _wheel_intro_finished() -> void:
	$Field.set_scene_motion_targets({})
	if not _auto_pending or phase != "command" or _closed:
		return
	if battle == null or battle.result != null:
		return
	_auto_pending = false
	_auto_choice = battle.auto_action(battle.get_manual())
	if _auto_choice.is_empty():
		battle.select_actor()
		_begin_turn()
		return
	var action := String(_auto_choice.action)
	_pending_command = action
	phase = "command_exit"
	$Actions.select_command(action)
	_refresh_display()


func _choose(action: String) -> void:
	if phase != "command":
		return
	var ball: Dictionary = battle.balls[battle.actor]
	if action == "skill" and not Battle.skill_available(ball):
		var wait_turns := Battle.skill_wait_turns(ball)
		if wait_turns > 0:
			MessageStack.say_record(Msg.Id.SKILL_WAIT, [wait_turns])
		else:
			MessageStack.say_record(Msg.Id.SKILL_SP_SHORTAGE)
		_refresh_display()
		return
	selected_action = action
	var candidates: Array[int] = battle.action_targets(action)
	if candidates.is_empty():
		battle.skip_missing_target()
		battle.select_actor()
		_begin_turn()
		return
	if action == "guard" or (action == "skill" and \
			(BattleActionProfile.skill_target_flags(int(ball.species), Battle.is_awakened(ball)) & 0x60) == 0x40):
		_run(action, candidates[0])
		return
	phase = "target"
	target = candidates[0]
	_clear_buttons()
	_refresh_display()


func _open_sys_menu() -> void:
	if phase != "command" or _closed:
		return
	if not _sys_ready:
		return
	phase = "sys"
	_clear_buttons()
	$Actions.hide()
	$SysMenu.open()
	_refresh_display()


## 覆盖层关窗动画结束后交回控制权：原生 `Battle_Clear_mRun` 的返回码 0
## （`SetNext(BATTLE_STATE_MENU, 0)`）回到的是指令菜单，`Battle_Menu_init` 重新摆好图标。
func _sys_menu_closed() -> void:
	if _closed:
		return
	phase = "command"
	$Actions.show()
	_command_buttons()
	_refresh_display()


## 原生 `Battle_Menu_Auto`：敌方、AUTO、诱惑／混乱以及玩家立即行动均自动选招；
## 只有玩家普通回合且 AUTO 关闭时等待手动输入。
func _manual_command() -> bool:
	return battle != null and battle.get_manual() and not auto_mode and not battle.forced_auto()


func _announce_auto_mode() -> void:
	if _auto_announced:
		return
	_auto_announced = true
	if Settlement.auto_experience_penalty(_progress.get("parameter", {})) != 0:
		MessageStack.say_record(Msg.Id.AUTO_BATTLE)


func _touch_command(key: int) -> void:
	var keys := {TouchCode.Key.OK: "Enter", TouchCode.Key.BACK: "Escape",
		TouchCode.Pad.UP: "ArrowUp", TouchCode.Pad.DOWN: "ArrowDown",
		TouchCode.Pad.LEFT: "ArrowLeft", TouchCode.Pad.RIGHT: "ArrowRight"}
	if keys.has(key):
		press(keys[key])
	elif key == TouchKey.AUTO and not phase in ["loading", "result", "defeat", "settlement_error"]:
		# 原生 `BattleCanvas_mKeyPressed:14-59`：AUTO 键在 WIN／DIE 以外的**所有**战斗状态都
		# 翻转 `BattleData + 24`（`:19` 的 `0x34000000` 掩掉 26／28／29）；MENU／TARGET 那两支
		# 还要 `SetNext(state, 0)` 让这一手按新状态重来（这里对应 `_next()`）。
		auto_mode = not auto_mode
		if auto_mode:
			_announce_auto_mode()
			# 手操的这一手立刻交给 AUTO；敌方回合与已经在自动选招时不必重开轮盘。
			if phase in ["command", "target"] and battle.get_manual() and not _auto_pending:
				_next()
			else:
				_refresh_display()
		else:
			# 强制自动回合不受开关影响，不能清掉待定选招。
			if _manual_command(): _auto_pending = false
			_refresh_display()
	elif phase == "command" and _manual_command():
		if key == TouchKey.MON_INFO:
			selected_action = "info"
			_open_target()
		elif key == TouchKey.CAPTURE:
			if battle.allow_flee:
				_open_items("capture")


func _change_target(change: int) -> void:
	var candidates: Array = _target_candidates()
	target = candidates[posmod(candidates.find(target) + change, candidates.size())]
	_refresh_display()


static func _selection_delta(key: String) -> int:
	if key in ["ArrowLeft", "ArrowUp"]:
		return -1
	return 1


func press(key: String) -> void:
	if _closed:
		return
	if key == "Book":
		_touch_command(TouchKey.AUTO)
		return
	if key == "Info":
		_touch_command(TouchKey.MON_INFO)
		return
	if key == "Capture":
		_touch_command(TouchKey.CAPTURE)
		return
	if phase == "sys":
		$SysMenu.handle_key(key)
		return
	var confirm := key in ["Enter", "Space"]
	if phase == "items":
		$Items.handle_key(key)
	elif phase == "info":
		$Info.handle_key(key)
	elif phase == "encounter" and (confirm or key == "Escape"):
		_abandon()
	elif phase == "defeat":
		# 原生状态 28 DIE：方向盘左右换是／否，OK 落键（确定页只有一颗键）。
		if key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"]:
			$Defeat.move_selection(_selection_delta(key))
		elif confirm:
			$Defeat.accept()
	elif phase == "flee":
		if $Flee.is_transitioning():
			return
		if key == "Escape":
			$Flee.cancel()
		elif key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"]:
			$Flee.move_selection(_selection_delta(key))
		elif confirm:
			$Flee.accept()
	elif phase == "capture_result":
		# 原生 `Battle_Capture_Action_mKeyPressed`：只有结果窗稳态时 OK 才关窗（相位 4 → -1）。
		if confirm and not $CaptureBox.is_transitioning():
			$CaptureBox.close_window()
	elif phase == "settlement_error":
		if confirm:
			_exit_to_title()
	elif phase == "result":
		if settlement != null:
			$Result.handle_key(key)
		elif not $Field.hud_exited():
			# 原生状态 26 子状态 0（开窗前）不响应确认：滑出动画期间按确认不能直接回地图。
			pass
	elif phase == "command":
		if key == "Escape":
			_open_sys_menu()
		elif confirm:
			_request_command("attack")
		elif key == "ArrowLeft":
			_request_command("skill")
		elif key == "ArrowUp":
			_request_command("guard")
		elif key == "ArrowRight":
			_request_command("flee")
		elif key == "ArrowDown":
			_request_command("item")
	elif phase == "target":
		if key in ["ArrowLeft", "ArrowUp"]:
			_change_target(-1)
		elif key in ["ArrowRight", "ArrowDown"]:
			_change_target(1)
		elif confirm:
			_confirm_target()
		elif key == "Escape":
			if selected_action in ["item", "capture"]:
				_open_items(selected_action, $Items.playback_state())
			else:
				_next()


func _target_candidates() -> Array[int]:
	if selected_action not in ["info", "item", "capture"]:
		return battle.action_targets(selected_action)
	var output: Array[int] = []
	for index in battle.balls.size():
		var ball: Dictionary = battle.balls[index]
		if ball.is_empty():
			continue
		if selected_action == "item" and index < 3:
			continue
		if selected_action == "capture" and index >= 3:
			continue
		# 道具要能对倒下的同伴用（复活道具就是索引 17／18 那两件，`Ball_stdUse` 对它们的
		# 「HP 非 0」检查是反过来用的），所以只有情报／捕获跳过倒下的对象。
		if selected_action != "item" and int(MemberState.value(ball, "hp")) <= 0:
			continue
		output.append(index)
	return output


func _open_target() -> void:
	var candidates := _target_candidates()
	if candidates.is_empty():
		_next()
		return
	target = candidates[0]
	phase = "target"
	_clear_buttons()
	_refresh_display()


func _target_pressed(index: int) -> void:
	if phase != "target" or not _target_candidates().has(index):
		return
	if target == index:
		_confirm_target()
	else:
		target = index
		_refresh_display()


func _capture_notice(block: Battle.CaptureBlock) -> void:
	if block == Battle.CaptureBlock.LEVEL:
		MessageStack.say_record(Msg.Id.CAPTURE_LEVEL)
	elif block == Battle.CaptureBlock.ISLAND_ONLY:
		MessageStack.say_record(Msg.Id.CAPTURE_ISLAND_ONLY)


func _confirm_target() -> void:
	if selected_action == "capture":
		var block: Battle.CaptureBlock = battle.capture_block(battle.balls[target])
		if block != Battle.CaptureBlock.NONE:
			_capture_notice(block)
			return
	phase = "target_exit"
	_refresh_display()
	$Field.accept_target(target)


func _target_accepted(index: int) -> void:
	if phase != "target_exit" or _closed or index != target:
		return
	phase = "target"
	if selected_action == "info":
		phase = "info"
		$Info.open_monster(battle.balls[target], _presentation)
		_refresh_display()
	elif selected_action == "capture":
		_run_capture()
	elif selected_action == "item":
		_use_item()
	else:
		_run(selected_action, target)


## 原生 `Battle_Target_mKeyPressed` 的确认分支：`Ball_stdUseEx`（内部 `Ball_stdUse`）
## 先算效果与扣道具，再按返回码选 `b_effect` 动作：1／15／16／17 → 27、3 → 28、5 → 27＋28、
## 7 → 29，9 → 先 `Battle_Die_Revival(obj, 1, 0)` 再 29。返回 0／2／4／6／… 的那几支不推进状态，
## 所以「HP 已满」这类结果只是显示 msg.fxt 482／483／484，道具不消耗、仍停在选目标。
func _use_item() -> void:
	phase = "target"
	var item_id: int = int(selected_item.get("id", -1))
	if item_id < 0 or not _consume_item.is_valid():
		push_error("战斗道具记录或扣除入口不可用")
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	if _inventory_count(item_id) <= 0:
		_set_note("道具数量不足。")
		_refresh_display()
		return
	var response: Dictionary = battle.begin_item(selected_item, target)
	if response.is_empty():
		return
	if not response.get("ok", false):
		push_error("战斗道具使用失败：%s" % str(response.get("error", "")))
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	var code: int = int(response.get("code", 0))
	if response.has("passive_slots_before"):
		_say_effect_activated(target, ItemEffect.FEEL_PASSIVE, response.passive_slots_before)
	# 扣道具只看 `Ball_stdUse` 的 `v6`：经验窗口、随机生成等分支也要扣，并不止会播特效的那几种。
	if bool(response.get("consumed", false)) and not _consume_item.call(item_id, 1):
		push_error("战斗道具扣除失败：%d" % item_id)
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	# 原生 `Battle_Target_mKeyPressed` 是 `Game_infoInit` 的调用点之一。
	_set_note(_item_message(code))
	# 原生 switch 只处理 0..17；18（吃不下了）不推进状态，只弹 495，仍停在选目标。
	if not Battle.item_starts_action(code):
		_refresh_display()
		return
	_begin_item_action(code)


## 使用道具后由场景片段保持效果的播放时间，片段结束后进入回位。
func _begin_item_action(code: int) -> void:
	phase = "action"
	_acting_actor = battle.actor
	_action_target = target
	_action_kind = "item"
	var effects: Array[Dictionary] = []
	if code in [ItemEffect.Code.HP, ItemEffect.Code.BOTH, ItemEffect.Code.FEEL_GOOD,
			ItemEffect.Code.FEEL_BAD, ItemEffect.Code.FOOD_RESTORED]:
		effects.append({"slot": target, "action": HitEffect.ITEM_HP_ACTION})
	if code in [ItemEffect.Code.SP, ItemEffect.Code.BOTH]:
		effects.append({"slot": target, "action": HitEffect.ITEM_SP_ACTION})
	if code in [ItemEffect.Code.REVIVED, ItemEffect.Code.CURED]:
		effects.append({"slot": target, "action": HitEffect.REVIVE_ACTION})
	if code == ItemEffect.Code.REVIVED:
		_action.drop_grave(target)
	_display_balls = battle.presentation_balls()
	_fade.clear()
	selected_item = {}
	_action.begin_item(_display_balls, battle.balls, battle.actor, effects)


## `Ball_stdUseEx` 的返回码 → 提示文本。拼装规则（HP／SP 前缀、481 的百分比）与其他
## 调用方共用 `ItemEffect.describe`，这里只把记录号接到本视图的文本源。
func _item_message(code: int) -> String:
	return ItemEffect.describe(code, selected_item.get("detail_slots", []),
		func(id: int) -> String: return _assets.text_message(Msg.SOURCE, id))


## 目标确认后把演出交给场景，投球结束前不扣球、不预判成败。
func _run_capture() -> void:
	if phase != "target" or _closed:
		return
	var item_id: int = int(selected_item.get("id", -1))
	if item_id < 0 or not _consume_item.is_valid():
		push_error("捕获道具记录或扣除入口不可用")
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	if _inventory_count(item_id) <= 0:
		phase = "target"
		_set_note("捕获道具数量不足，无法捕获。")
		_refresh_display()
		return
	phase = "capture"
	_clear_buttons()
	_acting_actor = battle.actor
	_action_target = target
	_action_kind = "capture"
	_capture_caught = false
	_action.stop()
	_turn_steps = 0
	_display_balls[target].direction = BattleSide.Code.ENEMY
	_refresh_display()
	_field.capture_begin(target)


func _capture_entered() -> void:
	exclusive_effect_requested.emit(Sound.CAPTURE_START)


func _capture_thrown() -> void:
	if phase != "capture" or _closed:
		return
	var response: Dictionary = battle.throw_capture(selected_item, _action_target, _consume_item)
	if response.is_empty():
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	if not response.get("ok", false):
		_field.capture_sequence.reset()
		_field.set_scene_motion_targets({})
		battle_music_requested.emit()
		phase = "target"
		if response.has("block"):
			_capture_notice(response.block)
		else:
			_set_note("无法捕获：%s" % str(response.get("error", "未知错误")))
		_refresh_display()
		return
	_capture_caught = response.caught
	selected_item = {}
	_field.capture_sequence.play_result(_capture_caught)


func _open_items(kind: String, previous: Dictionary = {}) -> void:
	selected_action = kind
	phase = "items"
	_clear_buttons()
	$Items.open_items(kind, _progress, _presentation, previous)
	_refresh_display()


func _item_chosen(item: Dictionary) -> void:
	if phase != "items" or _closed:
		return
	selected_item = item
	_open_target()


func _content_sequence_error(clips: Array[StringName]) -> String:
	var error: String = $Field.content_sequence_error(_acting_actor, clips)
	if not error.is_empty():
		return error
	for clone_clip: StringName in _content_monster.clone_clips.values():
		var clone_sequence: Array[StringName] = [clone_clip]
		error = $Field.content_sequence_error(_acting_actor, clone_sequence)
		if not error.is_empty():
			return error
	return ""


func _run(action: String, chosen_target: int) -> void:
	if phase in ["action", "result"] or _closed:
		return
	phase = "action"
	_clear_buttons()
	_acting_actor = battle.actor
	_action_target = chosen_target
	_action_kind = action
	var before: Array = battle.presentation_balls()
	var ball: Dictionary = battle.balls[battle.actor]
	var species := int(ball.species)
	var identity := MonsterAnimation.battle_identity_for(species, Battle.is_awakened(ball))
	var content_hits: Variant = null
	var content_clones_all := false
	var clips: Array[StringName] = []
	_content_monster = null
	if action != "guard" and MonsterAnimation.uses_content_actions(identity):
		var catalog := AssetCatalog.load_monster_content_catalog()
		_content_monster = catalog.monsters[species] as MonsterContent
		var awakened := Battle.is_awakened(ball) and not _content_monster.awakened.is_empty()
		if action == "skill":
			if awakened:
				clips = _content_monster.awakened_skill_clips
			else:
				clips = _content_monster.skill_clips
		elif awakened:
			clips = _content_monster.awakened_attack_clips
		else:
			clips = _content_monster.attack_clips
		var sequence_error: String = _content_sequence_error(clips)
		if not sequence_error.is_empty():
			push_error(sequence_error)
			process_mode = Node.PROCESS_MODE_DISABLED
			return
		content_hits = []
		var events: Dictionary = $Field.content_events(_acting_actor, clips, _content_monster.clone_clips)
		for hit_id: String in events.hits:
			content_hits.append(_content_monster.hit_events[hit_id])
		for clone_id: String in events.clones:
			if bool(_content_monster.clone_events.get(clone_id, {}).get("all", false)):
				content_clones_all = true
	var frame_counts := {species: _frame_counts.get(identity, {})}
	var segment_frames := {species: _segment_frames.get(identity, {})}
	var response: Dictionary
	if content_hits == null:
		response = battle.act(action, chosen_target, frame_counts, segment_frames, true)
	else:
		response = battle.act(action, chosen_target, frame_counts, segment_frames,
			true, content_hits, content_clones_all)
	if response.is_empty():
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	if not response.get("ok", false):
		phase = "settlement_error"
		_set_note("无法执行战斗：%s；返回标题后请读取存档。" % str(response.get("error", "未知错误")))
		$Actions.show()
		_button(200, "返回标题", _exit_to_title)
		_refresh_display()
		return
	_action_target = int(response.target)
	if _content_monster != null:
		_content_candidates.assign(response.candidates)
	_display_balls = battle.presentation_balls()
	for index in range(before.size()):
		if before[index].is_empty():
			continue
		_display_balls[index].hp = before[index].hp
		_display_balls[index].statuses = before[index].statuses.duplicate(true)
		_display_balls[index].direction = before[index].direction
		if index != _acting_actor:
			_display_balls[index].speed = before[index].speed
		else:
			_display_balls[index].speed = battle.balls[index].speed
	# 离开 MENU／TARGET 时原生用 `mHide(0)` 把所有人清零。
	_fade.clear()
	if action == "guard":
		effect_requested.emit(Sound.DEFENCE)
	if _content_monster != null:
		_action.begin_content(_display_balls, battle.balls, _acting_actor, action == "skill")
		_refresh_display()
		if not $Field.play_content_sequence(_acting_actor, clips):
			process_mode = Node.PROCESS_MODE_DISABLED
	else:
		_action.play(response.steps, _display_balls, battle.balls, battle.resolve_action_step)


func _content_hit(hit_id: StringName, target: int) -> void:
	if phase != "action" or _content_monster == null or \
			process_mode == Node.PROCESS_MODE_DISABLED:
		return
	var sounds: Array[int] = []
	var hits: Array[Dictionary] = battle.resolve_content_hit(
		_content_monster.hit_events[String(hit_id)], target, sounds)
	_action.apply_content_hits(hits, sounds)


func _content_clone(clone_id: StringName) -> void:
	if phase != "action" or _content_monster == null or \
			process_mode == Node.PROCESS_MODE_DISABLED:
		return
	var key := String(clone_id)
	var config: Dictionary = _content_monster.clone_events.get(key, {})
	var targets: Array
	if bool(config.get("all", false)):
		targets = _content_candidates
	else:
		targets = [_action_target]
	if bool(config.get("skip_first", false)):
		targets = targets.slice(1)
	for clone_target: int in targets:
		var entry := {"origin": _acting_actor, "target": clone_target,
			"action": AniAction.Clip.IDLE, "frame": 0, "offset": Vector2(0, 1)}
		if bool(config.get("target_relative", false)):
			entry["motion"] = Vector4(0, 0, 1, 0)
		var slot: int = _action.add_content_clone(entry, $Field.content_clone_capacity())
		if slot < 0:
			push_error("精灵分身数量超过表现槽位")
			process_mode = Node.PROCESS_MODE_DISABLED
			return
		$Field.register_content_clone(slot, clone_target)
		_refresh_display()
		if not $Field.play_content_clone(slot, _content_monster.clone_clips[key]):
			process_mode = Node.PROCESS_MODE_DISABLED
			return


func _content_clone_finished(slot: int) -> void:
	if phase == "action" and _content_monster != null and \
			process_mode != Node.PROCESS_MODE_DISABLED:
		_action.remove_content_clone(slot)
		_refresh_display()


func _content_reaction_finished(actor: int) -> void:
	if phase == "action" and _content_monster != null and \
			process_mode != Node.PROCESS_MODE_DISABLED:
		_action.content_reaction_finished(actor)


## 开场只对最后一次成功的先手判定提示；同效果的多个装备只取第一个有效槽。
func _announce_opening_passive() -> void:
	var owner: int = battle.opening_passive_owner
	battle.opening_passive_owner = Battle.NO_TARGET
	if owner == Battle.NO_TARGET:
		return
	_say_effect_activated(owner, Battle.PRIORITY_PASSIVE)


func _say_effect_activated(owner: int, effect: int, saved_slots: Array = []) -> void:
	var catalog: GameplayData = _assets.load_gameplay_catalog()
	if catalog == null:
		push_error("战斗被动提示无法读取玩法目录")
		return
	var slots: Array = saved_slots
	if slots.is_empty():
		slots = battle.balls[owner].passive_slots
	for slot: Array in slots:
		if int(slot[1]) <= 0:
			continue
		var definition: PassiveDefinition = catalog.passive(int(slot[0]))
		if definition == null:
			push_error("战斗被动提示找不到技能 %d" % int(slot[0]))
			return
		if definition.effect == effect:
			_say_passive_record(owner, definition.id)
			return


func _say_passive_record(owner: int, passive_id: int) -> void:
	var passive_name: String = _assets.text_message(PASSIVE_NAME_SOURCE,
		PASSIVE_NAME_RECORD % passive_id)
	var color := PASSIVE_NOTICE_ALLY_COLOR
	if owner < Battle.ENEMY_SLOTS:
		color = PASSIVE_NOTICE_ENEMY_COLOR
	MessageStack.say("%s[%s] %s" % [color, passive_name,
		_assets.text_message(Msg.SOURCE, Msg.Id.PASSIVE_ACTIVATED)])


## 两条结果片段各有一个结算事件。重复通知不会再扣球、入包或选择行动者。
func _settle_capture() -> void:
	if phase != "capture" or _closed or process_mode == Node.PROCESS_MODE_DISABLED:
		return
	if _capture_caught and not _capture_monster.is_valid():
		push_error("捕获入口不可用")
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	var outcome: Dictionary = battle.finish_capture()
	if outcome.is_empty():
		return
	if outcome.caught or outcome.escaped:
		_display_balls[_action_target] = {}
	if outcome.caught:
		effect_requested.emit(Sound.CAPTURE_SUCCESS)
		var grant: MonsterAcquisition.Outcome = _capture_monster.call(outcome.record)
		if grant == MonsterAcquisition.Outcome.BAG_FULL:
			_set_note("怪物背包已满，捕获到的精灵没有入包")
		elif grant == MonsterAcquisition.Outcome.INVALID_DATA:
			process_mode = Node.PROCESS_MODE_DISABLED
			return
	else:
		effect_requested.emit(Sound.CAPTURE_FAILURE)
		if outcome.escaped:
			MessageStack.say_record(Msg.Id.CAPTURE_ESCAPED)
	_refresh_display()


## 原生 `Battle_Capture_Action_mPaint`：演出收尾后开 Box2 结果窗（`Menu_win_Box2_DrawOk`），
## 正文是 msg.fxt 12「抓捕成功」／11「抓捕失败」；按下 OK 收窗后才切 POSITION。
func _open_capture_result() -> void:
	if phase != "capture" or _closed or process_mode == Node.PROCESS_MODE_DISABLED:
		return
	phase = "capture_result"
	var message := Msg.Id.CAPTURE_FAILED
	if _capture_caught:
		message = Msg.Id.CAPTURE_SUCCEEDED
	$CaptureBox.present(_assets.text_message(Msg.SOURCE, message), Box2Prompt.Footer.OK)
	$CaptureBox.show()
	$CaptureBox.open_window()
	_refresh_display()


func _capture_box_confirmed() -> void:
	if phase == "capture_result" and not $CaptureBox.is_transitioning():
		$CaptureBox.close_window()


## 结果窗收完（原生 `MainData` 的窗口相位回到 -4）：移除主角对象、退场偏移复位，再切 POSITION。
func _capture_box_finished(opened: bool) -> void:
	if opened or phase != "capture_result" or _closed:
		return
	$CaptureBox.hide()
	$Field.capture_end()
	battle_music_requested.emit()
	_state_25()


## 原生 `Battle_Menu_mHide`／`Battle_Taget_mHide`：指令窗口（MENU）盯行动者、
## 目标窗口（TARGET）盯当前光标，把**主体后面那一号**对象（`n2 = 主体 + 1`，主体 ∈ {0,1,3,4}
## 时才算；2／5 是最前排，没有遮挡所以不动）的 `extended_state[541]` 每帧 +1 到 7，
## `Object_drawSPRITE` 按 `alpha = 256 - 12 * n` 画；其余对象一律归 0。
## `Battle_Menu_destroy`／`Battle_Target_destroy` 会以 `mHide(0)` 把所有人清零，所以淡出只在
## 这两个状态里存在。
##
## 原生实测（`rec3.mp4`，菜单态 vs 目标态同一帧比对）：淡出的只有**一只**，亮度比 0.66–0.70
## ≒ 172/256，其余同伴亮度比 1.00。本项目按表现要求把**行动方除行动者以外的所有怪物**一起淡出
## （原生那一只在其中），并同样以每 0.05 秒 +1 的节奏走到 7 帧。
func _refresh_fade() -> void:
	var targets := _fade_targets()
	if targets == _fade_targets_active:
		return
	_fade_player.stop()
	_fade_targets_active.assign(targets)
	var previous := _fade.duplicate()
	_fade.clear()
	_fade_from.clear()
	for index: int in targets:
		_fade_from[index] = float(previous.get(index, 0.0))
		_fade[index] = _fade_from[index]
	if not targets.is_empty():
		_fade_player.play(&"fade")
		_fade_player.advance(0.0)


## 指令窗口：行动方除行动者之外的所有在场怪物；目标窗口：原生那一只（`主体 + 1`）。
func _fade_targets() -> Array:
	var targets: Array = []
	if battle == null:
		return targets
	if phase in ["command", "command_exit"]:
		var actor := int(battle.actor)
		for index in _display_balls.size():
			if index == actor or _display_balls[index].is_empty():
				continue
			if (index < 3) == (actor < 3):
				targets.append(index)
		return targets
	if phase in ["target", "target_exit"]:
		var faded := -1
		if target in [0, 1, 3, 4]:
			faded = target + 1
		if faded >= 0 and faded < _display_balls.size() and not _display_balls[faded].is_empty():
			targets.append(faded)
	return targets


func _fade_settled() -> bool:
	for index: int in _fade_targets():
		if float(_fade.get(index, 0)) < FADE_STEPS:
			return false
	return true


## 原生把 `BattleData + 0x44` 置 6（`Param_dmgBASIC` 的暴击分支），`BattleCanvas_mRun`
## 每帧按 `(计数 − 1) & 3` 给整屏加 `(±3, ±3)` 的四相位偏移，帧末 `EFC_mainDRAW` 再清零。
## 所以只有暴击命中会抖，幅度 3 像素、共 6 帧，且连 UI 一起抖。
func _shake_hit() -> void:
	var player: AnimationPlayer = $Shake
	player.stop()
	player.play(&"hit")
	player.advance(0.0)


func _choose_flee() -> void:
	if phase != "command":
		return
	if not battle.allow_flee:
		return
	phase = "flee"
	_flee_escaped = false
	_flee_after_close = ""
	_clear_buttons()
	$Flee.present_select(_assets.text_message(Msg.SOURCE, Msg.Id.FLEE_PROMPT))
	$Flee.show()
	$Flee.open_window()
	_refresh_display()


## 系统菜单持有本场的实时设置，战斗中切换后无需重新开战。
func _free_revive_enabled() -> bool:
	return $SysMenu.settings.cheat == 1


## Battle_Position_mRun 先处理剧情触发器 8，再按 0x2E0 分流至 DIE2（5、6、7、9）。
## 其余类型优先使用道具；无道具时仅作弊模式可用免费复活替代现金购买。
## 整屏先 `Battle_info_Capture()` 拍成模糊半透明底
## （`$Defeat` 是 WindowTransition，背景层由 `UiWindows` 的窗口栈统一挂），每条消息均完整收窗后再开窗。
func _open_defeat() -> void:
	if phase == "defeat" or _closed:
		return
	phase = "defeat"
	_clear_buttons()
	$Defeat.show()
	if battle.kind in [Battle.Kind.QUICK, Battle.Kind.RANKED, Battle.Kind.FRIENDLY, Battle.Kind.REMATCH]:
		network_defeat_ready.emit()
		_show_defeat_page(DefeatPage.NETWORK)
	elif _revive_available():
		_show_defeat_page(DefeatPage.ITEM)
	elif _free_revive_enabled():
		_show_defeat_page(DefeatPage.FREE_REVIVE)
	else:
		_show_defeat_page(DefeatPage.EXIT)
	$Defeat.open_window()
	_refresh_display()


## 换一页：通用确认框先收起上一条，再展开新正文。
func _show_defeat_page(page: int) -> void:
	_defeat_page = page
	match page:
		DefeatPage.FREE_REVIVE:
			$Defeat.present_select("免费复活吗?", 1)
		DefeatPage.ITEM:
			$Defeat.present_select(_assets.text_message(Msg.SOURCE,
				Msg.Id.REVIVE_PROMPT) % ["", _revive_item_name()], 1)
		DefeatPage.REVIVED:
			$Defeat.present_message(_assets.text_message(Msg.SOURCE, Msg.Id.REVIVE_DONE))
		DefeatPage.RETURN:
			$Defeat.present_select(_assets.text_message(Msg.SOURCE, Msg.Id.RETURN_TO_MENU), 1)
		DefeatPage.EXIT:
			$Defeat.present_message(_assets.text_message(Msg.SOURCE, Msg.Id.DEFEAT_RETURN))
		DefeatPage.NETWORK:
			# `Battle_Die2_mPaint` 依类型拼两条原生文案；挑战战（类型 8）仍走普通复活页。
			var text_ids := {Battle.Kind.QUICK: Msg.Id.NETWORK_DEFEAT_QUICK,
				Battle.Kind.RANKED: Msg.Id.NETWORK_DEFEAT_RANKED,
				Battle.Kind.FRIENDLY: Msg.Id.NETWORK_DEFEAT_FRIENDLY,
				Battle.Kind.REMATCH: Msg.Id.NETWORK_DEFEAT_REMATCH}
			$Defeat.present_message(_assets.text_message(Msg.SOURCE, text_ids[battle.kind]) +
				_assets.text_message(Msg.SOURCE, Msg.Id.NETWORK_DEFEAT_SUFFIX))
	_refresh_display()


## 选择页落键：是／否。
func _defeat_chosen(accepted: bool) -> void:
	if phase != "defeat" or _closed:
		return
	match _defeat_page:
		DefeatPage.FREE_REVIVE, DefeatPage.ITEM:
			if accepted:
				_defeat_revive()
			else:
				_defeat_previous = _defeat_page
				_show_defeat_page(DefeatPage.RETURN)
		DefeatPage.RETURN:
			if accepted:
				_defeat_exit("title")
			else:
				_show_defeat_page(_defeat_previous)


## 确定页落键。
func _defeat_confirmed() -> void:
	if phase != "defeat" or _closed:
		return
	match _defeat_page:
		DefeatPage.REVIVED:
			_defeat_exit("resume")
		DefeatPage.NETWORK, DefeatPage.EXIT:
			_defeat_exit("title")


## 原生子状态 3 的「是」：扣 1 个复活道具（`Item_stdDels(7, 23, 1, 1)`）→ 全队
## `Battle_Die_Revival` 回满 → 子状态 4「全部复活了」；确定后 `SetNext(POSITION)` 继续战斗。
func _defeat_revive() -> void:
	if battle.result != "lost":
		return
	if _defeat_page == DefeatPage.ITEM:
		var item_id: int = Battle.revive_item_id()
		if not _consume_item.is_valid():
			push_error("复活道具扣除入口不可用")
			process_mode = Node.PROCESS_MODE_DISABLED
			return
		if not _consume_item.call(item_id, 1):
			_set_note("复活道具数量不足。")
			return
	elif _defeat_page != DefeatPage.FREE_REVIVE or not _free_revive_enabled():
		return
	battle.revive()
	_display_balls = battle.presentation_balls()
	_action.stop()
	_action.graves.clear()
	_action.reset_poses(_display_balls)
	_show_defeat_page(DefeatPage.REVIVED)


## 关窗后再做收尾：`resume` 回战斗（复活成功），`title` 走 `completed` 的败北出口（`Game_out`）。
func _defeat_exit(after: String) -> void:
	_defeat_after_close = after
	$Defeat.close_window()


func _defeat_transition_finished(opened: bool) -> void:
	if opened or phase != "defeat" or _closed or $Defeat.is_replacing():
		return
	$Defeat.hide()
	var after := _defeat_after_close
	_defeat_after_close = ""
	if after == "resume":
		_state_25()
	elif after == "title":
		# `_finish()` 只接受结果相位（它会再读一次 `battle.result`）。
		phase = "result"
		_finish()


## 背包里还剩几个复活道具：`_progress.inventory` 的键可能是数字或数字字符串
## （`Story` 的背包校验接受两种写法），使用后直接从内存存档扣除。
func _revive_available() -> bool:
	var item_id := Battle.revive_item_id()
	return _inventory_count(item_id) > 0


func _inventory_count(item_id: int) -> int:
	var inventory: Variant = _progress.get("inventory", {})
	if not inventory is Dictionary:
		return 0
	var total := 0
	for key: Variant in inventory:
		if key is int and int(key) == item_id and inventory[key] is int:
			total += int(inventory[key])
		elif key is String and key.is_valid_int() and int(key) == item_id and \
				inventory[key] is int:
			total += int(inventory[key])
	return total


## 复活道具的显示名：优先取背包行的名字（与道具窗口同一套记录），拿不到再按道具记录取。
func _revive_item_name() -> String:
	var item_id := Battle.revive_item_id()
	var rows: Array = ItemInventoryRules.rows_for_bag(_progress, _presentation.catalog,
		ItemInventoryRules.Bag.ITEMS)
	for row: Dictionary in rows:
		if int(row.get("id", -1)) == item_id:
			return _presentation.item_name(row)
	var entry: ItemDefinition = _presentation.catalog.item(item_id)
	if entry == null:
		return "--"
	return _assets.text_message("common/item_basic.dat", entry.name_record)


func _flee_chosen(accepted: bool) -> void:
	if phase != "flee" or _closed:
		return
	if not accepted:
		_flee_after_close = "command"
		$Flee.close_window()
		return
	# 原生 `Battle_Run_mKeyPressed` 在关窗之前就掷 `Param_atkIsRUNAWAY()`，把结果写进
	# 答案字段；关窗（相位 −4）后 `Battle_Run_mRun` 才重开窗显示 msg 8／9。
	var response: Dictionary = battle.flee()
	if not response.ok:
		# 逃跑被拒（事件战／演示模式）：关窗回指令。
		_flee_after_close = "command"
		$Flee.close_window()
		return
	_flee_escaped = bool(response.escaped)
	_flee_after_close = "result"
	$Flee.close_window()


## 结果页的确定键：成功回野外地图（原生 `GameCanvas_SetNext(GAME_STATE_FIELD)`），
## 失败进状态 25 POSITION 收尾这一回合（原生 `Battle_Target_Next` 的 case 4）。
func _flee_confirmed() -> void:
	if phase != "flee" or _closed:
		return
	_flee_after_close = "position"
	if _flee_escaped:
		_flee_after_close = "finish"
	$Flee.close_window()


func _flee_transition_finished(opened: bool) -> void:
	if opened or _closed or phase != "flee":
		return
	var after := _flee_after_close
	_flee_after_close = ""
	match after:
		"result":
			var message := Msg.Id.FLEE_FAILED
			if _flee_escaped:
				message = Msg.Id.FLEE_SUCCEEDED
			$Flee.present_message(_assets.text_message(Msg.SOURCE, message))
			$Flee.open_window()
		"command":
			$Flee.hide()
			_next()
		"finish":
			$Flee.hide()
			# `_finish()` 只接受结果相位（它会再读一次 `battle.result == "escaped"`）。
			phase = "result"
			_finish()
		"position":
			$Flee.hide()
			_state_25()


func _finish() -> void:
	if phase != "result" or battle.result == null or _closed:
		return
	_closed = true
	phase = "loading"
	_clear_buttons()
	$Result.hide()
	var outcome := {"result": battle.result, "party": battle.balls.slice(3).duplicate(true)}
	if settlement != null:
		outcome["settlement"] = settlement
	completed.emit(outcome)


func _abandon() -> void:
	if _closed:
		return
	_closed = true
	abandoned.emit(_exit_payload())


## 系统菜单主菜单的「是」（`Battle_MainMenu_mRun` 返回码 1 → `Game_out()`）：
## 单机战斗只切回 Prime 标题，不回地图、不结算，也不替原生补存档写入。
func _exit_to_title() -> void:
	if _closed:
		return
	_closed = true
	title_requested.emit(_exit_payload())


## 非结算出口的变更已在战斗中写入内存存档。
func _exit_payload() -> Dictionary:
	return {}


## 战斗里的文字提示统一走原生全局提示栈（`Game_infoInit` / `Game_infoDraw`，
## 见 `wiki\ui\message-stack.md`）：原生给每条消息先铺半透明黑底再画字，战斗窗不自己
## 持有一块浮层。逐次伤害（`Param_dmgNUMBER` 的场上数字）与加载占位两条通道都不走，
## 见各自的调用点注释。
func _set_note(text: String) -> void:
	# 空串由 `MessageStack.notify` 自己忽略（原生不会推空消息）。
	MessageStack.say(text)


func _clear_buttons() -> void:
	var player: AnimationPlayer = $Actions.fade_player
	if player.is_playing() and player.current_animation == &"retreat":
		# 交还位置控制权前保留场景播放器的实际进度，避免中断时退回上一帧。
		_turn_steps = maxf(_turn_steps, player.current_animation_position / STEP_SECONDS)
	$Actions.clear()
	$Field.set_scene_motion_targets({})
	_buttons.clear()


func _button(x: float, text: String, callback: Callable, enabled := true) -> void:
	$Actions.add_button(x, text, callback, enabled)
	_buttons.assign($Actions.buttons)


func _position(index: int) -> Vector2:
	return $Field.actor_render_position(index)


## 原生每个状态的 `mRun` 每帧都把镜头焦点送到 `Battle_objGetPosition2(行动者, …, a4: 70)`
## （MENU／TARGET／RUN／CHARACTER／DEFENCE 都是这一条；a4 只改 x，而 400 宽下 x 恒被夹住），
## ATTACK／SKILL 换成 `Battle_objPOS(行动者)` 与 `Battle_objPOS(目标)` 的中点 x + 目标 y
## （`Battle_Attack_mRun`、`Battle_Skill_mRun`）。状态 25 POSITION 回到
## `BattleCanvas_load` 存的焦点 (202, 244)，之后又会被下一位行动者拉回自己的槽位。
func _camera_focus(seat_actor: int) -> Vector2:
	# 状态 25 走 `Battle_Position_mRun` 的 `0x36E3A` → `Battle_mapFOCUS`，而那份焦点
	# 全库只在 `BattleCanvas_load:39-40` 写过一次，所以要插回的是**加载时的焦点**，不是下一位
	# 行动者的槽位——跟着下一位走会让滑回期间整幅画面（背景与所有战斗对象）多偏 18 像素。
	if phase in ["position", "capture", "capture_result"]:
		return $Field.load_focus()
	if phase in ["action", "result"]:
		# 防御：原生 `Battle_Defence_mRun` 每帧 `Battle_objGetPosition2(行动者, …, a4: 70)` 后
		# `Battle_mapCAMERA`，镜头停在防御者自己的槽位（70 只改 x，400 宽下 x 恒被夹住）；
		# 只有 ATTACK／SKILL 才取行动者与目标的中点。
		if _action_kind == "guard":
			return $Field.slot_position(seat_actor)
		if seat_actor < 0 or target < 0:
			return $Field.load_focus()
		var actor_slot: Vector2 = $Field.slot_position(seat_actor)
		var target_slot: Vector2 = $Field.slot_position(target)
		return Vector2((actor_slot.x + target_slot.x) / 2.0, target_slot.y)
	if seat_actor < 0 or battle == null or seat_actor >= battle.balls.size() \
			or battle.balls[seat_actor].is_empty():
		return $Field.load_focus()
	return $Field.slot_position(seat_actor)


## 原生状态 11 CHARACTER 的 `run_counter`：轮到这个怪物作指令时每帧 +1（0.05 秒/帧），`> 5` 切
## POISON→MENU。它和「指令窗口图标出现」是同一时刻开始的，所以直接跟指令图标的 `action_000`
## （7 帧 / 0.35 秒）同步，保证「其他己方怪物后移」与「选项按钮出现」同步。
## 同一回合里只增不减（取消目标选择会重播图标动画，但原生 CHARACTER 一回合只跑一次）。
## 友方后移由指令场景的位置轨直接驱动；计数继续为敌方定位及行动时的固定偏移提供数据。
func _run_counter() -> float:
	if phase == "command":
		var player: AnimationPlayer = $Actions/Commands/Art/AnimationPlayer
		if not player.current_animation.is_empty():
			_turn_steps = maxf(_turn_steps,
				mini(int(player.current_animation_position / STEP_SECONDS), 5))
	return _turn_steps


## 行动步号仅用于识别横幅触发／清除与底图压暗；横幅的连续几何由自己的场景播放器持有。
## POSITION 保持当前步号，使短技能返回待机时不会重新触发横幅。
func _banner_step() -> int:
	if phase == "action":
		return _action.current_step
	if phase == "position":
		return _action.current_step
	return -1


func _refresh_display() -> void:
	$Flee.visible = phase == "flee"
	# 行动期间 `battle.actor` 已经指向下一个行动者，站位要按本回合记下的行动者算。
	var seat_actor := -1
	if phase in ["action", "result", "capture", "capture_result"]:
		seat_actor = _acting_actor
	elif battle != null:
		seat_actor = int(battle.actor)
	$Field.set_focus(_camera_focus(seat_actor))
	_refresh_fade()
	var display_phase := phase
	if phase == "command_exit":
		display_phase = "command"
	elif phase == "target_exit":
		display_phase = "target"
	var candidates := []
	if phase == "target":
		candidates = _target_candidates()
	var steps := float(_run_counter())
	$Field.present(_display_balls, _action.poses, _action.auxiliary, _acting_actor,
		display_phase, seat_actor, target, candidates, _action.popups, steps,
		_action.recoil, _fade, {}, _action_target,
		_action.graves, _action.flashes, _banner_step())
	_action.clear_effects()
	if battle != null and battle.actor >= 0:
		$Actions.place_commands(_position(int(battle.actor)))
	if is_node_ready():
		# 第二参是「当前按住的键」：`present()` 会把它记成 `held_key`，用来挡掉同一次按住里的重复
		# 命中。过去这里恒传 0，每帧刷新都把 `held_key` 冲掉，按住 AUTO 时的轻微抖动／拖动会再发
		# 一次同一个键——AUTO 于是被连按两次（开一次、关一次），表现成「按一次只走一手」。
		# 战斗里任何相位都要留着底部操作界面：出手动画、结算、捕获这些相位原来落到 `0`
		# （= 不画），玩家在看演出时手上没有任何键。原生 `EFC_mainTouchDRAW` 对战斗状态
		# 始终给出档位，所以这里最后一档统一落到 `COMMAND`，不再传 0。
		var touch_style := TouchStyle.COMMAND
		if phase == "sys":
			touch_style = $SysMenu.touch_style()
		elif phase in ["target", "flee", "encounter", "items"]:
			touch_style = TouchStyle.SELECT
		elif phase == "info":
			touch_style = TouchStyle.INFO
		$TouchControls.present(touch_style, $TouchControls.held_key)
		# 原生 `EFC_mainTouchDRAW:138-162`：自动战斗开着时 AUTO 键按 `GRP_MODE_BRIGHT` 画，亮度
		# 取样成 64／0／64／128，即在 0 与 128 之间来回。那四档是按帧号取样的量化痕迹，按钮自己
		# 逐帧算这圈呼吸（`touch_button._apply_pulse`，0.4 秒一轮），这里只切状态。
		$TouchExtras/Auto.set_bright(auto_mode)
