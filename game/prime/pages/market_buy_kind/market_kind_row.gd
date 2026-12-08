extends Control
## 精灵市场 - 种类页的一行（原生 `Online_Auction_Buy_Kind_DrawItem`，179×29）。
##
## 原生一行：品级色块（`Ball_stdGradeRGB` 的 3/4 亮度，100 宽）＋ 27×27 裁切的立绘 ＋
## 种族名（怪物定义表 `item_mon.group.N.name`）＋右侧白框里的在售数量（没有挂单也画 0）。
## 行底色 `#0E1B2F`，未选中边框 `#196485`、选中 `#06CAE9` 并多一圈 1px 外框。
## 立绘由 27×27 的 `Clip` 裁掉（原生 `JC_grpSetRESERVE(x+1, y+1, 27, 27)`）；
## 只有选中行推进动画帧（原生传 `frames_since_canvas_change`，未选中传 0）。

const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")

const EMPTY_GRADE_COLOR := Color("#1B3550")

var _catalog: Object
var _portrait: Node2D


func _ready() -> void:
	$Clip.clip_contents = true
	_portrait = Common.attach($Clip)


func configure(catalog: Object) -> void:
	_catalog = catalog


## `row` 的 `count` 是该种类可购买的挂单数量（0 = 没有挂单）。
func present(row: Dictionary, selected: bool, grade: int) -> void:
	# 原生选中行是两圈线：贴行框的一圈（颜色换青）+ 向外扩 1px 的一圈（`x-1, y-1, w+2, h+2`）。
	# 向外那圈由 list_row 画在行框外，列表的裁切层要给它留 1px。
	$Frame.selected = selected
	if grade in range(SlotGrade.BALL_GRADE_RGB.size()):
		$Block.background_color = SlotGrade.BALL_GRADE_RGB[grade]
	else:
		$Block.background_color = EMPTY_GRADE_COLOR
	var species := int(row.get("species", -1))
	Common.present_portrait(_portrait, species, _catalog, Vector2(1, 1))
	# 选中行播立绘动画；其它行停在首帧（原生同一函数里的两个帧计数：画布帧计数 vs 0）。
	if _portrait != null:
		_portrait.set_running(selected, not selected)
	var definition: MonsterDefinition = null
	if _catalog != null:
		definition = _catalog.load_gameplay_catalog().monster(species)
	if definition != null:
		$Name.text = definition.name_text(_catalog)
	else:
		$Name.text = ""
	$Count.text = "%d" % int(row.get("count", 0))
