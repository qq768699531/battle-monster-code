extends "res://game/field/runtime/field_window/field_window.gd"

## 精灵管理所两页共用的部分：合成（`GAME_STATE_MONSTER_MIX`，22）与强化
## （`GAME_STATE_MONSTER_ENCHANT`，23）。
##
## 两页的原生 init 都是「`Game_Monster_SetList` 建 6 格精灵表 → `_SetJewel`／`GetJewel` 建 6 格
## 道具表」，绘制都是 `Game_Monster_DrawList` + `Game_Monster_DrawInfo1`，读数都取包裹与
## `ParamData.money_balance`。所以列表格、道具格、包裹与金额读数放这里；子状态机、成功率与
## 结算仍留在各自页面（原生 `Game_Monster_Mix_Proc` 与 `Game_Monster_Enchant_Proc` 完全不同）。

const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const SlotFrame = preload("res://game/menu/party/slot_frame/slot_frame.gd")
const SaveData = preload("res://engine/data/save_data/save_data.gd")
const ItemKind = preload("res://game/menu/item/item_kind/item_kind.gd")

## `Game_Monster_DrawList` 的 6 列 × 1 行；子状态 2 的换页也是这个宽度
## （`_mKeyPressed` 的 `% v7`、`v7 = 6 * ((数量 + 5) / 6)`）。
const MONSTER_COLUMNS := 6
## 道具表的 6 格（`Game_Monster_Enchant_DrawItem`／合成页的合成石表）。
const VISIBLE_ITEMS := 6
## 确认框的两个选项（原生 `transition_parameter_bits + 6` 的游标取值）。
const CHOICE_COUNT := 2

## 列表格子的背景帧（`Menu_winDrawIcon16` 的 30×30 四帧，与其它页面共用 `assets/ui/slot/`，顺序见 `SlotFrame.Frame`）。
@export var cell_frames: Array[Texture2D] = []

var cursor := 0
var item_cursor := 0

var _story: Object
var _assets: Node
## `Game_Monster_SetList` 的精灵表；两页的条目形状不同（强化页存记录本身，合成页存
## `index`／`record`／`species`），共同点是都有 `species`。
var _monsters: Array = []
## 子状态 2 的道具表（强化剂或合成石），袋内顺序即道具号升序（原生 `Item_bagList`）。
var _items: Array[int] = []


func _catalog() -> GameplayData:
	return _assets.load_gameplay_catalog()


func _text(message_id: int) -> String:
	return _assets.text_message(Msg.SOURCE, message_id)


func _ball(slot: int) -> ItemCell:
	return $Content/MonsterGrid.cell(slot) as ItemCell


func _item_cell(slot: int) -> ItemCell:
	return $Content/Items/Grid.cell(slot) as ItemCell


func _ball_texture(species: MonsterDefinition) -> Texture2D:
	if species == null:
		return null
	var icon_id: Variant = Menu.menu_ball_icon(int(species.attribute_group))
	if icon_id == null:
		return null
	return _assets.load_sprite("common/ui_item/frame-%03d" % int(icon_id))


func _monster_name(species: MonsterDefinition, nickname: int) -> String:
	var prefix := ""
	if nickname > 0:
		prefix = _text(Msg.Id.NICKNAME_PREFIX + nickname) + " "
	return prefix + _assets.text_messages("common/item_mon.dat").get(
		"item_mon.group.%d.name" % int(species.id), "")


func _item_name(record: ItemDefinition) -> String:
	return _assets.text_message("common/item_basic.dat", record.name_record) \
		if record != null and not record.name_record.is_empty() else ""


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
	return int(parameter.get("moneyBalance", 0)) if parameter is Dictionary else 0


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
func _move_item(step: int, span: int) -> bool:
	if span <= 0:
		return true
	item_cursor = posmod(item_cursor + step, span)
	_refresh()
	return true


## 子类实现：按当前游标重画（两页的格阵与角标不同，基类只留这一个钩子）。
func _refresh() -> void:
	pass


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
	var grade := int(species.attribute_entry) if species != null else -1
	return BALL_GRADE_COLORS[clampi(grade, 0, BALL_GRADE_COLORS.size() - 1)] \
		if grade >= 0 else Color.TRANSPARENT


## 精灵表上限：怪物数据总容量 − 已编队数（原生 `Game_Monster_SetList` 排除出战）。
func _monster_slot_capacity() -> int:
	return maxi(0, SaveData.monster_capacity(_story.progress) -
		SaveData.party_order(_story.progress).size())


## 道具表上限：袋子容量由全局存档数据决定。
func _item_slot_capacity() -> int:
	var bag := ItemKind.bag_of(ItemKind.Kind.GROUP_7, 0)
	return SaveData.item_capacity(_story.progress, bag)


## 精灵表：6 格一页由通用 `slot_grid` 管，空栏位也照画格底。
func _refresh_monster_cells() -> void:
	var grid := $Content/MonsterGrid
	grid.bind(_monsters, _monster_slot_capacity(), _render_monster_cell)
	grid.set_cursor(cursor)


func _render_monster_cell(cell: Button, entry: Variant, focused: bool) -> void:
	var ball := cell as ItemCell
	ball.visible = true
	ball.present_frame(SlotFrame.frame_of(cell_frames, true, focused), focused)
	ball.get_node("Icon").texture = null
	ball.get_node("Marker").visible = false
	ball.get_node("EquipmentMarker").visible = false
	ball.set_grade(null)
	if entry == null:
		return
	var record: Dictionary = entry
	var species: MonsterDefinition = _catalog().monster(int(record.get("species", -1)))
	var index := int(record.get("index", -1))
	ball.get_node("Icon").texture = _ball_texture(species)
	ball.get_node("Quantity").hide()
	ball.set_grade(_ball_grade_color(species))
	ball.get_node("Marker").visible = _monster_marked(index, record)
	ball.get_node("EquipmentMarker").visible = _monster_equipped(index, record)


## 道具表：空格同样照画格底；上限由袋容量决定，页/滚动条在 `slot_grid`。
func _refresh_item_cells() -> void:
	var grid := $Content/Items/Grid
	grid.bind(_items, _item_slot_capacity(), _render_item_cell)
	grid.set_cursor(item_cursor)
	var chosen := _items[item_cursor] if item_cursor < _items.size() else -1
	var record: ItemDefinition = _catalog().item(chosen) if chosen >= 0 else null
	$Content/Items/ItemName.text = "[ %s ]" % _item_name(record) if record != null else ""


func _render_item_cell(cell: Button, entry: Variant, focused: bool) -> void:
	var item_cell := cell as ItemCell
	item_cell.visible = true
	item_cell.present_frame(SlotFrame.frame_of(cell_frames, true, focused), focused)
	item_cell.get_node("Icon").texture = null
	item_cell.set_grade(null)
	item_cell.get_node("QuantityNumber").hide()
	item_cell.get_node("Marker").visible = false
	if entry == null:
		return
	var item_id := int(entry)
	var record: ItemDefinition = _catalog().item(item_id)
	item_cell.get_node("Icon").texture = _assets.item_icon(record.icon) \
		if record != null and record.icon >= 0 else null
	item_cell.get_node("Marker").visible = _marked_item(item_id)


## 子页实现：该格精灵是否画选中角标。
func _monster_marked(_slot: int, _entry: Dictionary) -> bool:
	return false


## 子页实现：该格精灵是否画装备角标（原生 `equipment_code > 0`）。
func _monster_equipped(_slot: int, _entry: Dictionary) -> bool:
	return false


## 子页实现：该道具在格上是否画选中角标。
func _marked_item(_item_id: int) -> bool:
	return false
