extends Control
## 可批量排列的精灵出售摘要；只接展示值，不依赖市场状态、消息目录或存档结构。
## 布局由原生 Online_Auction_Sell_List_DrawItem 对照确定：189×23，
## LV／BRAIN 图标和图集数字分列，状态文字由宿主提供，白色售价右侧另画橙色 G。

@onready var level_number: Control = $Level
@onready var brain_number: Control = $Brain
@onready var status_label: Control = $Status
@onready var price_label: Control = $Price
@onready var gold_label: Control = $Gold


func present(level: int, brain_current: int, brain_limit: int, status: String,
		price: int, selected: bool) -> void:
	$Frame.selected = selected
	level_number.present("%02d" % clampi(level, 0, 99))
	brain_number.present("%d/%d" % [maxi(brain_current, 0), maxi(brain_limit, 0)])
	status_label.text = status
	price_label.text = str(maxi(price, 0))
