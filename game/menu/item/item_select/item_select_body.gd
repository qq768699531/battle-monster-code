class_name ItemSelectBody
extends Control
## 数量确认框正文：持有固定控件引用，并将价格牌作为可选能力注入。

signal quantity_step_requested(direction: int)

@onready var _item: ItemCell = $Item
@onready var _quantity_background: Panel = $QuantityBackground
@onready var _quantity: Label = $Quantity

var _price: CurrencyAmount


func set_price_control(price: CurrencyAmount) -> void:
	_price = price


func configure_price(rect: Rect2i, enabled: bool) -> void:
	if _price == null:
		return
	_price.position = Vector2(rect.position)
	_price.length = float(rect.size.x)
	_price.height = float(rect.size.y)
	_price.visible = enabled


func present_item(icon: Texture2D, frame: Texture2D, grade: Variant) -> void:
	_item.present_cell(icon, frame, false, grade, 0)


func present_quantity(value: int, choosing: bool) -> void:
	var plate_style: StyleBoxFlat = _quantity_background.get_theme_stylebox("panel") as StyleBoxFlat
	if plate_style != null:
		var background := Color.BLACK
		if choosing:
			background = Color("#ff9600")
		plate_style.bg_color = background
	var quantity_color := Color.WHITE
	if choosing:
		quantity_color = Color.BLACK
	_quantity.modulate = quantity_color
	# 数量本身用字体（仅这一处；价格、计数仍走原生数字图集）。
	_quantity.text = str(value)


func present_price(value: int) -> void:
	if _price == null:
		return
	_price.present(value)


func _on_minus_pressed() -> void:
	quantity_step_requested.emit(-1)


func _on_plus_pressed() -> void:
	quantity_step_requested.emit(1)
