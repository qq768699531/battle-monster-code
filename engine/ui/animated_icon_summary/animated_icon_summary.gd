extends Control
## Online_Basic_DrawMonster 的 63×24 缩略布局；调用方提供动画标识、原生锚点和徽标。
## USER／ENEMY 都沿用方向 1（水平镜像，朝右），不随面板身份反向。
## 动画沿用 monster_animation 的时钟，不随页面 present 重播。

const Direction = preload("res://engine/anim/sprite_direction/sprite_direction.gd")

@onready var portrait: Node2D = $Clip/Portrait
@onready var level_number: Control = $Level
@onready var badge_icon: TextureRect = $Badge


func configure(catalog: Object, level_icon: Texture2D) -> bool:
	$LevelIcon.texture = level_icon
	return level_icon != null and level_number.configure(catalog)


func present(identity: String, anchor: Vector2, level: int, badge: Texture2D) -> bool:
	visible = true
	portrait.position = anchor
	if not portrait.present(identity, 0, Direction.MIRRORED):
		push_error(portrait.last_error)
		return false
	portrait.set_running(true)
	level_number.present("%02d" % level)
	badge_icon.texture = badge
	badge_icon.visible = badge != null
	return true


func clear() -> void:
	visible = false
	portrait.clear()
