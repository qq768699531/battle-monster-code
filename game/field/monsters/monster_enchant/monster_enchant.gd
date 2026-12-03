extends "res://game/field/monsters/monster_work_window/monster_work_window.gd"

## 原生 `GAME_STATE_MONSTER_ENCHANT`（23，`GameCanvas` 落点页；精灵管理所游标 1 的 −5 进入）：
## `Game_Monster_Enchant_init` 建显示表（`Game_Monster_SetList(1)`＝含出战精灵的整包）、
## `_SetJewel` 建强化剂表；`_mPaint` → `_Draw`；`_mKeyPressed`
## 的六个子状态；`_mRun` 在相位 −4 时 `GameCanvas_SetNext(GAME_STATE_MONSTER_LIST, 1)`
## （关窗回精灵管理所，游标停在「精灵强化」那一行）。
##
## 窗口 `Menu_win_Box4_DrawWindow(228, 240, …, side 1, header 16)` ⇒ 400×240 下矩形 (86, 0, 228, 240)，
## 两处写回矩形都是**窗口本身**（`Menu_win_Box4_Draw` 的 `JC_rtSET(out, x, y, w, h)`），
## 所以 `_Draw` 里的基准是 `v43 = 86 + 4 = 90`、`v4 = 0 + 20 = 20`、`x = 228 − 8 = 220`：
## - 标题 `msg 121` @ (200, 11)；副标题 `msg 124` @ (x/2 + 90, 27)，只在子状态 0／2／3／4／5 画；
## - 精灵表 `Game_Monster_DrawList` @ (94, 43)，6 列 × 1 行（面板 212×47，底部 12 px 条放
##   持有数与金币），格子 30×30 @ (98 + 32c, 46)；
## - 资料条 `Game_Monster_DrawInfo1` @ (94, 92) 212×29：等级条 (97, 96) 68×7、
##   亲密度条 (97, 110) 68×7、名字 (169, 108)；
## - 确认框（子状态 1）面板 (94, 22) 212×99，两个 112×18 按钮 @ (144, 33)／(144, 66)，
##   分隔线 (97, 93) 206×1，淡黄标签 `msg 125`／`126` @ (106, 102)／(203, 102)；
##   白色概率数字右上锚点 (171, 104)，费用框 (249, 103) 44×9，图标及小号数字顶边 105；
## - 强化剂表（子状态 2）面板 (94, 43) 212×78，6 格 @ (97 + 32c, 46)，分隔线 (97, 78)，
##   名称 (103, 82)、说明 (106, 95)；物品栏和说明共用外框，说明组件不另画边框；
## - 子状态 3／4／5 复用精灵表 + `Game_Monster_DrawInfo2`（`msg 106`／`108`／`110`）。
## 下半部的圆环与精灵从 (142, 172)/(142, 204) 移至中央；材料行位于 (205, 140)/(205, 175)。
## 结算时圆环回到左侧，右侧显示结果资料；复用合成页的结果动画。
## 强化期间沿用合成页的圆环旋转：`RunPlayer` 在 1.25 秒内转一周，返回选择页时归零。
## 成功／失败爆点与成功震屏由基类共用，返回时同时停止并复位震屏。
##
## 关窗（`Game_Monster_Enchant_mRun` 相位 −4）回 `GAME_STATE_MONSTER_LIST`(21) 且 `transition = 1`
## ——关窗只是回上一页，不是回野外。

signal completed
signal effect_requested(resource_id: int)

const SlotFilled = preload("res://engine/ui/window_frame/slot_filled.tres")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const GRADE_STRIP_WIDTHS := [53, 69, 37, 56, 53, 29]
const EMPTY_SLOT_MESSAGE := 120
const PORTRAIT_DIRECTION := 2
## `Game_Monster_Enchant_Draw` 结算失败／成功调用 `EFC_mdaPlayEFFECT(120/121)`。
const FAILED_SOUND := 120
const SUCCEEDED_SOUND := 121

## `GameData.current_state_index_bits + 1`（原生 `current_state_index_bits[1]`）的六个子状态。
enum Phase {
	MONSTER = 0,   ## 精灵表，`48`／−5 选精灵
	CONFIRM = 1,   ## 两个按钮：0 选强化剂、1 强化
	ITEM = 2,      ## 强化剂表
	RUNNING = 3,   ## 强化中（`transition_parameter_bits + 7` 逐帧 +1，> 24 结算）
	FAILED = 4,    ## `_Proc` 返回 0
	SUCCEEDED = 5, ## `_Proc` 返回 1
}

## `transition_parameter_bits + 6`：确认框的游标。
enum Choice { ITEM = 0, RUN = 1 }

## `Game_Monster_Enchant_mKeyPressed` 子状态 1 的金额门槛：`ParamData.money_balance > 0x63`。
const FEE_MINIMUM_MONEY := MonsterGrowth.FEE - 1
## `ParamData.ability_values[1]`：强化成功率加成分片读的槽（合成页读槽 0）。
const ABILITY_VALUE_INDEX := 1

var sub_state := Phase.MONSTER
var choice := Choice.ITEM
## `ItemData.selected_enchant_item_0`：非 −1 表示选了超级强化剂（`kind 7` 的 19 号）。
var selected_super := false
## `ItemData.selected_enchant_item_1` 的定义号，−1 表示没选。
var orb_index := -1
var _result_tween: Tween

@onready var ring: Sprite2D = $Body/Ring
@onready var result_effect: Node2D = $Body/Effect
@onready var run_player: AnimationPlayer = $RunPlayer
@onready var primary_material: ItemCell = $Body/Materials/Primary
@onready var secondary_material: ItemCell = $Body/Materials/Secondary
@onready var result_name: Control = $Body/Outcome/Name
@onready var item_grid: Control = $Body/Items/Grid
@onready var item_panel: Panel = $Body/Items/Panel
@onready var item_description: Panel = $Body/Items/Info
@onready var percent_label: Control = $Body/Confirm/PercentLabel
@onready var fee_label: Control = $Body/Confirm/FeeLabel
@onready var percent_amount: Control = $Body/Confirm/Percent
@onready var fee_amount: CurrencyAmount = $Body/Confirm/Fee


func _ready() -> void:
	super()
	$RunPlayer.animation_finished.connect(_run_finished)
	$Window/Content/Body/Confirm/Option0.pressed.connect(_choose.bind(Choice.ITEM))
	$Window/Content/Body/Confirm/Option1.pressed.connect(_choose.bind(Choice.RUN))
	$Window/Content/Body/Items/Grid.focused.connect(_on_item_focused)
	$Window/Content/Body/Items/Grid.activated.connect(_select_item)
	$Window/Content/Body/EnchantButton.pressed.connect(_press_enchant)
	$Window/Content/Body/Effect.animation_finished.connect(_effect_finished)


func present(story: Object, assets: Node) -> void:
	_story = story
	_assets = assets
	sub_state = Phase.MONSTER
	cursor = 0
	item_cursor = 0
	choice = Choice.ITEM
	selected_super = false
	orb_index = -1
	_closing = false
	set_title(_text(Msg.Id.MONSTER_ENCHANT_TITLE))
	$Window/Content/Body/Subtitle.text = _text(Msg.Id.MONSTER_ENCHANT_SUBTITLE)
	$Window/Content/Body/Confirm/Option0/Label.text = _text(Msg.Id.MONSTER_ENCHANT_ITEM)
	$Window/Content/Body/Confirm/Option1/Label.text = _text(Msg.Id.MONSTER_ENCHANT_RUN)
	$Window/Content/Body/Confirm/PercentLabel.text = _text(Msg.Id.MONSTER_ENCHANT_PERCENT)
	$Window/Content/Body/Confirm/FeeLabel.text = _text(Msg.Id.MONSTER_ENCHANT_FEE)
	$Window/Content/Body/Confirm/Percent.configure(assets)
	$Window/Content/Body/ListCount.configure(assets)
	$Window/Content/Body/EnchantFooter.configure_option(assets, 6)
	_configure_result_footer(assets)
	_monsters = SaveData.monsters(story.progress)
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
		Phase.ITEM:
			return _key_item(key)
		Phase.RUNNING:
			return true
		_:
			# 子状态 4／5：`-16`／`-5` 都只回子状态 0。
			if key == "Enter" or key == "Space" or key == "Escape" or key == "Backspace":
				_reset_animation()
				sub_state = Phase.MONSTER
				_refresh()
				return true
			return false


## 子状态 0：−1 上、−2 下（×6）、−3 左、−4 右、−5／48 选精灵、−16 关页。
func _key_monster(key: String) -> bool:
	var count := _monsters.size()
	match key:
		"ArrowUp":
			return _move_monster(-MONSTER_COLUMNS, count)
		"ArrowDown":
			return _move_monster(MONSTER_COLUMNS, count)
		"ArrowLeft":
			return _move_monster(-1, count)
		"ArrowRight":
			return _move_monster(1, count)
		"Enter", "Space":
			if count > cursor:
				_choose_monster()
			return true
		"Escape", "Backspace":
			close()
			return true
		_:
			return false


## 子状态 1：−1／−2 在两项间循环，−5 按游标走「选强化剂」／「强化」，−16 回子状态 0。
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
			selected_super = false
			orb_index = -1
			_refresh()
			return true
		_:
			return false


## 子状态 2：−1／−2 换页（×6）、−3／−4 单格、−5 选中／取消、−16 回子状态 1。
func _key_item(key: String) -> bool:
	var span := _item_span()
	match key:
		"ArrowLeft":
			return _move_item(-1, span)
		"ArrowRight":
			return _move_item(1, span)
		"ArrowUp":
			return _move_item(-MONSTER_COLUMNS, span)
		"ArrowDown":
			return _move_item(MONSTER_COLUMNS, span)
		"Enter", "Space":
			_toggle_item()
			return true
		"Escape", "Backspace":
			sub_state = Phase.CONFIRM
			_refresh()
			return true
		_:
			return false


## `48`／−5 选精灵：`brain_current >= brain_limit` 时只弹 `msg 127`，否则进确认框。
func _choose_monster() -> void:
	if cursor < 0 or cursor >= _monsters.size():
		return
	var monster: Dictionary = _monsters[cursor]
	if int(monster["brainCurrent"]) >= int(monster["brainLimit"]):
		MessageStack.say_record(Msg.Id.MONSTER_ENCHANT_FULL)
		return
	sub_state = Phase.CONFIRM
	choice = Choice.ITEM
	selected_super = false
	orb_index = -1
	_refresh()


func _press_enchant() -> void:
	if not _closing and not is_transitioning() and sub_state == Phase.MONSTER:
		_choose_monster()


## 子状态 1 的 `-5`：选项 0 → 强化剂表；选项 1 先查钱（`> 99`）再查强化剂（`_IsProc`）。
func _confirm() -> void:
	var monster: Dictionary = _monsters[cursor]
	if choice == Choice.ITEM:
		sub_state = Phase.ITEM
		item_cursor = 0
		_rebuild_items()
		_refresh()
		return
	if _money() <= FEE_MINIMUM_MONEY:
		MessageStack.say_record(Msg.Id.SHOP_NOT_ENOUGH_MONEY)
		return
	if not _ready_to_enhance(monster):
		MessageStack.say_record(Msg.Id.MONSTER_ENCHANT_SHORTAGE)
		return
	sub_state = Phase.RUNNING
	_refresh()
	$RunPlayer.play("run")


## `transition_parameter_bits + 7 > 24` 才调 `Game_Monster_Enchant_Proc`；原生按 paint 帧计数，
## 这里用 0.05 秒一帧的 `RunPlayer`（`run`，25 帧）复刻（`wiki\growth\game-monster-list.md` §7.3）。
func _run_finished(animation: StringName) -> void:
	if animation != &"run" or sub_state != Phase.RUNNING:
		return
	_resolve()


func _effect_finished() -> void:
	result_effect.hide()


func _reset_animation() -> void:
	$RunPlayer.stop()
	_stop_screen_shake()
	if _result_tween != null and _result_tween.is_valid():
		_result_tween.kill()
	$Window/Content/Body/Ring.position.x = 142.0
	ring.rotation = 0.0
	$Window/Content/Body/Portrait.position.x = 142.0
	$Window/Content/Body/Portrait.scale = Vector2.ONE
	$Window/Content/Body/Materials.modulate.a = 1.0
	result_effect.clear()
	result_effect.hide()


## `Game_Monster_Enchant_Proc`：掷骰加成 → 扣强化剂 → 扣钱 → 判定 → `Ball_stdBrain` → 存档。
func _resolve() -> void:
	var monster: Dictionary = _monsters[cursor]
	var species: MonsterDefinition = _catalog().monster(int(monster["species"]))
	if species == null:
		push_error("强化精灵的物种定义不存在：%s" % monster["species"])
		_reset_animation()
		sub_state = Phase.CONFIRM
		_refresh()
		return
	if _money() < MonsterGrowth.FEE or not _ready_to_enhance(monster) or \
			(orb_index >= 0 and _owned(_orb_item_id()) < 1):
		push_error("强化结算时金币或强化剂不足，未执行强化。")
		MessageStack.say_record(Msg.Id.MONSTER_ENCHANT_SHORTAGE)
		_reset_animation()
		sub_state = Phase.CONFIRM
		_refresh()
		return
	var percent := MonsterGrowth.percent(int(monster["brainCurrent"]),
		orb_index if orb_index >= 0 else -1)
	var bonus := MonsterGrowth.ability_bonus(_ability(), MonsterGrowth.grade_of(species),
		randi() % MonsterGrowth.ROLL_MODULUS)
	if bonus > 0:
		percent += bonus
		MessageStack.say_record(Msg.Id.MONSTER_ENCHANT_BONUS, [bonus])
	var need := MonsterGrowth.enhancer_requirement(species, int(monster["brainCurrent"]),
		_super_ready(), AssetCatalog.default_enhancer_item_indexes())
	var inventory: Dictionary = _story.progress["inventory"]
	var inventory_before := inventory.duplicate(true)
	if not _story.consume_item(int(need["id"]), int(need["count"])):
		push_error("强化剂扣除失败，未执行强化。")
		MessageStack.say_record(Msg.Id.MONSTER_ENCHANT_SHORTAGE)
		_reset_animation()
		sub_state = Phase.CONFIRM
		_refresh()
		return
	if orb_index >= 0 and _orb_item_id() >= 0:
		if not _story.consume_item(_orb_item_id(), 1):
			inventory.clear()
			inventory.merge(inventory_before)
			push_error("强化宝珠扣除失败，未执行强化。")
			MessageStack.say_record(Msg.Id.MONSTER_ENCHANT_SHORTAGE)
			_reset_animation()
			sub_state = Phase.CONFIRM
			_refresh()
			return
	_story.progress["parameter"]["moneyBalance"] = maxi(0, _money() - MonsterGrowth.FEE)
	selected_super = false
	orb_index = -1
	var success := MonsterGrowth.is_success(percent,
		randi() % MonsterGrowth.ROLL_MODULUS)
	MonsterGrowth.apply_brain(monster, success)
	sub_state = Phase.SUCCEEDED if success else Phase.FAILED
	completed.emit()
	effect_requested.emit(SUCCEEDED_SOUND if success else FAILED_SOUND)
	_rebuild_items()
	_refresh()
	_play_result_effect(result_effect, success)
	if success:
		_shake_screen()
	_result_tween = _animate_result($Window/Content/Body/Ring, $Window/Content/Body/Portrait,
		$Window/Content/Body/Outcome, 142.0)


## `Game_Monster_Enchant_GetJewel` 的槽 0：超级强化剂还在包里才算选中，否则回默认强化剂。
func _super_ready() -> bool:
	return selected_super and _owned(ItemKind.id_of(ItemKind.Kind.GROUP_7,
		MonsterGrowth.SUPER_ENHANCER_INDEX)) > 0


## `Game_Monster_Enchant_IsProc`：槽 0 够不够这一只的消耗。
func _ready_to_enhance(monster: Dictionary) -> bool:
	var species: MonsterDefinition = _catalog().monster(int(monster["species"]))
	return MonsterGrowth.is_ready(_inventory(), species, int(monster["brainCurrent"]),
		_super_ready(), AssetCatalog.default_enhancer_item_indexes())


## 子状态 2 的 `-5`：超级强化剂进槽 0，其余进槽 1（同名再按一次取消）。
func _toggle_item() -> void:
	if item_cursor >= _items.size():
		sub_state = Phase.CONFIRM
		_refresh()
		return
	var item_id := _items[item_cursor]
	if MonsterGrowth.is_super_enhancer(item_id):
		selected_super = not selected_super
	else:
		var index := ItemKind.index_of(item_id)
		orb_index = -1 if orb_index == index else index
	_refresh()


func _monster_focused(_index: int) -> void:
	if sub_state == Phase.MONSTER:
		_refresh()


func _monster_activated() -> void:
	if _closing or is_transitioning() or sub_state != Phase.MONSTER:
		return
	_choose_monster()


func _select_item(slot: int) -> void:
	if _closing or is_transitioning() or sub_state != Phase.ITEM:
		return
	# 空道具格现在也画出来（原生照画空位格底），点它不应切换选中道具。
	if slot >= _items.size():
		return
	item_cursor = slot
	_toggle_item()


func _on_item_focused(index: int) -> void:
	if sub_state == Phase.ITEM:
		item_cursor = index
		_refresh_item_cells()


func _choose(index: int) -> void:
	if _closing or is_transitioning() or sub_state != Phase.CONFIRM:
		return
	choice = index
	_confirm()


func _rebuild_items() -> void:
	# 原生 `Item_bagList(0)` 的袋内顺序就是道具号升序（见 `shop_goods.gd` 的卖页说明）。
	_items = _owned_item_ids(MonsterGrowth.is_enhancer)
	item_cursor = clampi(item_cursor, 0, maxi(0, _items.size() - 1))


func _refresh() -> void:
	$Window/Content/Body/Subtitle.visible = sub_state != Phase.CONFIRM
	$Window/Content/Body/ListFrame.visible = sub_state != Phase.CONFIRM and sub_state != Phase.ITEM
	$Window/Content/Body/ListStrip.visible = $Window/Content/Body/ListFrame.visible
	$Window/Content/Body/ListMoney.visible = $Window/Content/Body/ListFrame.visible
	$Window/Content/Body/ListCount.visible = $Window/Content/Body/ListFrame.visible
	$Window/Content/Body/MonsterGrid.visible = $Window/Content/Body/ListFrame.visible
	$Window/Content/Body/Info.visible = sub_state != Phase.CONFIRM and sub_state != Phase.ITEM
	$Window/Content/Body/Confirm.visible = sub_state == Phase.CONFIRM
	$Window/Content/Body/Items.visible = sub_state == Phase.ITEM
	$Window/Content/Body/Confirm/Option0/Inner.modulate = Color.WHITE if choice == Choice.ITEM \
		else Color("#186385")
	$Window/Content/Body/Confirm/Option0/Outer.modulate = $Window/Content/Body/Confirm/Option0/Inner.modulate
	$Window/Content/Body/Confirm/Option1/Inner.modulate = Color.WHITE if choice == Choice.RUN \
		else Color("#186385")
	$Window/Content/Body/Confirm/Option1/Outer.modulate = $Window/Content/Body/Confirm/Option1/Inner.modulate
	$Window/Content/Body/Confirm/Percent.present("%d%%" % MonsterGrowth.percent(_brain_current(),
		orb_index if orb_index >= 0 else -1))
	$Window/Content/Body/Confirm/Fee.present(MonsterGrowth.FEE)
	$Window/Content/Body/ListMoney.present(_money())
	$Window/Content/Body/ListCount.present("%d/%d" % [_monsters.size(),
		SaveData.monster_capacity(_story.progress)])
	$Window/Content/Body/ListCount.modulate = Color("#F0A030")
	$Window/Content/Body/Subtitle.modulate = Color("#F0F0A0")
	$Window/Content/Body/EnchantFooter.visible = sub_state == Phase.MONSTER and cursor < _monsters.size()
	$Window/Content/Body/EnchantButton.visible = $Window/Content/Body/EnchantFooter.visible
	result_footer.visible = sub_state == Phase.SUCCEEDED or sub_state == Phase.FAILED
	_refresh_monster_cells()
	_refresh_info()
	_refresh_item_cells()
	_refresh_lower()


func _monster_slot_capacity() -> int:
	return SaveData.monster_capacity(_story.progress)


## 出战位（`partyOrder` 里的下标）画角标。
func _monster_marked(slot: int, _entry: Dictionary) -> bool:
	var order: Array = SaveData.party_order(_story.progress)
	return order.has(slot)


## `equipment_code > 0`；工程里装备索引用 −1 表示没有，所以判 `>= 0`。
func _monster_equipped(_slot: int, entry: Dictionary) -> bool:
	var arguments: Variant = entry.get("nativeArguments", [])
	return arguments is Array and arguments.size() > 3 and int(arguments[3]) >= 0


func _refresh_info() -> void:
	var monster: Dictionary = _monsters[cursor] if cursor < _monsters.size() else {}
	var species: MonsterDefinition = _catalog().monster(int(monster.get("species", -1))) \
		if not monster.is_empty() else null
	var name := ""
	if species != null:
		name = _monster_name(species, int(monster.get("nickname", -1)))
	$Window/Content/Body/Info/Name.text = name
	$Window/Content/Body/Info/Level/Icon.texture = _frame_slice(7, Rect2(0, 0, 29, 5))
	$Window/Content/Body/Info/Brain/Icon.texture = _frame_slice(7, Rect2(0, 30, 29, 5))
	var grade := int(species.attribute_entry) if species != null else -1
	var rarity := $Window/Content/Body/Info/Rarity as TextureRect
	if grade >= 0 and grade < GRADE_STRIP_WIDTHS.size():
		_set_rarity(rarity, grade)
	$Window/Content/Body/Info/Level/Number.present(str(int(monster.get("level", 0))))
	$Window/Content/Body/Info/Brain/Number.present("%d/%d" % [int(monster.get("brainCurrent", 0)),
		int(monster.get("brainLimit", 0))])
	var result := ""
	match sub_state:
		Phase.RUNNING:
			result = _text(Msg.Id.MONSTER_ENCHANT_RUNNING)
		Phase.FAILED:
			result = _text(Msg.Id.MONSTER_ENCHANT_FAILED)
		Phase.SUCCEEDED:
			result = _text(Msg.Id.MONSTER_ENCHANT_SUCCEEDED)
	$Window/Content/Body/Info/Result.text = result
	$Window/Content/Body/Info/Result.visible = not result.is_empty()
	for node: Control in [$Window/Content/Body/Info/Name, $Window/Content/Body/Info/Level, $Window/Content/Body/Info/Brain]:
		node.visible = result.is_empty()
	rarity.visible = result.is_empty() and grade >= 0 and grade < GRADE_STRIP_WIDTHS.size()


func _set_rarity(rarity: TextureRect, grade: int) -> void:
	var left := 0
	for index in range(grade):
		left += GRADE_STRIP_WIDTHS[index]
	rarity.texture = _frame_slice(4, Rect2(left, 0, GRADE_STRIP_WIDTHS[grade], 10))
	rarity.size.x = GRADE_STRIP_WIDTHS[grade]


func _frame_slice(frame: int, region: Rect2) -> Texture2D:
	var sheet: Texture2D = _assets.load_window_frame(frame)
	if sheet == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = region
	return atlas


func _refresh_lower() -> void:
	var monster: Dictionary = _monsters[cursor] if cursor < _monsters.size() else {}
	var species: MonsterDefinition = _catalog().monster(int(monster["species"])) \
		if not monster.is_empty() else null
	$Window/Content/Body/Ring.texture = _assets.load_sprite("obj/ui_eff/frame-000")
	var portrait: Node2D = $Window/Content/Body/Portrait
	portrait.visible = species != null
	if species != null:
		portrait.present(MonsterAnimation.battle_identity(int(monster["species"])),
			AniAction.Clip.IDLE, PORTRAIT_DIRECTION)
	var materials: Control = $Window/Content/Body/Materials
	var result := sub_state == Phase.FAILED or sub_state == Phase.SUCCEEDED
	materials.visible = not result
	$Window/Content/Body/Outcome.visible = result
	if result and species != null:
		$Window/Content/Body/Outcome/Name.text = _monster_name(species, int(monster["nickname"]))
		$Window/Content/Body/Outcome/Level/Icon.texture = _frame_slice(7, Rect2(0, 0, 29, 5))
		$Window/Content/Body/Outcome/Brain/Icon.texture = _frame_slice(7, Rect2(0, 30, 29, 5))
		$Window/Content/Body/Outcome/Level/Number.present(str(int(monster["level"])))
		$Window/Content/Body/Outcome/Brain/Number.present("%d/%d" % [
			int(monster["brainCurrent"]), int(monster["brainLimit"])])
		var grade := int(species.attribute_entry)
		var rarity := $Window/Content/Body/Outcome/Rarity as TextureRect
		rarity.visible = grade >= 0 and grade < GRADE_STRIP_WIDTHS.size()
		if rarity.visible:
			_set_rarity(rarity, grade)
	var primary_id := -1
	var count := 0
	if species != null:
		var need := MonsterGrowth.enhancer_requirement(species, int(monster["brainCurrent"]),
			_super_ready(), AssetCatalog.default_enhancer_item_indexes())
		primary_id = int(need["id"])
		count = int(need["count"])
	_present_material($Window/Content/Body/Materials/Primary,
		$Window/Content/Body/Materials/PrimaryName, primary_id)
	$Window/Content/Body/Materials/PrimaryCount.text = "%d / %d" % [_owned(primary_id), count] \
		if primary_id >= 0 else ""
	_present_material($Window/Content/Body/Materials/Secondary,
		$Window/Content/Body/Materials/SecondaryName, _orb_item_id())


func _present_material(cell: ItemCell, label: Control, item_id: int) -> void:
	var record: ItemDefinition = _catalog().item(item_id) if item_id >= 0 else null
	if record == null:
		cell.present_cell(null, SlotFilled, false)
		label.text = _text(EMPTY_SLOT_MESSAGE)
		return
	var icon: Texture2D = _assets.item_icon(record.icon) if record.icon >= 0 else null
	cell.present_cell(icon, SlotFilled, false, SlotGrade.of(int(record.grade_index), false))
	label.text = _item_name(record)


func _marked_item(item_id: int) -> bool:
	if MonsterGrowth.is_super_enhancer(item_id):
		return selected_super
	return orb_index >= 0 and ItemKind.index_of(item_id) == orb_index


func _orb_item_id() -> int:
	return ItemKind.id_of(ItemKind.Kind.GROUP_7, orb_index) if orb_index >= 0 else -1


## `ParamData.ability_values[1]`：与 `wild_encounters.gd` 的 `allocated[2]`（捕获）同一组下标。
func _ability() -> int:
	return _allocated_value(ABILITY_VALUE_INDEX)


func _brain_current() -> int:
	return int(_monsters[cursor]["brainCurrent"]) if cursor < _monsters.size() else 0
