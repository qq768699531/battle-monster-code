extends Node
## 同时可从源码或导出包运行，验证捕获／道具窗口在二进制场景中的布局与绑定。

const ItemsScene = preload("res://game/battle/combat/items/items.tscn")
const Presentation = preload("res://game/battle/presentation/presentation.gd")
const ShopScene = preload("res://game/field/shops/shop_goods/shop_goods.tscn")


class ShopStory extends RefCounted:
	var progress := {"mapId": 97, "inventory": {}, "parameter": {"moneyBalance": 500},
		"islandStock": {"equipment": [2000, 2002], "books": [4000, 4001]}}


func _ready() -> void:
	call_deferred("_check")


func _check() -> void:
	var items: Control = ItemsScene.instantiate()
	get_tree().root.add_child(items)
	var choices: Array[Dictionary] = []
	items.chosen.connect(func(item: Dictionary) -> void: choices.append(item))
	var presentation := Presentation.new(AssetCatalog)
	var failures := 0
	if "--exported" in OS.get_cmdline_user_args() and \
			not FileAccess.file_exists("res://game/battle/combat/items/items.tscn.remap"):
		push_error("未加载转换后的导出场景")
		failures += 1
	for kind in ["capture", "item"]:
		items.open_items(kind, {"inventory": {}, "parameter": {"moneyBalance": 0}}, presentation)
		await get_tree().create_timer(0.25).timeout
		var body: Control = items._body
		var first: ItemCell = body.cell(0)
		var last: ItemCell = body.cell(17)
		var cell_rect := first.get_global_rect()
		if first.frame_view.get_global_rect() != cell_rect or \
				first.icon_view.get_global_rect() != cell_rect:
			push_error("%s 物品格边框或图标区域错位：%s / %s / %s" % [
				kind, cell_rect, first.frame_view.get_global_rect(), first.icon_view.get_global_rect()])
			failures += 1
		var screen := Rect2(Vector2.ZERO, Vector2(400, 240))
		if not screen.encloses(first.get_global_rect()) or not screen.encloses(last.get_global_rect()):
			push_error("%s 网格超出画面：%s / %s" % [kind, first.get_global_rect(), last.get_global_rect()])
			failures += 1
		if first.frame_view.texture != items.frames[1]:
			push_error("%s 选中框未绑定" % kind)
			failures += 1
		if first.get_global_rect().position.distance_to(Vector2(99, 55)) > 1.0:
			push_error("%s 网格位置错误：%s" % [kind, first.get_global_rect()])
			failures += 1
		items.handle_key("Escape")
		await get_tree().create_timer(0.25).timeout
	items.open_items("capture", {"inventory": {"7006": 2},
		"parameter": {"moneyBalance": 0}}, presentation)
	await get_tree().create_timer(0.25).timeout
	if items.rows.size() != 1 or int(items.rows[0].id) != 7006:
		push_error("捕获球未显示在列表中")
		failures += 1
	items.select(0, true)
	await get_tree().create_timer(0.25).timeout
	if choices.size() != 1 or int(choices[0].id) != 7006:
		push_error("捕获球选择未传出")
		failures += 1
	items.queue_free()
	var shop: Control = ShopScene.instantiate()
	get_tree().root.add_child(shop)
	shop.present(ShopStory.new(), AssetCatalog, 0, 1)
	var cell: ItemCell = shop._typed_grid.cell(0)
	var material := cell.frame_view.material as ShaderMaterial
	if cell.icon_view.texture == null or not material.get_shader_parameter("grade_enabled") or \
			cell.icon_view.get_global_rect() != cell.get_global_rect() or \
			cell.frame_view.get_global_rect() != cell.get_global_rect() or \
			material.get_shader_parameter("slot_size") != Vector2(30, 30):
		push_error("商店物品图标或品级边框布局错误")
		failures += 1
	shop.queue_free()
	if failures == 0:
		print("BATTLE_ITEMS_EXPORT_OK")
		get_tree().quit(0)
	else:
		get_tree().quit(1)
