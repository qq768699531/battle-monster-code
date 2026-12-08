extends Control
## 对话窗口的 SKIP/OK 按钮；底图与图标由页面在根节点声明。

@export var base_texture: Texture2D
@export var icon_texture: Texture2D
@onready var _base: Sprite2D = $Visuals/Base
@onready var _icon: Sprite2D = $Visuals/Icon


func _ready() -> void:
	if base_texture != null:
		_base.texture = base_texture
	if icon_texture != null:
		_icon.texture = icon_texture


func set_pressed(pressed: bool) -> void:
	var offset := Vector2.ZERO
	if pressed:
		offset = Vector2.DOWN
	$Visuals.position = $Anchor.position + offset
