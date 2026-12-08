extends RefCounted
## 精灵市场各页共用的小工具：静帧立绘的挂载与摆位，以及行／页脚的整数格式。
##
## 立绘与图鉴格走同一条路（`book_monster._render_grid`）：`MonsterAnimation` 的 `battle_identity_for`
## ＋ `MonsterIconAnchor`。原生这几处是 `Object_drawBASIC(…, 12, 物种号, …)`，
## 动作号 0、方向 0；市场里不播动画（原生只有当前光标格的立绘推进帧计数），统一 `set_running(false)`。

const MONSTER_SCENE = preload("res://engine/anim/monster_animation/monster_animation.tscn")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const MonsterIconAnchor = preload("res://game/monsters/monster_icon_anchor/monster_icon_anchor.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")
const Currency = preload("res://engine/ui/currency_amount/currency_amount.gd")


## 一条命中区（`UI._region` 的薄封装，多带 `repeats`）。
static func _region(key: int, rect: Rect2i, repeats: int) -> Dictionary:
	var region := UI._region(key, rect)
	region.repeats = maxi(1, repeats)
	return region


## 在一个裁切框下建立立绘节点；页面只拿返回的节点去调 `present`。
static func attach(clip: Control) -> Node2D:
	var portrait := MONSTER_SCENE.instantiate() as Node2D
	portrait.name = "Monster"
	clip.add_child(portrait)
	return portrait


## 把立绘摆到 `anchor`（框左上角为原点）并显示该物种；物种或动画缺失时隐藏并返回 false。
## 不碰播放状态：是否播、是否停在首帧由调用方决定（选中行持续播、其它行静帧）。
static func present_portrait(portrait: Node2D, species: int, catalog: Object, anchor: Vector2) -> bool:
	if catalog == null or species < 0:
		portrait.visible = false
		return false
	var gameplay: GameplayData = catalog.load_gameplay_catalog()
	var definition: MonsterDefinition = null
	if gameplay != null:
		definition = gameplay.monster(species)
	if definition == null:
		portrait.visible = false
		return false
	if not portrait.present(MonsterAnimation.battle_identity_for(species, false), 0, 0):
		portrait.visible = false
		return false
	portrait.visible = true
	portrait.position = anchor + MonsterIconAnchor.of(definition)
	return true


## 等级两位补零（原生 `Menu_numDrawNumber(…, 2, …)`）。
static func level_text(level: int) -> String:
	return "%02d" % clampi(level, 0, 99)


## 脑力「当前/上限」；`-1` 表示记录里没有这一项（原生存档缺字段时同样画 `--`）。
static func brain_text(current: int, limit: int) -> String:
	if current < 0 or limit < 0:
		return "--/--"
	return "%d/%d" % [current, limit]


## 金币右对齐显示用；负数按 0 处理（存档金币不会为负）。
static func money_text(value: int, grouped := false) -> String:
	var amount := maxi(value, 0)
	if grouped:
		return Currency.grouped(amount).replace(Currency.GROUP_SEPARATOR, ",")
	return str(amount)


## 滚动条两端的箭头命中区（原生 `Menu_Item_DrawScroll` 里的 `EFC_mainTouchSET(-1/-2, ...)`）：
## 点箭头等同按上/下键；滚动位置由页面光标驱动，所以不用另开一套滚动状态。
static func scroll_regions(rect: Rect2i) -> Array[Dictionary]:
	var arrow := 8
	return [_region(TouchCode.Pad.UP, Rect2i(rect.position, Vector2i(rect.size.x, arrow)), 1),
		_region(TouchCode.Pad.DOWN, Rect2i(rect.position + Vector2i(0, rect.size.y - arrow),
			Vector2i(rect.size.x, arrow)), 1)]


## 网格型命中区（属性页 6 格、出售选择 6 格）：选中项发 OK，同行左／右发 LEFT／RIGHT，
## 其它行发 UP／DOWN，`repeats` 是相隔的格数或行数——同原生 `Menu_*` 的 ±1／±2 一次跳多格。
static func grid_regions(rects: Array[Rect2i], selected: int, columns: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if selected < 0 or selected >= rects.size() or columns <= 0:
		return result
	var row := int(selected / columns)
	for index in range(rects.size()):
		var key: int = TouchCode.Key.OK
		var repeats := 1
		if index != selected:
			var other_row := int(index / columns)
			if other_row == row:
				key = TouchCode.Pad.RIGHT
				repeats = maxi(1, absi(index - selected))
			else:
				key = TouchCode.Pad.DOWN
				repeats = maxi(1, absi(other_row - row))
			if other_row == row and index < selected:
				key = TouchCode.Pad.LEFT
			elif other_row != row and index < selected:
				key = TouchCode.Pad.UP
		result.append(_region(key, rects[index], repeats))
	return result


## 单列列表的命中区（种类／购买／出售列表）：选中行发 OK，上方发 UP、下方发 DOWN。
static func list_regions(rects: Array[Rect2i], selected: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if selected < 0 or selected >= rects.size():
		return result
	for index in range(rects.size()):
		var key: int = TouchCode.Pad.DOWN
		if index == selected:
			key = TouchCode.Key.OK
		elif index < selected:
			key = TouchCode.Pad.UP
		result.append(_region(key, rects[index], maxi(1, absi(index - selected))))
	return result
