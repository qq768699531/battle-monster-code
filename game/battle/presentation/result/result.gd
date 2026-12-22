extends Control
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")

@onready var window: Control = $Window
@onready var _body: Control = $Body
@onready var _rows: Array[Control] = [$Body/Row0, $Body/Row1, $Body/Row2, $Body/Row3]
@onready var _item_rows: Array[Control] = [$Body/Item0, $Body/Item1, $Body/Item2]
## 原生状态 26「战斗结果」（`Battle_Win_*`）：228×240 窗口、四行经验条、金币条与掉落列表。
##
## 窗口尺寸的原生出处是 `Battle_Win_Draw:49` 的
## `Menu_win_Box4_DrawWindow(&out, &outa, 228, 240, &n4, 1, 16)`：正文 228×240、两侧白边 1、
## 头部白条 16——`result.tscn` 根节点上的 `window.window_size`／`window.side_width`／`window.header_height` 就是这三个值，
## 居中矩形由 `Layout.box4_window_frame` 算（x = (400 − 228) / 2 = 86、y = (240 − 240) / 2 = 0）。
##
## 依据：`Battle_Win_init`（`Battle_Win_SetResult` 一次算完 → 载入
## `common/ui_window.fbm` → 开窗计数置 1）、`Battle_Win_mRun`（子状态 0 等开窗动画，
## 子状态 1 展示经验与金币、升级的行走 5 帧高亮，子状态 2 展示掉落并等确认）、
## `Battle_Win_Draw`／`Battle_Win_DrawGage`（坐标与配色）、
## `Battle_Win_mKeyPressed`（子状态 1 确认 = 快进，子状态 2 确认 = 离开）。
## 数值全部来自 `BattleSettlement`（`Param_expSET`／`Ball_stdEXP` 的同一套阈值）。

signal finished
## 结算窗口完成显示时通知宿主，与数字展示的推进无关。
signal display_finished
signal effect_requested(resource_id: int)

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const Layout = preload("res://game/prime/ui/layout/layout.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const MonsterIconAnchor = preload("res://game/monsters/monster_icon_anchor/monster_icon_anchor.gd")
const MonsterAttribute = preload("res://game/monsters/monster_attribute/monster_attribute.gd")
const RewardProgress = preload("res://game/rewards/reward_progress/reward_progress.gd")

## Battle_Win_mRun：每个升级的角色播放资源 128。
const LEVEL_UP_SOUND := 128
## `Battle_Win_DrawGage` 的条长 = 150 − 38。
const GAGE_WIDTH := 112
const ITEM_ROWS := 3
## 原生主角行是 kind 11（`Battle_Hero_resBUFF`），载入的是**战斗**主角 `hero/h_b_01`
## （`Battle_Hero_resLOAD`），不是野外行走的 `hero/h_f_01`。
const HERO_IDENTITY := "hero/h_b_01"
## 原生 `Object_drawBASIC(rectangle_outa.x + 18, rectangle_outa.y + 67, …, 11, …)`：
## 减去格子左上角（窗口 x + 12、y + 26）后相对剪裁框的锚点 = (6, 41)。
const HERO_ICON_OFFSET := Vector2(6, 41)
const HIGHLIGHT := Color("#fccf45")

var settlement: RefCounted
var scroll := 0
var stage := "closed":
	set(value):
		stage = value
		if is_node_ready():
			_sync_confirm()

var _presentation: RefCounted
var _progress: Dictionary = {}
@onready var progress_player: AnimationPlayer = $ProgressPlayer
var _sampled_frame := 0
## 场景进度同时驱动结算步骤、条形插值和升级高亮，不累计另一份时间。
var progress_frame := 0.0:
	set(value):
		progress_frame = value
		if not is_node_ready():
			return
		while _sampled_frame < floori(value) and stage in ["gain", "items"]:
			_sampled_frame += 1
			if stage == "gain":
				_settlement_step(false)
			else:
				_decay_flash()


func _ready() -> void:
	window.set_content(_body)
	var footer: Array[Node] = [
		%Confirm,
	]
	window.set_body_children(_body, footer)
	_sync_confirm()
	for row: Control in _item_rows:
		row.get_node("Icon").set_anchors_preset(Control.PRESET_TOP_LEFT)
	%Confirm.pressed.connect(_on_confirm_pressed)


## EFC_mainTouchSTYLE：任务和战斗结算只有子状态 1、2 带 0x800（OK），均不带 BACK。
func _sync_confirm() -> void:
	var enabled := stage in ["gain", "items"]
	window.set_footer_visible(WindowTransition.FooterSlot.LEFT, enabled)
	%Confirm.visible = enabled


func reset() -> void:
	stage = "closed"
	progress_player.stop()
	window.stop_transition()
	hide()


## `Battle_Win_init`：传入算好的结算与窗口标题（`JC_fxt2Return(13)` 战斗、`(14)` 野外事件）。
func open(model: RefCounted, presentation: RefCounted, progress: Dictionary,
		title_id: int = 13) -> bool:
	if model == null or presentation == null or model.rows.is_empty():
		return false
	settlement = model
	_presentation = presentation
	_progress = progress
	scroll = 0
	progress_player.stop()
	_sampled_frame = 0
	window.set_title( presentation.message(title_id))
	if not window.configure_footer(presentation.assets, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK):
		push_error("Battle result footer sprites are unavailable.")
		return false
	show()
	_render()
	stage = "opening"
	window.open_window()
	return true


func _transition_finished(opened: bool) -> void:
	if not opened or stage != "opening":
		return
	stage = "gain"
	display_finished.emit()
	progress_player.play(&"gain")
	progress_player.advance(0.0)
	_render()


## 场景的 20 帧结算与 5 帧高亮收尾独占时钟；这里只投影已采样的进度。
func _process(_delta: float) -> void:
	if stage not in ["gain", "items"] or settlement == null:
		return
	if stage == "gain":
		_render_gain()
	_render_flash()


func _decay_flash() -> void:
	var changed := false
	for row: Dictionary in settlement.rows:
		if int(row.flash) > 0:
			row.flash = int(row.flash) - 1
			changed = true
	if changed:
		_render()


func _settlement_step(fast: bool) -> void:
	var response: Dictionary = settlement.step(fast)
	for _index: int in response.level_ups:
		effect_requested.emit(LEVEL_UP_SOUND)
	for row: Dictionary in settlement.rows:
		if int(row.flash) > 0:
			row.flash = int(row.flash) - 1
	_render()
	if bool(response.done):
		stage = "items"


## 原生 `Battle_Win_mPaint` 在窗口左下角放的 OK 页脚只是提示，触摸区在 `EFC_mainTouchSET`
## 里注册的 key −5；这里给同一块矩形加一个透明按钮，点它就等于按确认。
func _on_confirm_pressed() -> void:
	handle_key("Enter")


## 原生 `Battle_Win_mKeyPressed`：子状态 1 的确认把剩余量一次发完，子状态 2 的确认离开战斗。
func handle_key(key: String) -> void:
	if stage in ["closed", "opening"]:
		return
	var confirm := key in ["Enter", "Space"]
	if confirm:
		if stage == "gain":
			for row: Dictionary in settlement.rows:
				row.flash = 0
			_settlement_step(true)
		else:
			stage = "closed"
			progress_player.stop()
			finished.emit()
	elif key in ["ArrowUp", "ArrowDown"]:
		# 原生 `Battle_Win_mKeyPressed` 子状态 2：-1（上）`--scroll`、-2（下）`++scroll`。
		var step := -1
		if key == "ArrowDown":
			step = 1
		_scroll_by(step)


## 掉落列表滚动：三行可视，共 `items − 3` 个滚动位，上下都夹在两端。
func _scroll_by(step: int) -> void:
	if settlement == null or settlement.items.size() <= ITEM_ROWS:
		return
	scroll = clampi(scroll + step, 0, settlement.items.size() - ITEM_ROWS)
	_render()


func _render() -> void:
	for index in _rows.size():
		var row: Control = _rows[index]
		var shown: bool = index < settlement.rows.size()
		row.visible = shown
		if not shown:
			continue
		var data: Dictionary = settlement.rows[index]
		_set_name(row.get_node("Name"), data)
		row.get_node("Gage/Level").present(str(int(data.level)))
		_place_icon(row.get_node("Clip/Monster"), data)
	_render_gain()
	_render_flash()
	_render_items()


## 只预览下一次结算的增长，不修改经验、等级或金币；升级与快进仍由结算帧处理。
func _render_gain() -> void:
	var fraction := 0.0
	if stage == "gain":
		fraction = fposmod(progress_frame, 1.0)
	for index in mini(_rows.size(), settlement.rows.size()):
		var data: Dictionary = settlement.rows[index]
		var ratio := _experience_ratio(data, settlement.gain_frames, fraction)
		_rows[index].get_node("Gage/Percent").present("%d%%" % int(ratio * 100.0))
		for name: String in ["FillTop", "FillBottom"]:
			var fill: ColorRect = _rows[index].get_node("Gage/" + name)
			fill.offset_right = 13.0 + GAGE_WIDTH * ratio
	var money: int = settlement.shown_money()
	if stage == "gain":
		money += int(_gain_increment(settlement.money_left, settlement.gain_frames) * fraction)
	%MoneyNumber.present(CurrencyAmount.grouped(money))


func _render_flash() -> void:
	var fraction := 0.0
	if stage in ["gain", "items"]:
		fraction = fposmod(progress_frame, 1.0)
	for index in mini(_rows.size(), settlement.rows.size()):
		var remaining := int(settlement.rows[index].flash)
		var flash: ColorRect = _rows[index].get_node("Flash")
		flash.visible = remaining > 0
		if flash.visible:
			flash.color.a = minf(1.0, maxf(0.0, remaining - fraction) * 50.0 / 255.0)


static func _experience_ratio(row: Dictionary, elapsed_frames: int, fraction: float) -> float:
	var experience := float(row.experience)
	if int(row.level) < MonsterAttribute.LEVEL_MAX:
		experience += _gain_increment(int(row.experience_left), elapsed_frames) * fraction
	return clampf(experience / float(maxi(1, int(row.threshold))), 0.0, 1.0)


static func _gain_increment(left: int, elapsed_frames: int) -> int:
	var remaining_frames := maxi(1, RewardProgress.GAIN_FRAMES - elapsed_frames)
	return mini(ceili(float(left) / remaining_frames), left)


func _render_items() -> void:
	for index in ITEM_ROWS:
		var row: Control = _item_rows[index]
		var position := scroll + index
		var shown: bool = position < settlement.items.size()
		row.visible = shown
		if not shown:
			continue
		var item: Dictionary = settlement.items[position]
		var record: ItemDefinition = _presentation.catalog.item(int(item.id))
		# 原生 `JC_fbmDrawSPRITE(rect.x + 17, y, …, frame, 0, 0)` 把该帧的 (xOffset, yOffset)
		# 摆到 (rect.x + 17, y)：`common/ui_item.fbm` 的每一帧 xOffset/yOffset 都正好是
		# (宽÷2, 高÷2)，所以图标是以这个点为中心的 1:1 原尺寸绘制，不是左上角对齐。
		var icon: Control = row.get_node("Icon")
		var icon_record := {}
		if record != null:
			icon_record = {"icon": record.icon}
		icon.texture = _presentation.item_texture(icon_record)
		var icon_size := Vector2.ZERO
		if icon.texture != null:
			icon_size = icon.texture.get_size()
		icon.size = icon_size
		icon.position = -(icon_size * 0.5).floor()
		icon.visible = icon.texture != null
		_set_item_name(row.get_node("Name"), record, int(item.count))
	var scrollbar: Control = %Scrollbar
	# 原生 `Menu_Item_DrawScroll(x, y, 52, index, count - 2)`：三行可视、共 count−2 个滚动位。
	var slots := maxi(1, settlement.items.size() - ITEM_ROWS)
	scrollbar.call("set_page", scroll, slots + 1)


## `Battle_Win_Draw` 的行文本：主角是 `#PFF5#C0公会称号 #C6角色名`，
## 队员是 `Ball_stdNickText` 前缀 + 物种名；`feel_state_code == 3`（变异）描黄。
func _set_name(label: Control, data: Dictionary) -> void:
	var parts: Array = []
	if data.kind == "hero":
		var parameter: Dictionary = _progress.get("parameter", {})
		var identity: Variant = parameter.get("identity")
		parts.append([_presentation.message(MenuModel.guild_title_record(_progress)) + " ",
			HIGHLIGHT])
		if identity is int:
			parts.append([_presentation.assets.text_message("npc", int(identity)), Color.WHITE])
	else:
		var combat_species := int(data.species)
		var color := Color.WHITE
		if bool(data.get("awakened", false)):
			color = HIGHLIGHT
		var nickname := int(data.nickname)
		if nickname > 0:
			parts.append([_presentation.message(471 + nickname) + " ", color])
		var definition: MonsterDefinition = _presentation.catalog.monster(combat_species)
		var species_name := "怪物 %d" % combat_species
		if definition != null:
			species_name = definition.name_text(_presentation.assets)
		parts.append([species_name, color])
		if definition == null:
			parts.append(["（原物种记录缺失）", Color("#ff2020")])
	_apply(label, parts)


## 原生 `%s%s#C6 X %d`：品级只决定颜色（`Item_stdGradeINDEX` 返回的是颜色码）。
func _set_item_name(label: Control, record: ItemDefinition, count: int) -> void:
	if record == null:
		label.text = "原道具缺失 X %d" % count
		return
	var item := {"name_record": record.name_record, "grade_index": record.grade_index}
	var color: Variant = _presentation.item_color(item)
	if not color is Color:
		color = Color.WHITE
	_apply(label, [[_presentation.item_name(item), color], [" X %d" % count, Color.WHITE]])


func _apply(label: Control, parts: Array) -> void:
	var plain := ""
	var markup := ""
	for part: Array in parts:
		var text := str(part[0])
		if text.is_empty():
			continue
		plain += text
		var color: Color = part[1]
		markup += "[color=#%s]%s[/color]" % [color.to_html(false), text]
	var font: Font = label.theme.default_font
	var size: int = label.theme.default_font_size
	var layout: Dictionary = TextLayout.layout(markup, font, size)
	if layout.get("error", "").is_empty():
		label.set_line(layout.lines[0])
		return
	label.text = plain


## 原生图标是 1:1 裁切的战斗精灵（`Object_drawBASIC` 传 kind 12 + 物种记录的
## `kind_specific_value_bits` 锚点），不是立绘：22×22 的剪裁框里只露出头部。
## 该锚点由 `MonsterDefinition.prime_portrait_position` 以 `x * 100 + y` 导出；未登记的物种
## （0）沿用最常见的 `(12, 31)`，等导出工具补齐后自动生效。
##
## 朝向：`Battle_Win_Draw` 传的 direction 是 2，`Object_drawSPRITE` 对 kind 11／12 取
## `v14 = (direction_code == 1)`，所以这里是 0——图层 x 取反、贴图走镜像档
## （`Object_drawBUFFER0` 的 `v33[0] = -1` 与 `JC_imgGetMIRROR(v32[0])`）。导出场景本身
## 就是这一档（`convert_ani.py` 用 direction 0），所以 `present(..., 0)` 不加额外翻转，
## 锚点也按原生原值直接摆在剪裁框里。
func _place_icon(icon: Node2D, data: Dictionary) -> void:
	var identity := HERO_IDENTITY
	var anchor := HERO_ICON_OFFSET
	if data.kind == "member":
		identity = MonsterAnimation.battle_identity_for(int(data.species), bool(data.get("awakened", false)))
		var species: MonsterDefinition = _presentation.catalog.monster(
			int(data.species))
		anchor = MonsterIconAnchor.of(species)
	icon.position = anchor
	icon.visible = icon.present(identity, 0, 0, true)
