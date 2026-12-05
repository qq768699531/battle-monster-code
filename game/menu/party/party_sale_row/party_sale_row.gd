extends Control
## 可批量排列的精灵交易摘要；只接展示值，不依赖市场状态、消息目录或存档结构。
## 原生购买与出售列表共用行框、LV／BRAIN、状态区及价格布局；交易完成后显示对应标题和编号。

@onready var level_number: Control = $Level
@onready var brain_number: Control = $Brain
@onready var status_label: Control = $Status
@onready var price_label: Control = $Price
@onready var gold_label: Control = $Gold
@onready var seller_heading: TextureRect = $SellerHeading
@onready var buyer_heading: TextureRect = $BuyerHeading
@onready var seller_number: Control = $SellerNumber


func present(level: int, brain_current: int, brain_limit: int, status: String,
		price: int, selected: bool) -> void:
	$Frame.selected = selected
	level_number.present("%02d" % clampi(level, 0, 99))
	brain_number.present("%d/%d" % [maxi(brain_current, 0), maxi(brain_limit, 0)])
	status_label.text = status
	price_label.text = str(maxi(price, 0))
	status_label.show()
	seller_heading.hide()
	buyer_heading.hide()
	seller_number.hide()


func present_seller(level: int, brain_current: int, brain_limit: int, seller: String,
		price: int, selected: bool) -> void:
	present(level, brain_current, brain_limit, "", price, selected)
	status_label.hide()
	seller_heading.show()
	seller_number.show()
	seller_number.present(seller)


func present_buyer(level: int, brain_current: int, brain_limit: int, seller: String,
		price: int, selected: bool) -> void:
	present_seller(level, brain_current, brain_limit, seller, price, selected)
	seller_heading.hide()
	buyer_heading.show()
