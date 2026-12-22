extends Control

## EFC_mainTouchSTYLE:209–213，怪物图鉴 35、技能书 3。两个状态都使用外侧面板。
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const TOUCH_KEYS := {
	TouchCode.Key.OK: "Enter", TouchCode.Key.BACK: "Escape",
	TouchCode.Pad.UP: "ArrowUp", TouchCode.Pad.DOWN: "ArrowDown",
	TouchCode.Pad.LEFT: "ArrowLeft", TouchCode.Pad.RIGHT: "ArrowRight",
}

@onready var window: Control = $Window
@onready var body: Control = $Body
@onready var touch: Node2D = $TouchControls

var _touch_style := 0


func _bind_touch(handler: Callable) -> void:
	window.phase_changed.connect(_sync_touch)
	touch.key_pressed.connect(func(key: int) -> void:
		if touch.is_visible_in_tree() and TOUCH_KEYS.has(key):
			handler.call(TOUCH_KEYS[key]))


func _sync_touch(phase: int) -> void:
	touch.present(_touch_style if phase == WindowTransition.BoxPhase.STABLE else 0, 0)
