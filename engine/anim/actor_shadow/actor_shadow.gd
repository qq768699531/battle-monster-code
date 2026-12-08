extends Sprite2D
## 默认阴影跟随角色根节点；原版战斗阴影由对象唯一 AnimationPlayer 写入 animation_frame。
## 帧状态来自 ANI 的阴影图层（Object_drawSPRITE），保留投影自身的坐标、贴图、材质和数量，
## 不从本体 bounds 或跳跃高度推测投影，也不设第二个时钟。复合动作中的多投影共用贴图。

@export var field_texture: Texture2D = preload("res://engine/anim/actor_shadow/field_1.tres")
@export var field_mode := false
@export var layer_capacity := 1
# AnimationPlayer 的值轨写入未类型化 Array；逐层状态在消费时按 Dictionary 读取。
@export var animation_frame: Array = []:
	set(value):
		animation_frame = value
		_has_animation_frame = true
		_present_animation_frame()

var _has_animation_frame := false
var _shadow_visible := true
var _extra_layers: Array[Sprite2D] = []

@onready var _battle_texture: Texture2D = texture
@onready var _default_transform: Transform2D = transform
@onready var _default_centered := centered
@onready var _default_material: Material = material


func _ready() -> void:
	for index: int in range(1, layer_capacity):
		var layer := Sprite2D.new()
		layer.centered = false
		layer.hide()
		add_child(layer)
		_extra_layers.append(layer)
	set_field_mode(field_mode)


func set_field_mode(value: bool) -> void:
	field_mode = value
	_has_animation_frame = false
	transform = _default_transform
	centered = _default_centered
	material = _default_material
	if value:
		texture = field_texture
	else:
		texture = _battle_texture
	for layer: Sprite2D in _extra_layers:
		layer.hide()
	visible = _shadow_visible


func set_shadow_visible(value: bool) -> void:
	_shadow_visible = value
	visible = value and (not _has_animation_frame or not animation_frame.is_empty())


func sprite_layers() -> Array[Node]:
	var layers: Array[Node] = [self]
	layers.append_array(_extra_layers)
	return layers


func _present_animation_frame() -> void:
	if animation_frame.size() > layer_capacity:
		push_error("Actor shadow frame exceeds its layer capacity")
		return
	visible = _shadow_visible and not animation_frame.is_empty()
	if animation_frame.is_empty():
		return
	var first: Dictionary = animation_frame[0]
	centered = false
	texture = first.texture
	transform = first.transform
	material = first.material
	for index: int in _extra_layers.size():
		var layer: Sprite2D = _extra_layers[index]
		layer.visible = index + 1 < animation_frame.size()
		if layer.visible:
			var state: Dictionary = animation_frame[index + 1]
			layer.texture = state.texture
			layer.transform = transform.affine_inverse() * (state.transform as Transform2D)
			layer.material = state.material
