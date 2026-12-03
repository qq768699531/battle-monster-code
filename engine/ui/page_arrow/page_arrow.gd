extends Button

## 原生 `Menu_battleDrawIcon1` 的水平翻页角标及 40×40 点击区。
@export var points_left := false

@onready var _icon: TextureRect = $Icon


func _ready() -> void:
	_icon.flip_h = points_left


func configure(assets: Node) -> bool:
	var frame: Texture2D = assets.load_sprite("common/ui_battle/frame-001")
	if frame == null:
		return false
	var arrow := AtlasTexture.new()
	arrow.atlas = frame
	arrow.region = Rect2(13, 0, 8, 13)
	_icon.texture = arrow
	return true
