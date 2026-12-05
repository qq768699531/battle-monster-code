extends Control
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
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
const Presentation = preload("res://game/battle/presentation/presentation.gd")
const Settlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const HitEffect = preload("res://game/battle/presentation/hit_effect/hit_effect.gd")
const Box2Prompt = preload("res://game/field/runtime/box2_prompt/box2_prompt.gd")
const BattleAction = preload("res://game/battle/presentation/battle_action/battle_action.gd")
const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")
const CosineMotion = preload("res://engine/anim/cosine_motion/cosine_motion.gd")
const STEP_SECONDS := FramePacing.NATIVE_FRAME_SECONDS
## 用了道具之后原生状态 21 ITEM2 空跑 16 帧（`Battle_Item2_mRun` 的 `run_counter > 15`）。
const ITEM_FRAMES := 16
## 原生 Battle_Defence_init、Battle_Capture_Action_*、Battle_Win_init。
enum Sound {
	VICTORY = 115,
	CAPTURE_START = 116,
	CAPTURE_SUCCESS = 117,
	CAPTURE_FAILURE = 118,
	DEFENCE = 134,
}
## 状态 12 POISON 空跑 16 帧（`Battle_Poison_mRun` 的 `run_counter > 15` 才切 MENU）。
const POISON_FRAMES := 16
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
## 原生状态 28 DIE 的 Box2 页（`Battle_Die_mPaint`）：3「使用%s[%s]复活吗?」、
## 5「使用100元的情报使用费可以复活」、2／6「返回主菜单吗?」、4／8「全部复活了」。
enum DefeatPage { ITEM, FEE, REVIVED, RETURN, NETWORK }
## 本场战斗的动作演出（时间轴、步骤、逐帧姿态与位移）。动作相位的全部逻辑在
## `battle_action.gd`，本页只接信号并把状态落到节点上；`_action` 在 `_ready` 里就绪。
@onready var _action: BattleAction = $BattleAction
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
var _buttons: Array[Button] = []
## 本次回合的 `Battle_Character_mRun` 的 `run_counter`（0..5）；状态 25 POSITION 收完后归 0。
var _turn_steps := 0
## 状态 12 POISON 已经空跑的帧数（16 帧后切 MENU）。
var _poison_steps := 0
## 镜头补步的 0.05 秒累计（原生 `Battle_mapCAMERA` 每个游戏帧只走一次）。
var _camera_clock := 0.0
## 指令／目标窗口期间被淡出的对象（序号 → 原生 `extended_state[541]` 的帧数 0..7）。
var _fade: Dictionary = {}
## 已经写进 `Field` 的步骤，用来避免每帧重复刷新。
var _applied_steps := 0
var _started := false
## 原生 `Battle_Die_mPaint` 的窗口文本取自 `common/msg.fxt`（`Msg.Id`）。
var _closed := false
## 原生 `BattleData + 24`（`BattleCanvas_mKeyPressed:27` 翻转）：**整场战斗持续的 AUTO 开关**，
## 不是一次性的「帮我打一手」。`Battle_Menu_Auto:52-53` 每帧读它（唯一调用点
## `Battle_Menu_mPaint:57`），置 1 时直接替当前行动者选动作，指令菜单因此不再等输入。
var auto_mode := false
## 原生 `BattleData + 25`（`BattleCanvas_mKeyPressed:30-36`）：AUTO 开启提示
## （`Msg.Id.AUTO_BATTLE`）本场只推一次。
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
## `Evt_stdSET(3, 物种)` 的事件掉落查询（由 `field_runtime` 接到 `story.event_drop_for`）。
var event_drop: Callable = Callable()
## 等待演出到第 21 帧的捕获记录。
var _capture_record: Dictionary = {}

## 捕获演出的现场：演出开始前被捕获对象那一整份球（结果窗与 fxt478 提示要它的物种／性格／品级）。
## `_capture_caught` = 本次判定结果；`_capture_result_pending` = 动作播完要开结果窗。
var _capture_ball: Dictionary = {}
var _capture_caught := false
var _capture_result_pending := false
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
	_action.return_stepped.connect(_return_stepped)
	_action.return_finished.connect(_finish_return)
	_action.hit_shake.connect(_shake_hit)
	_action.effect_requested.connect(effect_requested.emit)
	_action.capture_stage.connect(_show_capture_stage)
	$TouchControls.key_pressed.connect(_touch_command)
	$TouchControls.set_extra_buttons($TouchExtras)
	$Flee.chosen.connect(_flee_chosen)
	$Flee.confirmed.connect(_flee_confirmed)
	$Flee.transition_finished.connect(_flee_transition_finished)
	$Actions.command_finished.connect(_command_finished)
	$Actions.intro_finished.connect(_wheel_intro_finished)
	$Field.target_pressed.connect(_target_pressed)
	$Field.target_accepted.connect(_target_accepted)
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
	battle = model
	_resources = resources
	_assets = assets if assets != null else get_node_or_null("/root/AssetCatalog")
	_progress = progress
	_consume_item = consume_item
	_capture_monster = capture_monster
	$Info.hide()
	$Items.hide()
	$Result.hide()
	$Result.stage = "closed"
	$CaptureBox.hide()
	$Defeat.hide()
	_defeat_page = DefeatPage.ITEM
	_defeat_previous = DefeatPage.ITEM
	_defeat_after_close = ""
	$Actions.show()
	$Field.reset_hud()
	settlement = null
	_capture_record.clear()
	_capture_ball.clear()
	_capture_caught = false
	_capture_result_pending = false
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
	phase = "loading"
	# 原生没有「载入本战动作」这类提示（`Game_infoInit` 的战斗调用点里没有加载分支），所以不上屏。
	_frame_counts.clear()
	_segment_frames.clear()
	_action.reset_poses(battle.balls)
	_display_balls.clear()
	_turn_steps = 0
	_applied_steps = -1
	_poison_steps = 0
	_camera_clock = 0.0
	_fade.clear()
	_presentation = Presentation.new(_assets)
	if _resources == null:
		_resources = Resources.new()
		_resources.initialize(_assets)
	$Field.configure(_assets)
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
		ball.direction = 0 if index < 3 else 1
		# 待机／受击必播；攻击段、技能段与分身段按该物种导出的动作表取，
		# 所以 20／21 乃至物种自带的 22、23 都由数据决定，不再按物种写死。
		var actions := [AniAction.Clip.IDLE, AniAction.Clip.DAMAGED]
		for action: int in BattleActionProfile.clip_actions(Battle.combat_species(species)):
			actions.append(action)
		for action: int in actions:
			if not _load_action(species, action):
				return false
	_display_balls = battle.presentation_balls()
	_next()
	return not _closed


static func animation_path(species: int) -> String:
	return MonsterAnimation.battle_identity(species)


func _load_action(species: int, action: int) -> bool:
	var identity := animation_path(species)
	# 帧数由 `MonsterAnimation` 从 ANI 场景状态里一次性读出并静态缓存，
	# 不再为「物种 × 动作」各实例化一份场景。
	var count := int(MonsterAnimation.frame_counts(identity).get(action, 0))
	# 动作不在该 ANI 里就不登记帧数：真要用到它时 `act()` 会报「缺少有效动画帧数」，
	# 而不会被这一条无关动作挡住整场战斗（物种 106 的分身动作 22／23 就是原 ANI 里没有的）。
	if count <= 0:
		return true
	if not _frame_counts.has(species):
		_frame_counts[species] = {}
	_frame_counts[species][action] = count
	var budget := int(MonsterAnimation.segment_frames(identity).get(action, 0))
	if budget > count:
		if not _segment_frames.has(species):
			_segment_frames[species] = {}
		_segment_frames[species][action] = budget
	return true


## 一步已应用：把模块算好的状态落成提示，再重画。本页不再逐帧算姿态／位移。
func _action_stepped() -> void:
	var pending := _action.notes.duplicate()
	_action.notes.clear()
	if phase != "action" or _closed:
		return
	for note: Dictionary in pending:
		match String(note.get("kind", "")):
			"attribute":
				var strength := int(note.get("strength", 0))
				MessageStack.say_record(Msg.Id.DAMAGE_ADVANTAGE \
					if strength == ATTRIBUTE_ADVANTAGE else Msg.Id.DAMAGE_DISADVANTAGE)
			"passive":
				_say_passive_activated(int(note.get("owner", 0)))
	_refresh_display()


func _action_finished() -> void:
	if phase == "action" and not _closed:
		_applied_steps = -1
		if _capture_result_pending:
			_open_capture_result()
			return
		if _action_kind in ["attack", "skill", "guard"]:
			battle.finish_deferred_action()
		_state_25()


## 原生状态 25 POSITION 的入场：`BattleCanvas_SetNext(BATTLE_STATE_POSITION)` →
## `Battle_Position_init` → `Battle_objNextPosition`。
## 入场**不写回槽位**：活着的战斗对象走 `Object_objPOS(obj, obj->x, 0x18 + obj->y, 0, 0)`——
## 保留 x，只把 `Battle_Monster_procPosition` 留下的临时绘制偏移（`a4`=0x14／`a5`=0x18）抹掉；
## 写回槽位的那一支（`Battle_objGetPosition2(槽, 0)` ＋ `Object_objPOS(槽x, 槽y, …)` ＋
## `Object_objANI(obj, 19)`）是按 `extended_state` 里的帧描述符判定的另一支。
## 原版回槽是 `Battle_Position_mRun` 每帧 `x = (槽 + 当前x) / 2`、`y = (槽y + 当前y) / 2`
## （整数除法向 0 截断）的**半程收敛**，`run_counter > 10` 才切下一位——所以是逐帧滑回去的动画，
## 不是瞬移。动作切换由 `Battle_Monster_procNext`（14／15 播完 → `Object_objANI(obj, 0)`）
## 与 `Object_objANI(obj, 19)` 负责，19 映射 ANI 动作 0（待机），于是滑回期间是待机姿势。
## 工程衔接还将动作图层相对待机的横向锚点差移交给回位起点（见 `pose.idle_return_shift`），
## 只保留站位会丢掉 ANI 图层内部的整体平移，造成身体与阴影瞬间横跳。
## 工程回槽曲线见 `battle_action.gd`，采用整段 cos 缓动而非原版逐帧减半。
func _state_25() -> void:
	# 原生 `Battle_Position_mRun` 的被动 58 分支：状态 25 时对「HP 0 且还没用过」的队员
	# `Battle_Die_Revival(obj, 2, 值)`（HP = 上限 × 值 / 100、SP 回满）。
	var revived: int = battle.revive_by_passive()
	if revived >= 0:
		_action.drop_grave(revived)
	var from := {}
	for index in range(mini(6, _display_balls.size())):
		if _display_balls[index].is_empty():
			continue
		# 回位起点包含动作图层相对待机的横向平移，保证可见锚点在换姿态时不跳动。
		from[index] = $Field.actor_idle_return_shift(index, _display_balls[index])
		_action.set_idle_pose(index)
	phase = "position"
	_action.begin_return(from)
	_refresh_display()


## POSITION 的一个关键帧已推进：只需重画（模块采样整段回槽曲线）。
func _return_stepped(_frame: int) -> void:
	if phase != "position" or _closed:
		return
	_refresh_display()


func _finish_return() -> void:
	# 全部对象已经回到编队槽，下一回合的后移从 0 重新数。
	_turn_steps = 0
	_applied_steps = -1
	if _begin_poison():
		return
	_next()


## 原生顺序是 POSITION → CHARACTER → **POISON** → MENU：`Battle_Poison_init` 先在切进
## MENU 之前结算 `Param_dmgPOISON`（三段毒槽），`Battle_Poison_mRun` 再空跑 16 帧
## （0.8 秒）才 `SetNext(MENU)`。所以中毒的怪轮到它行动时先掉血、再出指令窗口。
func _begin_poison() -> bool:
	if battle == null or battle.result != null or battle.actor < 0:
		return false
	var index := int(battle.actor)
	var response: Dictionary = battle.settle_poison(index)
	var damage := int(response.get("damage", 0))
	if damage <= 0:
		return false
	_display_balls = battle.presentation_balls()
	# `Param_dmgNUMBER` 扣血后给受击方 `Object_objANI(12)`，所以毒发的这一跳也是受击动作。
	_action.set_damaged_pose(index, _poison_steps + 1)
	_action.popups.assign([{"target": index, "damage": damage, "critical": false}])
	_poison_steps = 0
	_camera_clock = 0.0
	phase = "poison"
	_clear_buttons()
	# 毒发的这一跳在原生是场上数字（`Battle_Poison_init` → `Param_dmgPOISON` → `Param_dmgNUMBER`
	# 的 kind 14 对象），不进提示栈，也没有对应的文字提示；数字由 `popups` 画。
	_refresh_display()
	return true


func _finish_poison() -> void:
	_poison_steps = 0
	if _closed:
		return
	if battle.result == null:
		var index := int(battle.actor)
		if index >= 0 and not battle.balls[index].is_empty() and int(MemberState.value(battle.balls[index], "hp")) <= 0:
			# 被毒打倒：原生走 `BattleCanvas_SetNext(POSITION)` 让状态 25 处理阵亡并换下一位。
			battle.select_actor()
	_next()


func _exit_tree() -> void:
	_closed = true
	_action.stop()


## 回合开始的后移跟指令图标动画同步，需要逐帧重排才会动起来（只在按键时刷新是看不到的）。
func _process(delta: float) -> void:
	if not _started or _closed or battle == null:
		return
	if phase == "command":
		var steps := _run_counter()
		var changed := steps != _applied_steps
		if changed:
			_applied_steps = steps
			_refresh_display()
		$Field.present_motion(_action.poses, int(battle.actor), _visual_run_counter(steps),
			_action.recoil, {}, _action_target, _action.graves)
		if battle.actor >= 0:
			$Actions.place_commands(_position(int(battle.actor)))
		if changed:
			return
	# 状态 26 的进场：等待场景动画按平方序列滑出底部信息，再开窗口。
	if phase == "result" and not $Field.hud_exited():
		return
	# 状态 12 POISON：`Battle_Poison_mRun` 每帧只跑 `Object_procRUN` + `Battle_mapFOCUS`，
	# `run_counter > 15` 才切 MENU。
	if phase == "poison":
		_camera_clock += delta
		if _camera_clock >= STEP_SECONDS:
			_camera_clock = 0.0
			_poison_steps += 1
			if _poison_steps >= POISON_FRAMES:
				_finish_poison()
		return
	# 行动期间镜头跟着行动模块的每一步走；POSITION 的滑回也由模块的 `return` 片段逐帧驱动；
	# 其余阶段按原生的 0.05 秒一帧补步，让焦点与淡出都走到自己该在的位置。
	if phase in ["action", "position"]:
		var seat_actor := _acting_actor if phase == "action" else int(battle.actor)
		$Field.present_motion(_action.visual_poses(), seat_actor, _run_counter(),
			_action.visual_recoil(), _action.visual_shifts() if phase == "position" else {},
			_action_target, _action.graves, _action.visual_auxiliary())
		return
	if $Field.camera_settled() and _fade_settled():
		return
	_camera_clock += delta
	if _camera_clock < STEP_SECONDS:
		return
	_camera_clock = 0.0
	_refresh_display()


func _next() -> void:
	phase = "command"
	_auto_pending = false
	_auto_choice = {}
	for index in range(battle.balls.size()):
		if battle.balls[index].is_empty():
			continue
		battle.balls[index].direction = 0 if index < 3 else 1
	_action.reset_poses(battle.balls)
	_display_balls = battle.presentation_balls()
	_clear_buttons()
	if battle.result != null:
		phase = "result"
		if battle.result == "won":
			# 先按真实阵容摆好 HUD（原生进 WIN 时 HUD 画的是真实队伍），再开始滑出。
			_refresh_display()
			_begin_victory()
			return
		if battle.result == "lost":
			# 原生状态 28 DIE：`Battle_Die_init` 按复活道具决定第一页（子状态 1／5），
			# 之后 3／2 或 5／7／6、4／8 在同一个 Box2 窗口里换页；确认「返回主菜单吗?」
			# 走 `Game_out()` 回标题，复活则 `SetNext(POSITION)` 继续打。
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
	elif not battle.get_manual() or auto_mode:
		# 原生 `Battle_Menu_mPaint` 子状态 0：轮盘先完整播入场（7 帧），末尾才 `Battle_Menu_Auto`。
		# 所以 AUTO／敌方 AI 也先摆出轮盘，等入场动画结束后再选招，之后同样走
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
	audio_stop_requested.emit()
	exclusive_effect_requested.emit(Sound.VICTORY)
	_clear_buttons()
	$Actions.hide()
	$Field.hud_exit_finished.connect(_open_result, CONNECT_ONE_SHOT)
	$Field.start_hud_exit()
	if $Field.hud_exited():
		_open_result()


## 原生状态 26 WIN：`Battle_Win_init` 先 `Battle_Win_SetResult` 算好经验／金币／掉落，
## 再载入 `common/ui_window.fbm` 开 228×240 窗口；标题按 `Battle_Win_Draw` 取
## `JC_fxt2Return(13)`（一般战斗）或 `(14)`（`GameState == GAME_STATE_FIELD`，即剧情事件战）。
## 奖励在窗口打开完成后交给调用方，数字展示不决定发放时机。
func _open_result() -> void:
	if phase != "result" or battle == null or battle.result != "won" or settlement != null:
		return
	settlement = Settlement.new(battle, _progress, _presentation.catalog,
		battle._random, auto_mode, event_drop)
	if not settlement.configuration_error.is_empty():
		phase = "settlement_error"
		_set_note("战斗结算配置错误，无法发放奖励；返回标题后请读取存档。")
		$Actions.show()
		_button(200, "返回标题", _exit_to_title)
		return
	$Result.finished.connect(_finish, CONNECT_ONE_SHOT)
	$Result.ready_to_grant.connect(_result_ready_to_grant, CONNECT_ONE_SHOT)
	$Result.open(settlement, _presentation, _progress,
		13 if battle.allow_flee else 14)


func _result_ready_to_grant() -> void:
	if settlement == null:
		return
	settlement_ready.emit(settlement)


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
	if not _auto_pending or phase != "command" or _closed:
		return
	if battle == null or battle.result != null:
		return
	_auto_pending = false
	_auto_choice = battle.auto_action()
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
		# 指令窗里的不可用提示：原生同类反馈经 `Game_infoInit` 进栈
		# （`Battle_Menu_mKeyPressed` 是它的调用点之一），所以走提示栈而不是战斗面板。
		_set_note("SP不足。" if int(MemberState.value(ball, "sp")) <= 0 else "技能被封印。" if
			ball.statuses.has(7) else "技能冷却尚未结束。")
		_refresh_display()
		return
	selected_action = action
	var candidates: Array[int] = battle.action_targets(action)
	if candidates.is_empty():
		_set_note("没有可用目标。")
		_refresh_display()
		return
	if action == "guard" or (action == "skill" and \
			(BattleActionProfile.skill_target_flags(int(ball.species)) & 0x60) == 0x40):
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


## 这一手是不是「玩家自己选招」：原生 `Battle_Menu_Auto` 对 0–2 号对象（敌方表）恒
## `return 1`（自动出手），只有玩家怪且 `BattleData + 24`（AUTO）为 0 时才 `return 0`
## 等玩家输入。所以敌方回合与 AUTO 期间的轮盘只是演出，手操输入不能替它出招。
func _manual_command() -> bool:
	return battle != null and battle.get_manual() and not auto_mode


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
			if not _auto_announced:
				_auto_announced = true
				MessageStack.say_record(Msg.Id.AUTO_BATTLE)
			# 手操的这一手立刻交给 AUTO；敌方回合与已经在自动选招时不必重开轮盘。
			if phase in ["command", "target"] and battle.get_manual() and not _auto_pending:
				_next()
			else:
				_refresh_display()
		else:
			# 关 AUTO 只把「玩家怪这一手」还给玩家：敌方回合的自动出招不看 AUTO（原生
			# `Battle_Menu_Auto` 对 0–2 号对象恒 return 1），清掉待定选招会让敌方这一手卡住。
			if battle.get_manual(): _auto_pending = false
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
			$Defeat.move_selection(-1 if key in ["ArrowLeft", "ArrowUp"] else 1)
		elif confirm:
			$Defeat.accept()
	elif phase == "flee":
		if $Flee.is_transitioning():
			return
		if key == "Escape":
			$Flee.cancel()
		elif key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"]:
			$Flee.move_selection(-1 if key in ["ArrowLeft", "ArrowUp"] else 1)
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


func _confirm_target() -> void:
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
## 9 → 先 `Battle_Die_Revival(obj, 1, 0)` 再 29。返回 0／2／4／6／… 的那几支不推进状态，
## 所以「HP 已满」这类结果只是显示 msg.fxt 482／483／484，道具不消耗、仍停在选目标。
func _use_item() -> void:
	phase = "target"
	var item_id := int(selected_item.get("id", -1))
	if item_id < 0 or _inventory_count(item_id) <= 0 or not _consume_item.is_valid():
		_set_note("道具数量不足或背包不可用。")
		_refresh_display()
		return
	var response: Dictionary = battle.use_item(selected_item, target)
	if not response.get("ok", false):
		return
	var code := int(response.get("code", 0))
	# 原生 `Battle_Target_mKeyPressed` 是 `Game_infoInit` 的调用点之一：道具结果的记录
	# （msg.fxt 482／483／484 等）由 `_item_message` 取出后进提示栈。
	_set_note(_item_message(code))
	# 扣道具只看 `Ball_stdUse` 的 `v6`：经验窗口、随机生成等分支也要扣，并不止会播特效的那几种。
	if bool(response.get("consumed", false)) and not _consume_item.call(item_id, 1):
		phase = "settlement_error"
		_set_note("道具扣除失败；返回标题后请读取存档。")
		$Actions.show()
		_button(200, "返回标题", _exit_to_title)
		_refresh_display()
		return
	# 原生 switch 只处理 0..17；18（吃不下了）不推进状态，只弹 495，仍停在选目标。
	if not [ItemEffect.Code.HP, ItemEffect.Code.SP, ItemEffect.Code.BOTH, ItemEffect.Code.REVIVED,
			ItemEffect.Code.CURED, ItemEffect.Code.FEEL_GOOD, ItemEffect.Code.FEEL_BAD,
			ItemEffect.Code.FOOD_RESTORED].has(code):
		_refresh_display()
		return
	_begin_item_action(code)


## 原生使用了道具之后进状态 21 ITEM2：`Battle_Item2_mRun` 空跑 `Object_procRUN`
## ＋`Battle_mapFOCUS` 16 帧（0.8 秒，特效在这段时间里播完），然后 `SetNext(POSITION)`；
## `Battle_Item2_mPaint` 只画场地，不画窗口。这里用同样的 16 步空步驱动，
## 第 0 步把 `b_effect` 挂在目标身上。
func _begin_item_action(code: int) -> void:
	phase = "action"
	_clear_buttons()
	_acting_actor = battle.actor
	_action_target = target
	_action_kind = "item"
	var frames: Array = []
	for step in ITEM_FRAMES:
		var frame: Dictionary = {"actor": battle.actor, "action": AniAction.Clip.IDLE,
			"frame": 0, "hits": []}
		if step == 0:
			# code 5（HP＋SP 一起回）在原生是连着建两个特效对象（28 与 27）。
			frame["flash"] = []
			if code in [ItemEffect.Code.HP, ItemEffect.Code.BOTH, ItemEffect.Code.FEEL_GOOD,
					ItemEffect.Code.FEEL_BAD, ItemEffect.Code.FOOD_RESTORED]:
				frame["flash"].append({"slot": target, "action": HitEffect.ITEM_HP_ACTION})
			if code in [ItemEffect.Code.SP, ItemEffect.Code.BOTH]:
				frame["flash"].append({"slot": target, "action": HitEffect.ITEM_SP_ACTION})
			# code 5（HP＋SP 一起回）在原生是连着建两个特效对象（28 与 27）；治疗异常状态
			# （`Ball_stdUse` 返回 7）在 `Battle_Target_mKeyPressed` 里走 `LABEL_25`，与复活同为动作 29。
			if code in [ItemEffect.Code.REVIVED, ItemEffect.Code.CURED]:
				frame["flash"].append({"slot": target, "action": HitEffect.REVIVE_ACTION})
			if code == ItemEffect.Code.REVIVED:
				# 原生状态 21 之后进 POSITION 时 `Battle_objANI(obj, 0)` 把复活的对象切回待机，
				# 所以这里直接把显示动作换成待机，不留墓碑。
				_action.drop_grave(target)
		frames.append(frame)
	_display_balls = battle.presentation_balls()
	_fade.clear()
	selected_item = {}
	_action.play(frames, _display_balls, battle.balls)


## `Ball_stdUseEx` 的返回码 → 提示文本。拼装规则（HP／SP 前缀、481 的百分比）与其他
## 调用方共用 `ItemEffect.describe`，这里只把记录号接到本视图的文本源。
func _item_message(code: int) -> String:
	return ItemEffect.describe(code, selected_item.get("detail_slots", []),
		func(id: int) -> String: return _assets.text_message(Msg.SOURCE, id))


## 捕获执行：原生 MENU → CAPTURE_ITEM（bag 4）→ CAPTURE_HIDE → CAPTURE_ACTION。
## 判定与步骤都在 `battle.capture`，入包发生在演出的获得帧。
## 原生在 `Battle_Capture_Action_IsCapture` 里先 `Item_stdDel(item, 1, 1)`，判定失败也照样消耗。
func _run_capture() -> void:
	if phase in ["action", "result"] or _closed:
		return
	var item_id := int(selected_item.get("id", -1))
	if item_id < 0 or _inventory_count(item_id) <= 0 or not _consume_item.is_valid():
		phase = "target"
		_set_note("捕获道具数量不足，无法捕获。")
		_refresh_display()
		return
	phase = "action"
	_clear_buttons()
	_acting_actor = battle.actor
	_action_target = target
	# 捕获成功时敌人在结果帧才消失，所以这 0.05 秒一步的演出从动作前的快照开始。
	var shown: Array = _display_balls.duplicate(true)
	# 目标可能在判定成功时就被 `battle.capture` 清掉，所以球要先把整份快照存下来：
	# 入包提示（fxt478）与结果窗都要它的物种、性格与品级。
	_capture_ball = shown[target].duplicate(true) if target >= 0 and target < shown.size() else {}
	var response: Dictionary = battle.capture(selected_item, target, _consume_item)
	if not response.get("ok", false):
		phase = "target"
		_set_note("无法捕获：%s" % str(response.get("error", "未知错误")))
		_refresh_display()
		return
	_capture_caught = bool(response.get("caught", false))
	_action_kind = "capture"
	_capture_result_pending = true
	_display_balls = shown
	_fade.clear()
	_capture_record = response.record
	selected_item = {}
	MonsterAnimation.warm("hero/h_b_01")
	$Field.capture_begin(target)
	_action.play(response.steps, _display_balls, battle.balls)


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


func _run(action: String, chosen_target: int) -> void:
	if phase in ["action", "result"] or _closed:
		return
	phase = "action"
	_clear_buttons()
	_acting_actor = battle.actor
	_action_target = chosen_target
	_action_kind = action
	var before: Array = battle.presentation_balls()
	var response: Dictionary = battle.act(action, chosen_target, _frame_counts, _segment_frames, true)
	if not response.get("ok", false):
		phase = "settlement_error"
		_set_note("无法执行战斗：%s；返回标题后请读取存档。" % str(response.get("error", "未知错误")))
		$Actions.show()
		_button(200, "返回标题", _exit_to_title)
		_refresh_display()
		return
	_action_target = int(response.target)
	_display_balls = battle.presentation_balls()
	for index in range(before.size()):
		if before[index].is_empty():
			continue
		_display_balls[index].hp = before[index].hp
		_display_balls[index].statuses = before[index].statuses.duplicate(true)
		_display_balls[index].direction = before[index].direction
		_display_balls[index].speed = before[index].speed if index != _acting_actor else battle.balls[index].speed
	# 离开 MENU／TARGET 时原生用 `mHide(0)` 把所有人清零。
	_fade.clear()
	if action == "guard":
		effect_requested.emit(Sound.DEFENCE)
	_action.play(response.steps, _display_balls, battle.balls, battle.resolve_action_step)


## 原生 `Param_atkPASSIVE` 的「被动发动」提示（`"[%s] %s"` 的第一个 `%s` 是被动记录名、
## 第二个是 `JC_fxt2Return(556)` 的正文「发动」），行首调色板码按「敌方 / 我方」分档。
func _say_passive_activated(owner: int) -> void:
	var passive_name: String = _assets.text_message(PASSIVE_NAME_SOURCE,
		PASSIVE_NAME_RECORD % Battle.passive_id_of(battle.balls[owner]))
	var color := PASSIVE_NOTICE_ENEMY_COLOR if owner < Battle.ENEMY_SLOTS \
		else PASSIVE_NOTICE_ALLY_COLOR
	MessageStack.say("%s[%s] %s" % [color, passive_name,
		_assets.text_message(Msg.SOURCE, Msg.Id.PASSIVE_ACTIVATED)])


## 捕获演出的一个分镜：位移／淡入淡出／主角投球都由 `$Field.capture_frame` 按原生帧序做，
## 这里只接结果帧（`b_effect` 37／38）与成功第 21 帧的入包（原生 `Object_objRemove` + `Ball_stdAddEx`）。
func _show_capture_stage(stage: int, frame: int, target: int) -> void:
	$Field.capture_frame(stage, frame)
	if stage == Battle.CaptureStage.WAIT and frame == 0:
		exclusive_effect_requested.emit(Sound.CAPTURE_START)
	if stage == Battle.CaptureStage.RESULT and frame == 27 and not _capture_caught:
		effect_requested.emit(Sound.CAPTURE_FAILURE)
	if stage == Battle.CaptureStage.OBTAINED:
		effect_requested.emit(Sound.CAPTURE_SUCCESS)
		if target >= 0 and target < _display_balls.size():
			_display_balls[target] = {}
		var record := _capture_record
		_capture_record = {}
		if not _capture_monster.is_valid():
			_set_note("无法入包：捕获入口不可用。")
			push_error("捕获入口不可用")
		elif not record.is_empty():
			var failure: String = _capture_monster.call(record)
			if failure.is_empty():
				_say_monster_obtained()
			else:
				_set_note(failure)


## 原生 `Ball_stdAddEx@0x85310`：捕获成功入包后推一条提示——图标帧是球记录的
## `kind_specific_85_bits`（`Item_datBasic` 类型 29 的 `表[属性] − 104` 存成无符号字节，
## 即 `common/ui_item` 的 152–157，与资源目录的属性球图标映射相同），正文是
## `Ball_stdGradeINDEX` 的品级色 + 性格名（`Ball_stdNickText` 的 fxt472..477，性格 0 是空串）
## + fxt478「%s获得」。
func _say_monster_obtained() -> void:
	if _capture_ball.is_empty() or _assets == null or _presentation == null:
		return
	var species := int(_capture_ball.get("species", 0))
	var grade := int(_capture_ball.get("grade", 0))
	var nickname := int(_capture_ball.get("nickname", 0))
	var names: Dictionary = _assets.text_messages("common/item_mon.dat")
	var name_text := "#%d" % Battle.combat_species(species)
	var definition: MonsterDefinition = _presentation.catalog.monster(
		Battle.combat_species(species))
	if definition != null and not definition.name_record.is_empty():
		name_text = str(names.get(definition.name_record, name_text))
	# 图标与品级色都由 `message_stack` 决定：这里只把球记录里的属性号交出去。
	MessageStack.push_monster(name_text, grade, nickname, int(_capture_ball.get("attribute", -1)))


## 原生 `Battle_Capture_Action_mPaint`：演出收尾后开 Box2 结果窗（`Menu_win_Box2_DrawOk`），
## 正文是 msg.fxt 12「抓捕成功」／11「抓捕失败」；按下 OK 收窗后才切 POSITION。
func _open_capture_result() -> void:
	_capture_result_pending = false
	phase = "capture_result"
	$CaptureBox.present(_assets.text_message(Msg.SOURCE,
		Msg.Id.CAPTURE_SUCCEEDED if _capture_caught else Msg.Id.CAPTURE_FAILED),
		Box2Prompt.Form.OK)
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
	for index: int in _fade.keys():
		if not targets.has(index):
			_fade.erase(index)
	for index: int in targets:
		_fade[index] = mini(int(_fade.get(index, 0)) + 1, FADE_STEPS)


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
		var faded := target + 1 if target in [0, 1, 3, 4] else -1
		if faded >= 0 and faded < _display_balls.size() and not _display_balls[faded].is_empty():
			targets.append(faded)
	return targets


func _fade_settled() -> bool:
	for index: int in _fade_targets():
		if int(_fade.get(index, 0)) < FADE_STEPS:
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


## 原生状态 28 DIE（`Battle_Die_init`）：有复活道具先出子状态 3 的「使用%s[%s]复活吗?」，
## 没有就出子状态 5 的「使用100元的情报使用费可以复活」；两页的「否／确定」都落到
## 子状态 2／6 的「返回主菜单吗?」。整屏先 `Battle_info_Capture()` 拍成模糊半透明底
## （`$Defeat` 是 WindowTransition，背景层由 `UiWindows` 的窗口栈统一挂），再在这个 Box2 窗口里逐页换文。
func _open_defeat() -> void:
	if phase == "defeat" or _closed:
		return
	phase = "defeat"
	_clear_buttons()
	$Defeat.show()
	if battle.kind in [Battle.Kind.QUICK, Battle.Kind.RANKED, Battle.Kind.FRIENDLY, Battle.Kind.REMATCH]:
		network_defeat_ready.emit()
		_show_defeat_page(DefeatPage.NETWORK)
	else:
		_show_defeat_page(DefeatPage.ITEM if _revive_available() else DefeatPage.FEE)
	$Defeat.open_window()
	_refresh_display()


## 换一页：窗口保持开着，只换正文形态（原生状态 28 的子状态切换就是在同一个窗口里换绘制入口）。
func _show_defeat_page(page: int) -> void:
	_defeat_page = page
	match page:
		DefeatPage.ITEM:
			$Defeat.present_select(_assets.text_message(Msg.SOURCE,
				Msg.Id.REVIVE_PROMPT) % ["", _revive_item_name()], 1)
		DefeatPage.FEE:
			$Defeat.present_message(_assets.text_message(Msg.SOURCE, Msg.Id.REVIVE_INFO_FEE))
		DefeatPage.REVIVED:
			$Defeat.present_message(_assets.text_message(Msg.SOURCE, Msg.Id.REVIVE_DONE))
		DefeatPage.RETURN:
			$Defeat.present_select(_assets.text_message(Msg.SOURCE, Msg.Id.RETURN_TO_MENU), 1)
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
		DefeatPage.ITEM:
			if accepted:
				_defeat_revive()
			else:
				_defeat_previous = DefeatPage.ITEM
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
		DefeatPage.FEE:
			# 原生子状态 7 是 `Game_Cash` 的现金购买（`JB_sysPurchase`，真实货币）。离线工程没有
			# 这条支付通道，与其余现金功能同口径：只提示，然后落到「返回主菜单吗?」。
			_set_note("情报使用费需要现金商店，离线工程无法支付；请用复活道具或返回主菜单。")
			_defeat_previous = DefeatPage.FEE
			_show_defeat_page(DefeatPage.RETURN)
		DefeatPage.REVIVED:
			_defeat_exit("resume")
		DefeatPage.NETWORK:
			_defeat_exit("title")


## 原生子状态 3 的「是」：扣 1 个复活道具（`Item_stdDels(7, 23, 1, 1)`）→ 全队
## `Battle_Die_Revival` 回满 → 子状态 4「全部复活了」；确定后 `SetNext(POSITION)` 继续战斗。
func _defeat_revive() -> void:
	if battle.result != "lost":
		return
	var item_id := Battle.revive_item_id()
	if not _consume_item.is_valid() or not _consume_item.call(item_id, 1):
		_set_note("复活道具数量不足或背包不可用。")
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
	if opened or phase != "defeat" or _closed:
		return
	$Defeat.hide()
	var after := _defeat_after_close
	_defeat_after_close = ""
	if after == "resume":
		_next()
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
	var rows: Array = Menu.native_inventory_rows(_progress, _presentation.catalog,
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
	_flee_after_close = "finish" if _flee_escaped else "position"
	$Flee.close_window()


func _flee_transition_finished(opened: bool) -> void:
	if opened or _closed or phase != "flee":
		return
	var after := _flee_after_close
	_flee_after_close = ""
	match after:
		"result":
			$Flee.present_message(_assets.text_message(Msg.SOURCE,
				Msg.Id.FLEE_SUCCEEDED if _flee_escaped else Msg.Id.FLEE_FAILED))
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
	$Actions.clear()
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
	if phase == "position":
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
## 同一回合里只增不减（取消目标选择会重播图标动画，但原生 CHARACTER 一回合只跑一次），
## 位置一直保持到行动结束，再由状态 25 POSITION 的入场帧直接写回编队槽（见 `_state_25`）。
func _run_counter() -> int:
	if phase == "command":
		var player: AnimationPlayer = $Actions/Commands/Art/AnimationPlayer
		if not player.current_animation.is_empty():
			_turn_steps = maxi(_turn_steps,
				mini(int(player.current_animation_position / STEP_SECONDS), 5))
	return _turn_steps


## 后移与指令图标共用场景动画的时钟；取消目标选择重播图标时不倒退。
func _visual_run_counter(steps: int) -> float:
	var player: AnimationPlayer = $Actions/Commands/Art/AnimationPlayer
	if steps >= 5 or player.current_animation.is_empty():
		return float(steps)
	var progress := player.current_animation_position / STEP_SECONDS - float(steps)
	return float(steps) + CosineMotion.weight(progress)


## 技能横幅的帧计数：原生是技能状态自己的 `run_counter`（`Battle_Skill_mPaint` 用
## `run_counter - 2` 折算横幅帧）。行动期间就是时间轴步号；动作比横幅表短的技能在状态 25
## POSITION 里接着数——原生的横幅 16 帧本来就都落在 SKILL 状态里，工程把收带段接到 POSITION
## 的逐帧刷新上，否则技能动作一收尾横幅就整条消失、看不到收起。
func _banner_step() -> int:
	if phase == "action":
		return _action.current_step
	if phase == "position":
		return _action.current_step + _action.return_frame
	return -1


func _refresh_display() -> void:
	$Flee.visible = phase == "flee"
	# 行动期间 `battle.actor` 已经指向下一个行动者，站位要按本回合记下的行动者算。
	var seat_actor := _acting_actor if phase in ["action", "result", "capture_result"] else \
		(int(battle.actor) if battle != null else -1)
	$Field.set_focus(_camera_focus(seat_actor))
	_refresh_fade()
	$Field.present(_display_balls, _action.poses, _action.auxiliary, _acting_actor,
		"command" if phase == "command_exit" else "target" if phase == "target_exit" else phase,
		seat_actor, target,
		_target_candidates() if phase == "target" else [], _action.popups,
		_visual_run_counter(_run_counter()) if phase == "command" else float(_run_counter()),
		_action.recoil, _fade, _action.shifts if phase == "position" else {}, _action_target,
		_action.graves, _action.effect, _action.flashes, _banner_step())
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
		$TouchControls.present($SysMenu.touch_style() if phase == "sys" else
			TouchStyle.SELECT if phase in ["target", "flee", "encounter", "items"] else
			TouchStyle.INFO if phase == "info" else
			TouchStyle.COMMAND, $TouchControls.held_key)
		# 原生 `EFC_mainTouchDRAW:138-162`：自动战斗开着时 AUTO 键按 `GRP_MODE_BRIGHT` 画，亮度
		# 取样成 64／0／64／128，即在 0 与 128 之间来回。那四档是按帧号取样的量化痕迹，按钮自己
		# 逐帧算这圈呼吸（`touch_button._apply_pulse`，0.4 秒一轮），这里只切状态。
		$TouchExtras/Auto.set_bright(auto_mode)
