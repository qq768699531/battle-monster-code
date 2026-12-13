extends Sprite2D
## 满袋警示使用相同锚点；两帧各自的偏移与默认 0.2 秒间隔由场景动画持有。

@onready var player: AnimationPlayer = $AnimationPlayer


func present(item_bag_full: bool) -> void:
	visible = item_bag_full
