extends "res://engine/ui/item_select/item_select.gd"
## 商店买／卖的数量／确认框：交互全部继承 `engine/ui/item_select/item_select.gd`。
## 这里仅保留场景脚本入口，宿主 `shop_goods` 通过 `present()` 传提示、图标、格底与单价。


func _ready() -> void:
	$Window.set_content($Body)
	super()
