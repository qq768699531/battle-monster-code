extends "res://game/menu/item/item_select/item_select_body.gd"
## 商店数量框正文的价格变体；丢弃页使用没有价格牌的基础正文。

@onready var _price_control: CurrencyAmount = $Price


func _ready() -> void:
	set_price_control(_price_control)
