extends Button

## 原生 `Menu_battleDrawIcon1` 的水平翻页角标及 40×40 点击区。
@export var points_left := false
@export var icon_offset := Vector2i.ZERO

@onready var arrow_image: TextureRect = $Icon


func _ready() -> void:
	arrow_image.flip_h = points_left
	arrow_image.position += Vector2(icon_offset)


func configure(assets: Node) -> bool:
	var frame: Texture2D = assets.load_sprite("common/ui_battle/frame-001")
	if frame == null:
		return false
	var arrow := AtlasTexture.new()
	arrow.atlas = frame
	arrow.region = Rect2(13, 0, 8, 13)
	arrow_image.texture = arrow
	return true
