extends "res://game/menu/item/item_select/item_select.gd"
## 商店买／卖的数量／确认框：交互全部继承 `engine/ui/item_select/item_select.gd`。
## 这里仅保留场景脚本入口，宿主通过 `present_entity()` 提供道具 ID 与单价。


func _ready() -> void:
	$Window.set_content($Body)
	super()
