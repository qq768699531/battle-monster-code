extends Control

@export var bg_color := Color(0.05490196, 0.105882354, 0.18431373, 1):
	set(value):
		bg_color = value
		_sync_pixel_border()
@export var border_color := Color("#196485"):
	set(value):
		border_color = value
		_sync_pixel_border()
@export var border_colors: PackedColorArray = []:
	set(value):
		border_colors = value
		_sync_pixel_border()
@export_range(0, 8, 1) var border_width := 1:
	set(value):
		border_width = value
		_sync_pixel_border()
@export var inset_corners := true:
	set(value):
		inset_corners = value
		_sync_pixel_border()

@onready var _pixel_border: Control = $PixelBorder


func _ready() -> void:
	_sync_pixel_border()


func _sync_pixel_border() -> void:
	if not is_node_ready():
		return
	_pixel_border.set("bg_color", bg_color)
	_pixel_border.set("border_color", border_color)
	_pixel_border.set("border_colors", border_colors)
	_pixel_border.set("border_width", border_width)
	_pixel_border.set("inset_corners", inset_corners)
