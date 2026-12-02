extends Control
## 精灵市场 - 种类页的一行（原生 `Online_Auction_Buy_Kind_DrawItem`，179×29）。
##
## 原生一行：品级色块（`Ball_stdGradeRGB` 的 3/4 亮度，100 宽）＋ 27×27 裁切的立绘 ＋
## 种族名（怪物定义表 `item_mon.group.N.name`）＋右侧白色价格框里的挂单价（没有挂单也画 0）。
## 行底色 `#0E1B2F`，未选中边框 `#196485`、选中 `#06CAE9` 并多一圈 1px 外框（这里用 2px 近似）。
## 立绘由 27×27 的 `Clip` 裁掉（原生 `JC_grpSetRESERVE(x+1, y+1, 27, 27)`）；
## 只有选中行推进动画帧（原生传 `frames_since_canvas_change`，未选中传 0）。

const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")

const SELECTED_COLOR := Color("#06CAE9")
const NORMAL_COLOR := Color("#196485")
const EMPTY_GRADE_COLOR := Color("#1B3550")

var _catalog: Object
var _names: Dictionary = {}
var _portrait: Node2D


func _ready() -> void:
	$Clip.clip_contents = true
	_portrait = Common.attach($Clip)


func configure(catalog: Object) -> void:
	_catalog = catalog
	if catalog != null:
		_names = catalog.text_messages("common/item_mon.dat")


## `row` 的 `price` 是该种类最低挂单价（0 = 没有挂单，原生照样画 0）。
func present(row: Dictionary, selected: bool, grade: int) -> void:
	# 原生选中行是两圈线：贴行框的一圈（颜色换青）+ 向外扩 1px 的一圈（`x-1, y-1, w+2, h+2`）。
	# 向外那圈由 `Selection` 画在行框外，列表的裁切层要给它留 1px。
	$Frame.border_color = SELECTED_COLOR if selected else NORMAL_COLOR
	$Selection.visible = selected
	$Block.background_color = SlotGrade.BALL_GRADE_RGB[grade] \
		if grade in range(SlotGrade.BALL_GRADE_RGB.size()) else EMPTY_GRADE_COLOR
	var species := int(row.get("species", -1))
	Common.present_portrait(_portrait, species, _catalog, Vector2(1, 1))
	# 选中行播立绘动画；其它行停在首帧（原生同一函数里的两个帧计数：画布帧计数 vs 0）。
	if _portrait != null:
		_portrait.set_running(selected, not selected)
	$Name.text = str(_names.get("item_mon.group.%d.name" % species, ""))
	$Price.text = "%d" % int(row.get("price", 0))
