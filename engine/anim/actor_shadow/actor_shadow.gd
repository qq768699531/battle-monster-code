extends Sprite2D
## 阴影跟随角色根节点；野外与战斗使用各自的公共贴图，不占用角色动画轨道。

@export var field_texture: Texture2D = preload("res://engine/anim/actor_shadow/field_1.tres")
@export var field_mode := false

@onready var _battle_texture: Texture2D = texture


func _ready() -> void:
	set_field_mode(field_mode)


func set_field_mode(value: bool) -> void:
	field_mode = value
	texture = field_texture if value else _battle_texture
