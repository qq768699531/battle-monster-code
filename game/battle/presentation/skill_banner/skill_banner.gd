extends Control
## 技能横幅：原生 `Battle_Skill_mPaint` 的移植。
##
## 技能态（`Battle_Skill_*`）期间，原生先 `Battle_mapDraw(0)` 画底图与战斗对象，再叠一条
## 半透明黑带（`JC_grpSetRESERVE` 存剪裁 → `JC_grpSetMODE(GRP_MODE_ALPHA, 128)` →
## `JC_grpSetRGB(0)` → `JC_grpFillRECT`），在黑带上写技能名（白字，左右各一个 8×8 装饰），
## 最后把施术者的精灵 `Object_drawBASIC` 画在黑带右侧（敌方镜像到左侧）。普攻
## （`Battle_Attack_mPaint`）没有这一段，所以横幅只在技能行动里出现。
##
## 原生按离散表取高度／文字／立绘位置，并没有缓动函数。场景 `show` 将其节奏连续化：
## 黑带 2→48→38 快速展开后回弹，退出先撑到 48 再加速收成 2；文字减速入场、延后加速退出；
## 立绘进入偏移 51 后回弹至 53，退出先外挪至 63 再加速撤走（含原生基准偏移 48）。
## 立绘撤走在原生第 15 帧（0.75 秒）到达偏移 -52，早于横幅第 16 帧隐藏，不能拖到收带结束。
## 保留原生 50 ms 帧距对应的停留（0.25..0.60 秒）与结束（0.80 秒）；缓动曲线为连续化选择，
## 并非原版函数。内容中心的竖直轨道与裁剪边界同相，保证原生中心行 63 不漂移。
## 文字、装饰和立绘共用 Clip，只动画裁剪边界；所有内容始终原尺寸，不随黑带高度缩放。
## AnimationPlayer 是横幅唯一时钟；行动步号仅识别新行动，不参与几何求值或逐帧 seek。
## 镜像只作用在运动载体，内容节点反向抵消，文字与 ANI 自身朝向不被额外翻转。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")

## 两侧 8×8 装饰到技能名边缘的距离（`x ∓ (文字宽 / 2 + 10)`）。
const DECORATION_GAP := 10

## 横幅立绘的原生 `animation_id`：`Object_drawBASIC(x, y, 朝向, 对象类型, 资源 id, 107, 0, 0)`。
## 战斗怪物（对象类型 12）的动作号由 `Battle_Monster_procAction` 折算，`107` 走它的 default
## 分支 ⇒ `Object_procACTION` 返回 `animation_id % 100` = **7**，即该单位自己那份 ANI 的
## 动作 7、第 0 帧。`Object_procFRONT` 只在「动作数 <= 7」时才放弃取帧，所以 107 不是无效值。
const PORTRAIT_ANIMATION_ID := 107

const SHOW_CLIP := &"show"

var _portrait_key := ""
var _last_step := -1

@onready var portrait: Node2D = $Clip/Center/PortraitSide/Motion/Facing/Portrait
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var band: ColorRect = $Band
@onready var clip: Control = $Clip
@onready var content_center: Node2D = $Clip/Center
@onready var text_side: Node2D = $Clip/Center/TextSide
@onready var text_content: Node2D = $Clip/Center/TextSide/Motion/Content
@onready var label: Control = $Clip/Center/TextSide/Motion/Content/Name
@onready var decoration_left: TextureRect = $Clip/Center/TextSide/Motion/Content/DecoLeft
@onready var decoration_right: TextureRect = $Clip/Center/TextSide/Motion/Content/DecoRight
@onready var portrait_side: Node2D = $Clip/Center/PortraitSide
@onready var portrait_facing: Node2D = $Clip/Center/PortraitSide/Motion/Facing


func _ready() -> void:
	clear()


## 离开本次行动时取消演出；自然播完只隐藏，避免技能后续步骤重新触发横幅。
func clear() -> void:
	animation_player.stop()
	_last_step = -1
	visible = false


func _animation_finished(animation: StringName) -> void:
	if animation == SHOW_CLIP:
		visible = false


## 技能步上显示横幅：`ball` 是施术者，`step` 是本次行动的时间轴步号（一步 = 原生一帧），
## `skill_name` 是该物种当前技能的第一行文本（`Ball_datBasic` 的 `detail_text`，
## 原生用 `JC_fntCHANGE(47 -> 10)` 把 `/` 换成换行后用 `JC_fntGetPage(…, 0, 1, 1)` 只取第一行）。
func show_skill(ball: Dictionary, step: int, skill_name: String) -> bool:
	if _last_step < 0 or step < _last_step:
		_bind_skill(ball, skill_name)
		visible = true
		animation_player.stop()
		animation_player.play(SHOW_CLIP)
		animation_player.advance(0.0)
	_last_step = step
	return visible


func _bind_skill(ball: Dictionary, skill_name: String) -> void:
	# 原生 `v13 = *(obj + 52) == 2 ? -1 : 1` 与 `x = (立绘偏移 + 48) * v13 + 视口宽 / 2`：
	# 我方画在右半边、敌方镜像到左半边。本工程的 `ball.direction` 是 1（我方）/ 0（敌方）
	# （`battle_view._next()`），所以「非我方 ⇒ -1」与原生「`== 2` ⇒ -1」等价；文字与装饰
	# 用同一个系数，所以两半边的整条横幅是镜像的。
	var mirror := 1
	if int(ball.get("direction", BattleSide.Code.ENEMY)) != BattleSide.Code.PLAYER:
		mirror = -1
	content_center.position.x = size.x / 2.0
	for side: Node2D in [text_side, text_content, portrait_side, portrait_facing]:
		side.scale.x = mirror
	var width := _name_width(skill_name)
	label.text = skill_name
	label.size = Vector2(width, label.size.y)
	label.position = -label.size / 2.0
	var gap := width / 2.0 + DECORATION_GAP
	_place_decoration(decoration_left, Vector2(-gap, 0))
	_place_decoration(decoration_right, Vector2(gap, 0))
	_present_portrait(ball)


## 8×8 装饰按 `GRP_IMAGE_ANCHOR_MIDDLE_CENTER` 摆：`JC_grpGetANCHOR(…, 8, 8, MIDDLE_CENTER)` 把
## 矩形左上角放在中心减半个 8×8。
func _place_decoration(node: TextureRect, center: Vector2) -> void:
	node.position = center - node.size / 2.0


## 原生的立绘是 `Object_drawBASIC(x, y, 朝向, 对象类型, 资源 id, 107, 0, 0)`：`107` 是
## `Object_objANI` 的 animation_id，经 `Battle_Monster_procAction` 的 default 分支
## （`107 % 100`）落到该 ANI 的**动作 7、第 0 帧**——动作 7 没有语义证据，保持纯数字。
func _present_portrait(ball: Dictionary) -> void:
	var identity := MonsterAnimation.battle_identity_for(int(ball.species), Battle.is_awakened(ball))
	var direction := int(ball.get("direction", BattleSide.Code.ENEMY))
	var action := AniAction.action_of(PORTRAIT_ANIMATION_ID)
	var key := "%s/%d/%d" % [identity, action, direction]
	if key != _portrait_key:
		_portrait_key = ""
		if not portrait.present(identity, action, direction, false):
			portrait.visible = false
			push_error(portrait.last_error)
			return
		_portrait_key = key
		portrait.visible = true
		portrait.set_running(false)
		portrait.seek_frame(0)


## 原生 `JC_fntGetWIDTH(&text_slot_)`：`JC_fntGetSPACE` 遇到第一个换行就把宽度截住，
## 而技能文本在 `JC_fntCHANGE` 之后第一行就是技能名，所以这里只量第一行。
func _name_width(text: String) -> float:
	var layout := TextLayout.layout(text, UI_THEME.default_font, UI_THEME.default_font_size)
	if not layout.error.is_empty():
		push_error(layout.error)
		return 0.0
	return float(layout.lines[0].width)
