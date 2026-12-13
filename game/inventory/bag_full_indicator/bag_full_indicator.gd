extends Sprite2D
## 野外与战斗共用满袋警示；宿主设置锚点，两帧偏移与间隔由场景动画持有。

const GROUP: StringName = &"bag_full_indicator"

@onready var player: AnimationPlayer = $AnimationPlayer


func _enter_tree() -> void:
	add_to_group(GROUP)


func present(item_bag_full: bool) -> void:
	visible = item_bag_full
