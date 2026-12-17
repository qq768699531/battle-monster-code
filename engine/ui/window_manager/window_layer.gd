@tool
extends Control
## 自绘页与动画窗共享旧窗策略和登记入口；是否开窗、占哪个槽由各自的状态决定。

const UiWindowManager = preload("res://engine/ui/window_manager/ui_window_manager.gd")

## false = 旧窗出栈，true = 保留并在本级关完后重新展开。
@export var keep_previous := false


func window_previous() -> int:
	if keep_previous:
		return UiWindowManager.Previous.KEEP_HIDDEN
	return UiWindowManager.Previous.DISMISS


func _sync_membership() -> void:
	var manager := _window_manager()
	if manager != null:
		manager.sync(self)


## 窗框在编辑器预览时不参与运行时的窗口栈。
static func _window_manager() -> UiWindowManager:
	if Engine.is_editor_hint():
		return null
	return UiWindows
