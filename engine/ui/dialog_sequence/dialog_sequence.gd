extends RefCounted
## 独立消息的共同生命周期：完整开窗后收窗，发出收窗完成信号后再绑定下一条并开窗。
## 状态刷新不进入队列；显式关闭或中止清除未显示的请求。时间只由窗口的 AnimationPlayer 提供。

var _owner: Control
var _window: Control
var _apply: Callable
var _finished: Callable
var _active := false
var _notifying := false
var _pending: Array[Dictionary] = []


func _init(owner: Control, window: Control, apply: Callable, finished: Callable) -> void:
	_owner = owner
	_window = window
	_apply = apply
	_finished = finished
	_owner.visibility_changed.connect(_owner_visibility_changed)


func _owner_visibility_changed() -> void:
	if not _owner.visible and not _notifying:
		cancel()


func present(content: Dictionary) -> void:
	if not _owner.visible and _pending.is_empty():
		_active = false
	if not _active and _pending.is_empty():
		_apply.call(content)
		return
	_pending.append(content)
	if not _window.is_transitioning():
		_window.close_window()


func open() -> void:
	if not _pending.is_empty():
		return
	_active = true
	_owner.show()
	_window.open_window()


func close() -> void:
	_pending.clear()
	if _window.is_transitioning() and _window.phase < 0:
		return
	_window.close_window()


func cancel() -> void:
	_pending.clear()
	_active = false


func mark_active() -> void:
	_active = true


func replacing() -> bool:
	return not _pending.is_empty()


func transition_finished(opened: bool) -> void:
	if not opened:
		_active = false
	_notifying = true
	_finished.call(opened)
	_notifying = false
	if not is_instance_valid(_owner) or not _owner.is_inside_tree() or _pending.is_empty():
		return
	if opened:
		_window.close_window()
		return
	_apply.call(_pending.pop_front())
	_active = true
	_owner.show()
	_window.open_window()
