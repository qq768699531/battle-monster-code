@tool
extends "res://game/field/monsters/monster_work_window/monster_work_window.gd"

## 原生 `GAME_STATE_MONSTER_MIX`（22，精灵管理所游标 0 的 −5 进入）：
## `Game_Monster_Mix_init` 清四个选中槽 → `Game_Monster_SetList(0)`（**排除**出战三只）
## → `Mix_SetJewel` → 相位 1；`Game_Monster_Mix_mPaint` → `_Draw`；
## `_mKeyPressed` 的六个子状态；`_Proc` 结算；`_mRun` 相位 −4 →
## `GameCanvas_SetNext(GAME_STATE_MONSTER_LIST, 0)`（关窗回精灵管理所，游标停在「精灵合成」）。
##
## 窗口 `Menu_win_Box4_DrawWindow(228, 240, …, side 1, header 16)` ⇒ 400×240 下矩形 (86, 0, 228, 240)，
## 所以 `_Draw` 的基准是 `v51 = 86 + 4 = 90`、`v4 = 0 + 20 = 20`、`x = 228 − 8 = 220`：
## - 标题 `msg 111` @ (200, 11)；副标题 `msg 114` @ (200, 27)，除子状态 1 之外都画；
## - 精灵表 `Game_Monster_DrawList` @ (94, 43)，6 列 × 1 行；格子 30×30 @ (98 + 32c, 46)；
## - 资料条 `Game_Monster_DrawInfo1` @ (94, 92) 212×29；
## - 两只立绘 `Game_Monster_Mix_DrawMonster` @ (130, 204)／(270, 204)；中间合成机用
##   `obj/ui_eff` 第 0 帧 88×88（原生 `Object_drawBASIC` kind 22），已选合成石图标 @ (185, 157)；
## - 确认框（子状态 1）面板 (94, 22) 212×99，两个 112×18 按钮 @ (144, 33)／(144, 66)，分隔线
##   (97, 93) 206×1，`msg 115` + 概率 @ (106, 102)（右对齐到 x = 171）、`msg 116` + 200 @ (203, 102)；
## - 合成石表（子状态 2）面板 (94, 43) 212×78，6 格 @ (97 + 32c, 46)，分隔线 (97, 78)；
## - 子状态 3／4／5 复用精灵表 + `Game_Monster_DrawInfo2`（22 号页是 `msg 105`／`107`／`109`），
##   结果精灵 @ (200, 204)、爆点 `obj/b_effect` @ (164, 212)，名字与两条数值在 (246, 141)／(212, 181)／(212, 195)。
##
## 合成动画（子状态 3）：原生按 paint 帧把相位 `transition_parameter_bits + 7` 逐帧 +1，
## `v12 = min(59, 相位²)` 把两只向中间推并淡出，相位 > 24 时调 `_Proc`。移植侧用 0.05 秒一帧的
## `RunPlayer`「run」轨道复刻（与强化页同一做法），脚本只切状态、不自己计时。
##
## 关窗（`Game_Monster_Mix_mRun` 相位 −4）回 `GAME_STATE_MONSTER_LIST`(21) 且 transition 0
## （关窗回精灵管理所，游标停在「精灵合成」那一行）。

signal completed

const SlotFilled = preload("res://engine/ui/window_frame/slot_filled.tres")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")

## `GameData.current_state_index_bits + 1`（原生 `current_state_index_bits[1]`）的六个子状态。
enum Phase {
	MONSTER = 0,   ## 精灵表，−5／48 选两只
	CONFIRM = 1,   ## 两个按钮：0 选合成石、1 合成
	STONE = 2,     ## 合成石表
	RUNNING = 3,   ## 合成中（`transition_parameter_bits + 7` 逐帧 +1，> 24 结算）
	FAILED = 4,    ## `_Proc` 返回 0（品级降一级）
	SUCCEEDED = 5, ## `_Proc` 返回 1（品级升一级）
}

## `transition_parameter_bits + 6`：确认框的游标。
enum Choice { STONE = 0, RUN = 1 }
## `_Draw` 第 644–645 行：`++transition+7`，`> 24` 才调 `_Proc`——25 帧 × 0.05 秒的步长写在
## Scene 的「run」动画里（同强化页），脚本只切状态、不自己计时。
## `_DrawMonster` 的朝向参数：主位传 2、副位传 1（`Object_drawSPRITE` 只把 1 当镜像档）。
const PRIMARY_DIRECTION := 2
const SECONDARY_DIRECTION := 1

var sub_state := Phase.MONSTER
var choice := Choice.STONE
## `ItemData.mix_primary_monster`／`mix_secondary_monster`：存档 `monsters` 数组的下标，−1 表示空。
var primary_index := -1
var secondary_index := -1
## `ItemData.selected_enchant_item_0` 的定义号（4／5），−1 表示没选。
var stone_index := -1

## `Menu_winDrawIcon4` 六段品级条的宽度（COMMON…GOD）。
const GRADE_STRIP_WIDTHS := [53, 69, 37, 56, 53, 29]

var _outcome_record: Dictionary = {}
var _check_marker: Texture2D
## 主动取消掉全部选中后，底部不再把光标精灵当成“已选预览”继续画。
var _preview_suppressed := false
var _primary_home := 0.0
var _secondary_home := 0.0
var _result_anim_started := false
var _effect_finished := false

@onready var stone_cell: ItemCell = $Body/StoneCell
@onready var _mix_button: Button = $Body/MixButton


func _footer_controls() -> Array[Node]:
	return [result_footer, _mix_button]


func _ready() -> void:
	if Engine.is_editor_hint():
		# 编辑器里直接展开正文，方便看预览/改坐标；运行时仍由 present()/open_window() 控制。
		$Body.show()
		return
	super()
	# 运行时等 `present()` 再显示，避免进页前闪一帧。
	hide()
	%Portraits/Effect.animation_finished.connect(_on_effect_finished)
	$RunPlayer.animation_finished.connect(_run_finished)
	%Confirm/Option0.pressed.connect(_choose.bind(Choice.STONE))
	%Confirm/Option1.pressed.connect(_choose.bind(Choice.RUN))
	%MixButton.pressed.connect(_press_mix)
	%Items/Grid.focused.connect(_on_item_focused)
	%Items/Grid.activated.connect(_select_stone)
	_primary_home = %Portraits/Primary.position.x
	_secondary_home = %Portraits/Secondary.position.x


func present(story: Object, assets: Node) -> void:
	_story = story
	_assets = assets
	if not _configure_result_footer(assets, Footer.Glyph.MIX):
		return
	sub_state = Phase.MONSTER
	cursor = 0
	item_cursor = 0
	choice = Choice.STONE
	primary_index = -1
	secondary_index = -1
	stone_index = -1
	_preview_suppressed = false
	_result_anim_started = false
	_effect_finished = false
	_outcome_record = {}
	_closing = false
	set_title(_text(Msg.Id.MONSTER_MIX_TITLE))
	%Subtitle.text = _text(Msg.Id.MONSTER_MIX_SUBTITLE)
	%Confirm/PercentLabel.text = _text(Msg.Id.MONSTER_MIX_PERCENT)
	%Confirm/FeeLabel.text = _text(Msg.Id.MONSTER_MIX_FEE)
	%Confirm/Percent.configure(assets)
	# 原生只把标签文字设成淡黄；成功率/费用数字仍用白色。
	var pale := Color("#FFFFAA")
	for node: Control in [%Confirm/PercentLabel, %Confirm/FeeLabel]:
		node.modulate = pale
	%ListCount.configure(assets)
	_rebuild_monsters()
	_rebuild_items()
	_refresh()
	show()
	open_window()


func handle_key(key: String) -> bool:
	if _closing or is_transitioning():
		return true
	match sub_state:
		Phase.MONSTER:
			return _key_monster(key)
		Phase.CONFIRM:
			return _key_confirm(key)
		Phase.STONE:
			return _key_stone(key)
		Phase.RUNNING:
			return true
		_:
			# 子状态 4／5：`-16`／`-5` 都只回子状态 0。
			if key == "Enter" or key == "Space" or key == "Escape" or key == "Backspace":
				_stop_result_animation()
				_stop_screen_shake()
				sub_state = Phase.MONSTER
				cursor = 0
				_result_anim_started = false
				_effect_finished = false
				%Portraits/Effect.clear()
				%Portraits/Effect.hide()
				_refresh()
				return true
			return false


## 子状态 0：−1 上、−2 下（×6）、−3 左、−4 右、−5／48 选精灵、−16 关页。
func _key_monster(key: String) -> bool:
	match key:
		"ArrowUp":
			return _move_cursor(-MONSTER_COLUMNS)
		"ArrowDown":
			return _move_cursor(MONSTER_COLUMNS)
		"ArrowLeft":
			return _move_cursor(-1)
		"ArrowRight":
			return _move_cursor(1)
		"Enter":
			_press_ok()
			return true
		"Space":
			# 原生 48（触控 OK）只在两只都选好后进子状态 1；键盘 −5 永远只选。
			if primary_index >= 0 and secondary_index >= 0:
				_press_mix()
			else:
				_press_ok()
			return true
		"Escape", "Backspace":
			close()
			return true
		_:
			return false


## 子状态 1：−1／−2 在两项间循环，−5 按游标走「选合成石」／「合成」，−16 回子状态 0。
func _key_confirm(key: String) -> bool:
	match key:
		"ArrowUp", "ArrowDown":
			choice = (choice + 1) % CHOICE_COUNT
			_refresh()
			return true
		"Enter", "Space":
			_confirm()
			return true
		"Escape", "Backspace":
			sub_state = Phase.MONSTER
			stone_index = -1
			_refresh()
			return true
		_:
			return false


## 子状态 2：−1／−2 换页（×6）、−3／−4 单格、−5 选中／取消、−16 回子状态 1。
func _key_stone(key: String) -> bool:
	return _handle_material_key(key, Callable(self, "_toggle_stone"),
		Callable(self, "_return_to_confirm"))


func _return_to_confirm() -> void:
	sub_state = Phase.CONFIRM


## 精灵表按 6 列分页；右例滚动条用同一页号。

## 子状态 0 的 −5：品级 5 弹 `msg 117`；按已选主位再按一次是「主位 ← 副位、副位清空」；
## 主位为空时置主位（带装备弹 `msg 118`）；否则置副位。
## 原生把 −5（键盘 OK）与 48（触控 OK）分成两条，48 只在两只都选好后才进确认框；
## 移植侧把两者都映射到 `Enter`：先走 −5，两只齐了再走 48（与强化页合并两键的做法一致）。
func _press_ok() -> void:
	if cursor >= _monsters.size():
		return
	var entry: Dictionary = _monsters[cursor]
	var species: MonsterDefinition = _catalog().monster(int(entry["species"]))
	if species == null:
		return
	var index := int(entry["index"])
	# 任选/任意取消，最多两只：取消主位时把副位提升为主位，另一只保留。
	if index == primary_index:
		primary_index = secondary_index
		secondary_index = -1
		_preview_suppressed = primary_index < 0
	elif index == secondary_index:
		secondary_index = -1
	elif primary_index < 0:
		primary_index = index
		_preview_suppressed = false
		if _has_equipment(entry):
			MessageStack.say_record(Msg.Id.MONSTER_MIX_EQUIPMENT)
	elif secondary_index < 0:
		secondary_index = index
		_preview_suppressed = false
	_refresh()


## 原生 48：两只都选好才把子状态推到 1（合成石／合成两个按钮）。
func _press_mix() -> void:
	if _closing or is_transitioning() or sub_state != Phase.MONSTER:
		return
	if primary_index < 0 or secondary_index < 0:
		return
	sub_state = Phase.CONFIRM
	choice = Choice.STONE
	_refresh()


## 子状态 1 的 −5：选项 0 → 合成石表；选项 1 先查钱（`> 199`）再进合成。
func _confirm() -> void:
	if choice == Choice.STONE:
		sub_state = Phase.STONE
		item_cursor = 0
		_rebuild_items()
		_refresh()
		return
	if _money() <= MonsterMix.FEE_MINIMUM_MONEY:
		MessageStack.say_record(Msg.Id.SHOP_NOT_ENOUGH_MONEY)
		return
	sub_state = Phase.RUNNING
	_refresh()
	$RunPlayer.play("run")


## 子状态 2 的 −5：选中／取消合成石；该格没有道具时回确认框（原生递归 −16）。
func _toggle_stone() -> void:
	if item_cursor >= _items.size():
		sub_state = Phase.CONFIRM
		_refresh()
		return
	var index := ItemKind.index_of(_items[item_cursor])
	if stone_index == index:
		stone_index = MonsterMixTable.NO_STONE
	else:
		stone_index = index
	_refresh()


func _run_finished(animation: StringName) -> void:
	if animation != &"run" or sub_state != Phase.RUNNING:
		return
	_resolve()


## `Game_Monster_Mix_Proc`：掷骰加成 → 扣合成石 → 成功率判定 → 品级 ±1 →
## 属性组之和 → 候选判定树 → 删两只、扣 200、按 `Ball_stdSet` 建新记录 → 存档。
func _resolve() -> void:
	var primary: Dictionary = _monster_record(primary_index)
	var secondary: Dictionary = _monster_record(secondary_index)
	var primary_species := _catalog().monster(int(primary.get("species", -1)))
	var secondary_species := _catalog().monster(int(secondary.get("species", -1)))
	if primary_species == null or secondary_species == null:
		push_error("合成精灵的物种定义不存在")
		sub_state = Phase.MONSTER
		_refresh()
		return
	var grade := int(primary_species.attribute_entry)
	var percent := MonsterMixTable.percent(grade, stone_index)
	var bonus := MonsterMix.ability_bonus(_ability(), grade, randi() % MonsterGrowth.ROLL_MODULUS)
	if bonus > 0:
		percent += bonus
		MessageStack.say_record(Msg.Id.MONSTER_MIX_BONUS, [bonus])
	var success: bool = MonsterMix.is_success(percent, randi() % MonsterGrowth.ROLL_MODULUS)
	var result: Dictionary = MonsterMix.resolve(_catalog(), primary_species, secondary_species,
		success)
	var record: Dictionary = _child_record(result, primary, secondary)
	# 扣合成石、删两只之前，先在存档副本上演练同一组删除与入包检查；列表已排除出战成员，
	# 演练失败都是已原生报告的技术错误，本次合成不产生任何副作用。
	if not _mix_commit_valid(record):
		sub_state = Phase.MONSTER
		_refresh()
		return
	# 合成石是第一笔写入：扣除失败时尚无任何副作用。
	if stone_index >= 0:
		if not _story.consume_item(ItemKind.id_of(ItemKind.Kind.GROUP_7, stone_index), 1):
			push_error("合成石扣除失败：%d" % stone_index)
			sub_state = Phase.MONSTER
			_refresh()
			return
		stone_index = MonsterMixTable.NO_STONE
	# 以下与演练同序单次提交；演练已通过，仍失败即存档在提交中途被改写，原生报错并停止，
	# 不回滚、不重试，也不把技术错误写进画面。
	for index: int in _parents_descending():
		if Menu.discard_party_member(_story.progress, index) != Menu.Discard.DISCARDED:
			push_error("合成亲代删除失败：%d" % index)
			return
	var added_index: int = int(_story.progress["monsters"].size())
	var obtained: MonsterAcquisition.Outcome = _story.capture_monster(record)
	if obtained != MonsterAcquisition.Outcome.OBTAINED:
		push_error("合成精灵入包失败：%d" % obtained)
		return
	_outcome_record = record
	_charge_fee()
	primary_index = -1
	secondary_index = -1
	if success:
		sub_state = Phase.SUCCEEDED
	else:
		sub_state = Phase.FAILED
	_rebuild_monsters()
	_rebuild_items()
	cursor = maxi(0, _position_of(added_index))
	completed.emit()
	_refresh()


## 在存档副本上按提交顺序删除两只亲代并检查入包：任一步失败即原生报错并返回 false。
## 删除两只后球袋必有空位，此时的满包只可能来自容量数据损坏，同样按技术错误报告。
func _mix_commit_valid(record: Dictionary) -> bool:
	var preview: Dictionary = _story.progress.duplicate(true)
	for index: int in _parents_descending():
		if Menu.discard_party_member(preview, index) != Menu.Discard.DISCARDED:
			push_error("合成亲代无法移出球袋：%d" % index)
			return false
	var outcome: MonsterAcquisition.Outcome = MonsterAcquisition.check(preview, record, _catalog())
	if outcome == MonsterAcquisition.Outcome.BAG_FULL:
		push_error("合成亲代移出后球袋仍满")
	return outcome == MonsterAcquisition.Outcome.OBTAINED


## 先删较大的下标，删除第一只不会让第二只的下标移位。
func _parents_descending() -> Array[int]:
	var parents: Array[int] = [primary_index, secondary_index]
	parents.sort()
	parents.reverse()
	return parents


## `Ball_stdSet(&r0_, v15, r2_0, -1, brain, feel, v51, 0, 0, -1, nickname)` 的记录映射：
## 等级／brain／feel 取两只的平均，觉醒只有两只都觉醒才置 1，昵称按原生取一只或随机掷。
func _child_record(result: Dictionary, primary: Dictionary, secondary: Dictionary) -> Dictionary:
	var level := (int(primary.get("level", 0)) + int(secondary.get("level", 0))) / 2
	var brain := (int(primary.get("brainCurrent", 0)) + int(secondary.get("brainCurrent", 0))) / 2
	var feel := (int(primary.get("feel", 0)) + int(secondary.get("feel", 0))) / 2
	var awakened := Battle.record_awakened(primary) and Battle.record_awakened(secondary)
	var species := int(result["species"])
	return {"species": species, "level": level,
		"nativeArguments": [species, level, int(awakened), -1, 0],
		"nickname": _child_nickname(primary, secondary), "experience": 0,
		"feel": feel, "food": ItemEffect.FOOD_MAX,
		"brainCurrent": brain, "brainLimit": Battle.BRAIN_LIMIT}


## `_Proc` 第 79–115 行：两只都有昵称时 `rand() % 2` 取一只，否则取非 0 的那只；
## 都没有时按 `Ball_stdSet` 的缺省规则掷一次（`Battle.roll_nickname`，`EFC_mainGetRAND() % 7`）。
func _child_nickname(primary: Dictionary, secondary: Dictionary) -> int:
	var first := int(primary.get("nickname", -1))
	var second := int(secondary.get("nickname", -1))
	if first > 0 and second > 0:
		if randi() % 2 == 0:
			return first
		return second
	if first > 0:
		return first
	if second > 0:
		return second
	return Battle.roll_nickname(func(limit: int) -> int: return randi() % limit)


## `Param_moneySET(-200)`：`Game_monster` 侧同样夹在 0（`Param_moneySET`）。
func _charge_fee() -> void:
	var parameter: Variant = _story.progress.get("parameter", {})
	if parameter is Dictionary:
		parameter["moneyBalance"] = maxi(0, _money() - MonsterMix.FEE)


func _describe_monster(entry: Variant, index: int) -> Dictionary:
	var info := super._describe_monster(entry, index)
	if info.get("marked", false):
		info["marker_texture"] = _mix_check_marker()
	return info


## 合成页的选中角标是 `mix_marker` 第 3 帧（对勾）；通用精灵球格默认是第 1 帧 E。
func _mix_check_marker() -> Texture2D:
	if _check_marker == null:
		var marker: TextureRect = %MonsterGrid.cell(0).selection_marker
		var source := marker.texture as AtlasTexture
		if source != null:
			var check := AtlasTexture.new()
			check.atlas = source.atlas
			check.region = Rect2(18, 0, 9, 9)
			_check_marker = check
	return _check_marker


func _monster_focused(_index: int) -> void:
	if sub_state == Phase.MONSTER:
		_preview_suppressed = false
		_refresh_info()


func _monster_activated() -> void:
	if _closing or is_transitioning() or sub_state != Phase.MONSTER:
		return
	_press_ok()


func _select_stone(slot: int) -> void:
	_select_work_item(slot, sub_state == Phase.STONE, _toggle_stone)


func _on_item_focused(index: int) -> void:
	_on_work_item_focused(index, sub_state == Phase.STONE)


func _choose(index: int) -> void:
	if _closing or is_transitioning() or sub_state != Phase.CONFIRM:
		return
	choice = index
	_confirm()


## `Game_Monster_SetList(0)`：`Ball_bagList` 的顺序里**排除**出战三只。
func _rebuild_monsters() -> void:
	_monsters.clear()
	var order: Array = SaveData.party_order(_story.progress)
	var monsters: Array = SaveData.monsters(_story.progress)
	for index in range(monsters.size()):
		if order.has(index) or not monsters[index] is Dictionary:
			continue
		var record: Dictionary = monsters[index]
		_monsters.append({"index": index, "record": record, "species": int(record.get("species", -1))})
	cursor = clampi(cursor, 0, maxi(0, _monsters.size() - 1))


## `Game_Monster_Mix_SetJewel`：袋 0 里 `kind 7` 的定义号 4／5
## （袋内顺序同强化页：道具号升序）。
func _rebuild_items() -> void:
	_rebuild_work_items(MonsterMix.is_stone)


func _refresh() -> void:
	var list_page := sub_state != Phase.CONFIRM and sub_state != Phase.STONE
	%Subtitle.visible = sub_state != Phase.CONFIRM
	%ListFrame.visible = list_page
	%ListStrip.visible = list_page
	%ListMoney.visible = list_page
	%ListCount.visible = list_page
	%Info.visible = list_page or sub_state == Phase.FAILED or sub_state == Phase.SUCCEEDED
	%Confirm.visible = sub_state == Phase.CONFIRM
	%Items.visible = sub_state == Phase.STONE
	%Confirm/Option0.present(_text(Msg.Id.MONSTER_MIX_ITEM), choice == Choice.STONE)
	%Confirm/Option1.present(_text(Msg.Id.MONSTER_MIX_RUN), choice == Choice.RUN)
	%Confirm/Percent.present("%d%%" % _percent())
	%Confirm/Fee.present(MonsterMix.FEE)
	%ListMoney.present(_money())
	# 原生 `Game_Monster_DrawList` 的持有数：列表已有／（怪物上限 − 出战三只）。
	var limit := maxi(0, SaveData.monster_capacity(_story.progress) -
		SaveData.party_order(_story.progress).size())
	%ListCount.present("%d/%d" % [_monsters.size(), limit])
	%ListCount.modulate = Color("#F0A030")
	%MixButton.visible = sub_state == Phase.MONSTER and \
		primary_index >= 0 and secondary_index >= 0
	window.set_footer_visible(WindowTransition.FooterSlot.MIDDLE, %MixButton.visible)
	_set_result_footer_visible(sub_state == Phase.SUCCEEDED or sub_state == Phase.FAILED)
	%Subtitle.modulate = Color("#F0F0A0")
	_refresh_monster_cells()
	_refresh_info()
	_refresh_item_cells()
	_refresh_stone_cell()
	_refresh_portraits()


## 已选的主位／副位精灵画角标（`ItemData.mix_primary_monster`／`mix_secondary_monster`）。
func _monster_marked(_slot: int, entry: Dictionary) -> bool:
	var index := int(entry.get("index", -1))
	return index == primary_index or index == secondary_index


## 原生 `equipment_code > 0`；工程里装备索引用 −1 表示没有，所以判 `>= 0`（同强化页的标记）。
func _monster_equipped(_slot: int, entry: Dictionary) -> bool:
	return _has_equipment(entry)


func _refresh_stone_cell() -> void:
	var cell := stone_cell
	# 原生 `Game_Monster_Mix_Draw` 只在子状态 1–3（确认/选石/合成中）画圆环中心那一格。
	var shown: bool = sub_state == Phase.CONFIRM or sub_state == Phase.STONE \
		or sub_state == Phase.RUNNING
	cell.visible = shown
	if not shown:
		return
	# 未选时只清空内容和品级，仍用可用格底，不使用带 X 的禁用格。
	if stone_index < 0:
		cell.present_cell(null, SlotFilled, false, null, 0)
		return
	var item_id := ItemKind.id_of(ItemKind.Kind.GROUP_7, stone_index)
	var record: ItemDefinition = _catalog().item(item_id)
	var icon: Texture2D = null
	if record != null and record.icon >= 0:
		icon = _assets.item_icon(record.icon)
	var grade: Variant = null
	if record != null:
		grade = SlotGrade.of(int(record.grade_index), false)
	cell.present_cell(icon, SlotFilled, false, grade, 0)


func _on_effect_finished() -> void:
	if sub_state == Phase.SUCCEEDED or sub_state == Phase.FAILED:
		_effect_finished = true
		%Portraits/Effect.hide()


func _refresh_info() -> void:
	var entry: Dictionary = {}
	if cursor < _monsters.size():
		entry = _monsters[cursor]
	var species: MonsterDefinition = null
	if not entry.is_empty():
		species = _catalog().monster(int(entry.get("species", -1)))
	var name := ""
	if species != null:
		name = _monster_name(species, int(entry.get("record", {}).get("nickname", -1)))
	%Info/Name.text = name
	%Info/Level/Icon.texture = _label_slice(0)
	%Info/Brain/Icon.texture = _label_slice(6)
	var grade := -1
	if species != null:
		grade = int(species.attribute_entry)
	var rarity := %Info/Rarity as TextureRect
	rarity.visible = grade >= 0 and grade < GRADE_STRIP_WIDTHS.size()
	if rarity.visible:
		rarity.texture = _rarity_slice(grade)
		rarity.size = Vector2(GRADE_STRIP_WIDTHS[grade], 10)
	%Info/Level/Number.present(str(int(entry.get("record", {}).get("level", 0))))
	%Info/Brain/Number.present("%d/%d" % [
		int(entry.get("record", {}).get("brainCurrent", 0)),
		int(entry.get("record", {}).get("brainLimit", 0))])
	var result := ""
	match sub_state:
		Phase.RUNNING:
			result = _text(Msg.Id.MONSTER_MIX_RUNNING)
		Phase.FAILED:
			result = _text(Msg.Id.MONSTER_MIX_LOW_RESULT)
		Phase.SUCCEEDED:
			result = _text(Msg.Id.MONSTER_MIX_HIGH_RESULT)
	%Info/Result.text = result
	%Info/Result.visible = not result.is_empty()
	for node: Control in [%Info/Name, %Info/Level, %Info/Brain,
			%Info/Rarity]:
		node.visible = result.is_empty()


func _marked_item(item_id: int) -> bool:
	return MonsterMix.is_stone(item_id) and ItemKind.index_of(item_id) == stone_index


## 子状态 0–3 画两只立绘（原生第 615–639 行），4／5 画结果精灵与爆点（第 557–613 行）。
func _refresh_portraits() -> void:
	var merging := sub_state == Phase.RUNNING
	var result := sub_state == Phase.FAILED or sub_state == Phase.SUCCEEDED
	var primary := _monster_record(primary_index)
	var secondary := _monster_record(secondary_index)
	# 原生主位为空时，左位画当前观察（光标）的精灵；取消全部选中后不再画预览。
	if primary.is_empty() and not _preview_suppressed and sub_state == Phase.MONSTER and \
			cursor < _monsters.size():
		primary = _monster_record(int(_monsters[cursor]["index"]))
	var primary_visible := not result and not primary.is_empty()
	var secondary_visible := not result and not secondary.is_empty()
	var primary_node: Node2D = %Portraits/Primary
	var secondary_node: Node2D = %Portraits/Secondary
	primary_node.visible = primary_visible
	secondary_node.visible = secondary_visible
	var circle := %Ring/Circle as Sprite2D
	circle.texture = _assets.load_sprite("obj/ui_eff/frame-000")
	circle.visible = true
	if result:
		if not _result_anim_started:
			circle.position.x = 200.0
	elif sub_state != Phase.RUNNING:
		circle.position.x = 200.0
	if not merging:
		primary_node.position.x = _primary_home
		secondary_node.position.x = _secondary_home
		primary_node.modulate.a = 1.0
		secondary_node.modulate.a = 1.0
	if primary_visible:
		primary_node.present(MonsterAnimation.battle_identity_for(
			int(primary["species"]), Battle.record_awakened(primary)),
			AniAction.Clip.IDLE, PRIMARY_DIRECTION)
	if secondary_visible:
		secondary_node.present(MonsterAnimation.battle_identity_for(
			int(secondary["species"]), Battle.record_awakened(secondary)),
			AniAction.Clip.IDLE, SECONDARY_DIRECTION)
	%Portraits/Merged.visible = result
	%Portraits/Effect.visible = result and not _effect_finished
	%Outcome.visible = result
	if not result:
		return
	if not _result_anim_started:
		_result_anim_started = true
		_effect_finished = false
		var outcome: Control = %Outcome
		var merged_node: Node2D = %Portraits/Merged
		_animate_result(circle, merged_node, outcome, 141.0)
		if sub_state == Phase.SUCCEEDED:
			_shake_screen()
	var merged: Node2D = %Portraits/Merged
	var effect: Node2D = %Portraits/Effect
	var merged_species := int(_outcome_record.get("species", -1))
	var merged_definition: MonsterDefinition = _catalog().monster(merged_species)
	var merged_grade := -1
	if merged_definition != null:
		merged_grade = int(merged_definition.attribute_entry)
	for index in range(6):
		%Outcome.get_node("Grade%d" % index).visible = index == merged_grade
	if merged_species >= 0:
		merged.present(MonsterAnimation.battle_identity_for(
			merged_species, Battle.record_awakened(_outcome_record)), AniAction.Clip.IDLE,
			PRIMARY_DIRECTION)
	if not _effect_finished:
		_play_result_effect(effect, sub_state == Phase.SUCCEEDED)
	var species: MonsterDefinition = _catalog().monster(merged_species)
	if species != null:
		%Outcome/Name.text = _monster_name(species, int(_outcome_record.get("nickname", -1)))
	else:
		%Outcome/Name.text = ""
	%Outcome/Level/Icon.texture = _label_slice(0)
	%Outcome/Brain/Icon.texture = _label_slice(6)
	%Outcome/Level/Number.present(str(int(_outcome_record.get("level", 0))))
	%Outcome/Brain/Number.present("%d/%d" % [
		int(_outcome_record.get("brainCurrent", 0)), int(_outcome_record.get("brainLimit", 0))])


## 原生 `Menu_winDrawIcon7`：window 第 7 帧的 29×5 条，index 0 = LEVEL、6 = BRAIN。
func _label_slice(index: int) -> Texture2D:
	return _frame_slice(7, Rect2(0, index * 5, 29, 5))


## 原生 `Menu_winDrawIcon4` 的品级条：window 第 4 帧，六段宽度见 `GRADE_STRIP_WIDTHS`。
func _rarity_slice(grade: int) -> Texture2D:
	var left := 0
	for index in range(grade):
		left += GRADE_STRIP_WIDTHS[index]
	return _frame_slice(4, Rect2(left, 0, GRADE_STRIP_WIDTHS[grade], 10))


func _frame_slice(frame: int, region: Rect2) -> Texture2D:
	var sheet: Texture2D = _assets.load_window_frame(frame)
	if sheet == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = region
	return atlas


func _percent() -> int:
	var primary := _monster_record(primary_index)
	var species: MonsterDefinition = null
	if not primary.is_empty():
		species = _catalog().monster(int(primary.get("species", -1)))
	if species == null:
		return 0
	return MonsterMixTable.percent(int(species.attribute_entry), stone_index)


func _monster_record(index: int) -> Dictionary:
	var monsters: Array = SaveData.monsters(_story.progress)
	if index < 0 or index >= monsters.size() or not monsters[index] is Dictionary:
		return {}
	return monsters[index]


## 原生 `equipment_code > 0`；工程里装备索引用 −1 表示没有，所以判 `>= 0`（同强化页的标记）。
func _has_equipment(entry: Dictionary) -> bool:
	var arguments: Variant = entry.get("record", {}).get("nativeArguments", [])
	return arguments is Array and arguments.size() > 3 and int(arguments[3]) >= 0


func _position_of(monster_index: int) -> int:
	for position in range(_monsters.size()):
		if int(_monsters[position]["index"]) == monster_index:
			return position
	return 0


## `ParamData.ability_values[0]`（合成页的掷骰加成分片读槽 0，强化页读槽 1）。
func _ability() -> int:
	return _allocated_value(MonsterMix.ABILITY_VALUE_INDEX)
