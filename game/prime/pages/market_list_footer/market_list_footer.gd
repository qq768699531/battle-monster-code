extends Control
## 市场购买／出售列表共用的翻页、页码和金币区域。
## 父页面以组件高度区分原版的 18px 购买栏与 16px 出售栏。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")

@onready var previous_arrow: Button = $Previous
@onready var next_arrow: Button = $Next
@onready var page_box: Control = $PageBox
@onready var page_text: Control = $PageText
@onready var money_box: Control = $MoneyBox
@onready var amount: Control = $Money
@onready var unit: Control = $MoneyUnit


func configure(catalog: Object) -> bool:
	return previous_arrow.configure(catalog) and next_arrow.configure(catalog)


func present(page: int, pages: int, money: int) -> void:
	page_text.text = "%d/%d" % [page, pages]
	amount.text = Common.money_text(money, true)


## 在页面实例尚未进入场景树时也能计算与实际组件一致的触控区域。
func navigation_rects(parent: Rect2i) -> Array[Rect2i]:
	var area := UI.control_rect(self, parent)
	return [UI.control_rect($Previous, area), UI.control_rect($Next, area)]
