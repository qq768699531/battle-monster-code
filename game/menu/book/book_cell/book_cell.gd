extends "res://game/menu/item/item_cell/item_cell.gd"
## 图鉴格在通用格内容上组合怪物预览。

@onready var _monster: Node2D = $Clip/Monster


func hide_monster() -> void:
	_monster.hide()


func present_monster(identity: String, active: bool, anchor: Vector2) -> void:
	_monster.show()
	if not _monster.present(identity, 0, 0):
		push_error(_monster.last_error)
	_monster.set_running(active, true)
	_monster.position = anchor
