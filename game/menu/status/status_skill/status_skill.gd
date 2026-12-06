extends Button

const ItemIcon = preload("res://engine/ui/item_icon/item_icon.gd")

enum State { EMPTY, LOCKED, UNKNOWN, LEARNED }

@onready var icon_view: ItemIcon = $LearnedIcon
@onready var level_view: Control = $Level

var learned_level := 0


func present(state: int, selected: bool, compact: bool, icon: Texture2D = null,
		level: int = 0) -> void:
	$Selection.visible = not compact and selected
	$CompactSelection.visible = compact and selected
	$EmptyBook.visible = state == State.EMPTY
	$Lock.visible = state == State.LOCKED
	$Unknown.visible = state == State.UNKNOWN
	icon_view.visible = state == State.LEARNED and icon != null
	icon_view.texture = icon
	learned_level = level if state == State.LEARNED else 0
	level_view.visible = learned_level > 0
	if level_view.visible:
		level_view.call("present", str(learned_level))
