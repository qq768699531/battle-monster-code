extends Node2D
## 单个存档槽的编号文字。


func configure(catalog: Object, index: int) -> bool:
	var name_texture: Texture2D = catalog.load_sprite("common/ui_name/frame-003")
	$Name.texture.atlas = name_texture
	var numbers: Array[TextureRect] = [$Number0, $Number1]
	for number_index in range(numbers.size()):
		numbers[number_index].texture.atlas = name_texture
		numbers[number_index].visible = number_index == index
	return name_texture != null


func present(active: bool) -> void:
	if active:
		modulate.a = 1.0
	else:
		modulate.a = 0.5
