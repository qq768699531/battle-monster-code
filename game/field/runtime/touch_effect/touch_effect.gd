extends Node2D
## 触控按下时的屏幕提亮效果（原生 `EFC_mainTouchDRAW` 的触环）。
## 四个 `Sprite2D` 共用一张图集、各自一份 `native_blend_*` 材质；提亮本身走固定功能混合，
## 不需要读屏，也就不需要拷贝点。

var sprites: Array[Sprite2D] = []


func _ready() -> void:
	for child in get_children():
		if child is Sprite2D:
			sprites.append(child)
