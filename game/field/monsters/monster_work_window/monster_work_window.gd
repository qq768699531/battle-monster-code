extends "res://game/field/runtime/field_window/field_window.gd"

## 精灵管理所两页共用的部分：合成（`GAME_STATE_MONSTER_MIX`，22）与强化
## （`GAME_STATE_MONSTER_ENCHANT`，23）。
##
## 两页的原生 init 都是「`Game_Monster_SetList` 建 6 格精灵表 → `_SetJewel`／`GetJewel` 建 6 格
## 道具表」，绘制都是 `Game_Monster_DrawList` + `Game_Monster_DrawInfo1`，读数都取包裹与
## `ParamData.money_balance`。所以列表格、道具格键位、材料焦点/选择校验、列表筛选与光标夹取、
## 资料条切片、包裹和金额读数放这里；子状态机、材料效果、成功率与
## 结算仍留在各自页面（原生 `Game_Monster_Mix_Proc` 与 `Game_Monster_Enchant_Proc` 完全不同）。

const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const MarkerSheet = preload("res://engine/ui/mix_marker/mix_marker.webp")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")

## `Game_Monster_DrawList` 的 6 列 × 1 行；子状态 2 的换页也是这个宽度
## （`_mKeyPressed` 的 `% v7`、`v7 = 6 * ((数量 + 5) / 6)`）。
const MONSTER_COLUMNS := 6
## 确认框的两个选项（原生 `transition_parameter_bits + 6` 的游标取值）。
const CHOICE_COUNT := 2
## 合成与强化共用 `obj/b_effect` 的成功爆点（动作 1）和失败爆点（动作 34）。
const SUCCEEDED_EFFECT_ACTION := AniAction.Effect.CRITICAL
const FAILED_EFFECT_ACTION := 34
## `Menu_winDrawIcon4` 六段品级条的宽度（COMMON…GOD）。
const GRADE_STRIP_WIDTHS := [53, 69, 37, 56, 53, 29]
## `Menu_winDrawIcon7` 的标签行号。
enum InfoLabel { LEVEL = 0, BRAIN = 6 }

var cursor := 0
var item_cursor := 0

@onready var _shake_player: AnimationPlayer = $ShakeAnimation
@onready var _result_player: AnimationPlayer = $ResultAnimation
var _shake_home := Vector2.ZERO
var _shake_active := false
var _result_circle: Sprite2D
var _result_portrait: Node2D
var _result_outcome: Control
var _result_target_x := 0.0
var work_shake_offset := Vector2.ZERO:
	set(value):
		work_shake_offset = value
		if _shake_active:
			position = _shake_home + value
var work_position_weight := 0.0:
	set(value):
		work_position_weight = value
		if _result_portrait != null:
			_result_portrait.position.x = lerpf(200.0, _result_target_x, value)
			_result_circle.position.x = _result_portrait.position.x
var work_alpha := 0.0:
	set(value):
		work_alpha = value
		if _result_outcome != null:
			_result_outcome.modulate.a = value
var work_outcome_scale := Vector2.ONE:
	set(value):
		work_outcome_scale = value
		if _result_outcome != null:
			_result_outcome.scale = value
var work_portrait_weight := 0.0:
	set(value):
		work_portrait_weight = value
		if _result_portrait != null:
			var scale_value: float = Tween.interpolate_value(0.7, 0.3, value, 1.0,
				Tween.TRANS_BACK, Tween.EASE_IN_OUT)
			_result_portrait.scale = Vector2.ONE * scale_value

var _story: Object
var _assets: Node
## `Game_Monster_SetList` 的精灵表；两页的条目形状不同（强化页存记录本身，合成页存
## `index`／`record`／`species`），共同点是都有 `species`。
var _monsters: Array = []
## 子状态 2 的道具表（强化剂或合成石），袋内顺序即道具号升序（原生 `Item_bagList`）。
var _items: Array[int] = []

@onready var item_button: Button = $Body/Confirm/Option0
@onready var run_button: Button = $Body/Confirm/Option1
@onready var result_footer: Control = $Body/ResultFooter
@onready var result_accept_button: Button = $Body/ResultFooter/AcceptHit
@onready var result_back_button: Button = $Body/ResultFooter/BackHit


func _ready() -> void:
	super()
	# Game_Monster_Mix_Draw 和 Game_Monster_Enchant_Draw 均只画一圈圆角线，底色透出窗口。
	for button: Button in [item_button, run_button]:
		button.idle_border_width = 1
		button.selected_border_width = 1
		button.idle_border_color = Color("#186385")
		button.selected_border_color = Color("#74D2FB")
		button.background_color = Color.TRANSPARENT
		button.selected_background = Color.TRANSPARENT
	window.set_body_children(body, _footer_controls())
	%MonsterGrid.focused.connect(_on_monster_focused)
	%MonsterGrid.activated.connect(_on_monster_activated)


func _footer_controls() -> Array[Node]:
	return [result_footer]


## 精灵表点击/方向键只走这一套；子页只实现“焦点刷新什么”和“确认做什么”。
func _on_monster_focused(index: int) -> void:
	cursor = index
	_monster_focused(index)


func _on_monster_activated(index: int) -> void:
	cursor = index
	_monster_activated()


func _select_monster(index: int) -> void:
	if index < 0 or index >= _monsters.size():
		return
	cursor = index
	_on_monster_activated(index)


## 两页材料表的光标、空格校验和焦点刷新相同；具体相位与选中效果由页面传入。
func _select_work_item(slot: int, active: bool, selection: Callable) -> void:
	if _closing or is_transitioning() or not active:
		return
	if slot >= _items.size():
		return
	item_cursor = slot
	selection.call()


func _on_work_item_focused(index: int, active: bool) -> void:
	if not active:
		return
	item_cursor = index
	_refresh_item_cells()


func _rebuild_work_items(accepts: Callable) -> void:
	_items = _owned_item_ids(accepts)
	item_cursor = clampi(item_cursor, 0, maxi(0, _items.size() - 1))


func _move_monster(step: int, _count: int = 0) -> bool:
	%MonsterGrid.move_step(step)
	return true


func _move_cursor(step: int) -> bool:
	return _move_monster(step)


func _monster_focused(_index: int) -> void:
	pass


func _monster_activated() -> void:
	pass


func _catalog() -> GameplayData:
	return _assets.load_gameplay_catalog()


func _text(message_id: int) -> String:
	return _assets.text_message(Msg.SOURCE, message_id)


func _label_slice(index: InfoLabel) -> AtlasTexture:
	return _frame_slice(7, Rect2(0, index * 5, 29, 5))


func _rarity_slice(grade: int) -> AtlasTexture:
	var left := 0
	for index in range(grade):
		left += GRADE_STRIP_WIDTHS[index]
	return _frame_slice(4, Rect2(left, 0, GRADE_STRIP_WIDTHS[grade], 10))


func _frame_slice(frame: int, region: Rect2) -> AtlasTexture:
	var sheet: Texture2D = _assets.load_window_frame(frame)
	if sheet == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = region
	return atlas


func _ball_texture(species: MonsterDefinition) -> Texture2D:
	if species == null:
		return null
	var icon_id: Variant = Menu.menu_ball_icon(int(species.attribute_group),
		AssetCatalog.ball_icon_frames())
	if icon_id == null:
		return null
	return _assets.item_icon(int(icon_id))


func _monster_name(species: MonsterDefinition, nickname: int) -> String:
	var prefix := ""
	if nickname > 0:
		prefix = _text(Msg.Id.NICKNAME_PREFIX + nickname) + " "
	return prefix + species.name_text(_assets)


func _item_name(record: ItemDefinition) -> String:
	if _assets == null or record == null or record.name_record.is_empty():
		return ""
	var source := "common/item_basic.dat"
	if record.name_record.begins_with("item_skill."):
		source = "common/item_skill.dat"
	return str(_assets.text_message(source, record.name_record))


func _inventory() -> Dictionary:
	var inventory: Variant = _story.progress.get("inventory", {})
	var counts := {}
	if inventory is Dictionary:
		for key: Variant in inventory:
			var text := str(key)
			if text.is_valid_int() and int(inventory[key]) is int:
				counts[int(text)] = int(inventory[key])
	return counts


## 背包里某个道具号的持有数。
func _owned(item_id: int) -> int:
	return int(_inventory().get(item_id, 0))


func _money() -> int:
	var parameter: Variant = _story.progress.get("parameter", {})
	if parameter is Dictionary:
		return int(parameter.get("moneyBalance", 0))
	return 0


## `ParamData.ability_values[slot]`：两页读的槽不同（合成读 0、强化读 1），取不到就是 0。
func _allocated_value(slot: int) -> int:
	var parameter: Variant = _story.progress.get("parameter", {})
	if not parameter is Dictionary:
		return 0
	var development: Variant = parameter.get("development", {})
	if not development is Dictionary:
		return 0
	var allocated: Variant = development.get("allocated", [])
	if not allocated is Array or allocated.size() <= slot or not allocated[slot] is int:
		return 0
	return int(allocated[slot])


## `_mKeyPressed` 子状态 2 的换页跨度：`v7 = 6 * ((数量 + 5) / 6)`。
func _item_span() -> int:
	return MONSTER_COLUMNS * ((_items.size() + MONSTER_COLUMNS - 1) / MONSTER_COLUMNS)


## 子状态 2 的道具表游标移动（−1／−2 换页 ×6、−3／−4 单格）。
func _move_item(step: int, _span: int) -> bool:
	%Items/Grid.move_step(step)
	return true


## 两页共用材料格的键位；选择动作与返回确认状态由各自页面提供。
func _handle_material_key(key: String, select_action: Callable, back_action: Callable) -> bool:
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
			select_action.call()
			return true
		"Escape", "Backspace":
			back_action.call()
			_refresh()
			return true
		_:
			return false


## 子类实现：按当前游标重画（两页的格阵与角标不同，基类只留这一个钩子）。
func _refresh() -> void:
	pass


## EFC_mainTouchSTYLE:214–236、332–333。确认页 4131 与结果页 4130 都有 OK／BACK。
## 点击由页面场景转发为现有确认／返回键。
func _configure_result_footer(catalog: Object, glyph: Footer.Glyph) -> bool:
	if not window.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not window.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK) or \
			not window.configure_footer(catalog, WindowTransition.FooterSlot.MIDDLE, glyph):
		push_error("Monster work window footer sprites are unavailable.")
		return false
	return true


func _set_result_footer_visible(value: bool) -> void:
	result_footer.visible = value
	window.set_footer_visible(WindowTransition.FooterSlot.LEFT, value)
	window.set_footer_visible(WindowTransition.FooterSlot.RIGHT, value)


func _play_result_effect(effect: Node2D, success: bool) -> void:
	effect.show()
	var action := FAILED_EFFECT_ACTION
	if success:
		action = SUCCEEDED_EFFECT_ACTION
	effect.present("obj/b_effect", action, 0, false)
	effect.replay()


## 两页沿用合成的成功震屏；重播或退出时先还原基准，避免把中途偏移累加到下一次。
func _shake_screen() -> void:
	_stop_screen_shake()
	_shake_home = position
	_shake_active = true
	_shake_player.play(&"shake")
	_shake_player.advance(0.0)


func _stop_screen_shake() -> void:
	if _shake_active:
		_shake_player.stop(true)
		position = _shake_home
		_shake_active = false


func _shake_finished(_animation: StringName) -> void:
	position = _shake_home
	_shake_active = false


func _stop_result_animation() -> void:
	_result_player.stop(true)


func _begin_close() -> void:
	_stop_screen_shake()
	super()


## 合成与强化的结果从中央回到左侧，资料同时显现；调用方持有并在退出结果页时停止动画。
func _animate_result(circle: Sprite2D, portrait: Node2D, outcome: Control, target_x: float) -> void:
	_result_player.stop(true)
	_result_circle = circle
	_result_portrait = portrait
	_result_outcome = outcome
	_result_target_x = target_x
	_result_player.play(&"result")
	_result_player.advance(0.0)


## 袋里还持有、且 `accepts` 认的道具号，按道具号升序（原生 `Item_bagList` 的袋内顺序）。
func _owned_item_ids(accepts: Callable) -> Array[int]:
	var inventory := _inventory()
	var ids: Array[int] = []
	for key: Variant in inventory:
		var text := str(key)
		if not text.is_valid_int():
			continue
		var item_id := int(text)
		if int(inventory[key]) > 0 and bool(accepts.call(item_id)):
			ids.append(item_id)
	ids.sort()
	return ids


## 精灵球格的品级边框：原生 `Ball_stdGradeRGB` 的品级 0–5（`CSWTCH.125[4..9]`）。
const BALL_GRADE_COLORS := [
	Color("#20c0b2"), Color("#226bff"), Color("#fd7139"),
	Color("#b85ef3"), Color("#60a22a"), Color("#fccf45"),
]


func _ball_grade_color(species: MonsterDefinition) -> Color:
	var grade := -1
	if species != null:
		grade = int(species.attribute_entry)
	if grade >= 0:
		return BALL_GRADE_COLORS[clampi(grade, 0, BALL_GRADE_COLORS.size() - 1)]
	return Color.TRANSPARENT


## 精灵表上限：怪物数据总容量 − 已编队数（原生 `Game_Monster_SetList` 排除出战）。
func _monster_slot_capacity() -> int:
	return maxi(0, SaveData.monster_capacity(_story.progress) -
		SaveData.party_order(_story.progress).size())


## 道具表上限：袋子容量由全局存档数据决定。
func _item_slot_capacity() -> int:
	var bag := ItemInventoryRules.bag_of(ItemKind.Kind.GROUP_7, 0)
	return SaveData.item_capacity(_story.progress, bag)


## 精灵表：6 格一页由通用 `slot_grid` 管，空栏位也照画格底。
func _refresh_monster_cells() -> void:
	var grid := %MonsterGrid
	grid.bind(_monsters, _monster_slot_capacity(), _describe_monster)
	grid.set_cursor(cursor)


## 栏位公共属性（图标／品级／角标）由 `slot_grid` 交给单元格；页面只给数据。
func _describe_monster(entry: Variant, index: int) -> Dictionary:
	var record: Dictionary = entry
	var species: MonsterDefinition = _catalog().monster(int(record.get("species", -1)))
	return {
		"icon": _ball_texture(species),
		"grade": _ball_grade_color(species),
		"marked": _monster_marked(index, record),
		"equipped": _monster_equipped(index, record),
	}


## 道具表：空格同样照画格底；上限由袋容量决定，页/滚动条在 `slot_grid`。
func _refresh_item_cells() -> void:
	var grid := %Items/Grid
	grid.bind(_items, _item_slot_capacity(), _describe_item)
	grid.set_cursor(item_cursor)
	var chosen := -1
	if item_cursor < _items.size():
		chosen = _items[item_cursor]
	var record: ItemDefinition = null
	if chosen >= 0:
		record = _catalog().item(chosen)
	var info := %Items.get_node_or_null("Info") as Control
	if info != null:
		if chosen >= 0:
			info.present_id(chosen, 1, 0, 39.0)
		else:
			info.clear()
		return
	var item_name := ""
	if record != null:
		item_name = "[ %s ]" % _item_name(record)
	%Items/ItemName.text = item_name
	var explanation := ""
	if record != null:
		explanation = Menu.native_item_explanation(ItemInventoryRules.item_row(record), _text)
	var explanation_label := %Items.get_node_or_null("Explanation") as Control
	if explanation_label != null:
		explanation_label.text = explanation
		explanation_label.visible = not explanation.is_empty()
	var arrow := %Items.get_node_or_null("Arrow") as Control
	if arrow != null:
		arrow.visible = not explanation.is_empty()


func _describe_item(entry: Variant, _index: int) -> Dictionary:
	var item_id := int(entry)
	var record: ItemDefinition = _catalog().item(item_id)
	var marked := _marked_item(item_id)
	var marker: Texture2D = null
	if marked:
		var atlas := AtlasTexture.new()
		atlas.atlas = MarkerSheet
		atlas.region = Rect2(18, 0, 9, 9)
		marker = atlas
	var icon: Variant = null
	if record != null and record.icon >= 0:
		icon = _assets.item_icon(record.icon)
	return {
		"icon": icon,
		"quantity": _owned(item_id),
		"marked": marked,
		"marker_texture": marker,
	}


## 子页实现：该格精灵是否画选中角标。
func _monster_marked(_slot: int, _entry: Dictionary) -> bool:
	return false


## 子页实现：该格精灵是否画装备角标（原生 `equipment_code > 0`）。
func _monster_equipped(_slot: int, _entry: Dictionary) -> bool:
	return false


## 子页实现：该道具在格上是否画选中角标。
func _marked_item(_item_id: int) -> bool:
	return false
