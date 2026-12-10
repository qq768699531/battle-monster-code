extends "res://game/menu/item/item_select/item_select.gd"
## 道具页的丢弃数量框：数量步进／是/否／开合都继承 `engine/ui/item_select/item_select.gd`，
## 这里只负责内容呈现；`MenuView` 订阅通用事件并处理状态与丢弃业务。

var host: Control
var _was_open := false


func _ready() -> void:
	$Window.set_content($Body)
	host = get_parent()
	super._ready()
	visible = false


func render() -> void:
	var opening: bool = host.item_discard_open
	if opening and not _was_open:
		var item: Dictionary = host.item_discard_item
		# 原生 `Field_Item_DrawSelect` 的 `n2 = 0`（丢弃）：正文 82、是/否 85/86，没有价格行。
		present_entity(host._assets, host.gameplay_catalog, Content.ITEM, int(item.id),
			host._menu_text(82), host._menu_text(85), host._menu_text(86),
			maxi(1, int(item.get("quantity", 1))), host.item_discard_count, host.item_discard_step)
	elif opening:
		# 宿主已经用 item_discard_step/count 记录状态；以宿主为准同步（例如堆叠 1 直接进确认）。
		var next_step: int = clampi(host.item_discard_step, 0, 1)
		var next_quantity: int = clampi(host.item_discard_count, 1, maximum)
		if step != next_step or quantity != next_quantity:
			step = next_step
			quantity = next_quantity
			_render()
	_was_open = opening
	visible = opening
