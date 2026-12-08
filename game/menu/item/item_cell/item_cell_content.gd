extends Control
## 物品格的共享视觉内容；输入和变体配置由外层按钮负责。
## 内容与图标实例均用 30×30 偏移定义格子范围，避免二进制导出丢失实例根锚点。

@onready var frame_view: TextureRect = $Frame
@onready var selection_marker: TextureRect = $Marker
@onready var icon_view: Control = $Icon
@onready var equipment_marker: TextureRect = $EquipmentMarker
@onready var _quantity: Label = $Quantity
@onready var _quantity_number: Control = $QuantityNumber
@onready var _breath: AnimationPlayer = $Frame/Breath


func _ready() -> void:
	resized.connect(_sync_slot_size)
	_sync_slot_size()


func configure(frame: Texture2D, show_quantity: bool, marker: Texture2D,
		equipment_texture: Texture2D) -> void:
	if frame != null:
		frame_view.texture = frame
	_quantity.visible = show_quantity
	if marker != null:
		selection_marker.texture = marker
	equipment_marker.texture = equipment_texture


func present_cell(icon: Texture2D, frame: Texture2D, focused: bool, grade: Variant,
		quantity: int, marked: bool, equipped: bool, marker_texture: Texture2D) -> void:
	present_frame(frame, focused)
	icon_view.texture = icon
	set_grade(grade)
	_quantity.hide()
	_quantity_number.visible = quantity > 1
	if quantity > 1:
		_quantity_number.present(str(quantity))
	selection_marker.visible = marked
	if marker_texture != null:
		selection_marker.texture = marker_texture
	equipment_marker.visible = equipped and equipment_marker.texture != null


func present_frame(texture: Texture2D, focused: bool) -> void:
	frame_view.texture = texture
	_material().set_shader_parameter("focused", focused)


func set_grade(color: Variant) -> void:
	var material := _material()
	material.set_shader_parameter("grade_enabled", color is Color)
	if color is Color:
		material.set_shader_parameter("grade_color", color)


func stop_breath() -> void:
	_breath.stop()


func _material() -> ShaderMaterial:
	return frame_view.material as ShaderMaterial


func _sync_slot_size() -> void:
	var extent := custom_minimum_size
	if size.x > 0.0 and size.y > 0.0:
		extent = size
	_material().set_shader_parameter("slot_size", extent)
