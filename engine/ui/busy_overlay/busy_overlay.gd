extends CanvasLayer
## 全局耗时操作提示；调用方用 begin_task／end_task 配对，不以计时猜测操作是否完成。
## 多项操作重叠时保留最后一项的正文，全部结束才恢复输入与先前焦点。
## 这里只拦截输入，不暂停 SceneTree，避免冻结 HTTP 回包与超时看门狗。
## 反编译对照：Prime_Network_mPaint／Online_Unknown_List_mPaint 使用 160 宽 DrawMessage；
## Menu_Option_GetStringProc 在正文后按原生帧循环 -__／_-_／__-，场景动画以默认 50ms 一拍。
## 等待期间不另加遮罩、按钮或进度条，窗框、正文排版与背景统一复用引擎 Box2 和窗口管理器。
## 状态和结果是独立的窗：旧窗动画结束后才绑定新正文，期间始终阻止下层输入。
## 只有等待指示属于同一正文的实时更新；确认结束和焦点恢复均等收窗完成。

signal confirmation_closed(task: int)

@onready var _blocker: Control = $Blocker
@onready var _box: Control = $Blocker/Message
@onready var _activity: AnimationPlayer = $Activity

var indicator := "-__":
	set(value):
		indicator = value
		if is_node_ready() and is_busy() and _current_key == _desired_key():
			_present_message()

var _tasks: Dictionary[int, String] = {}
var _confirmations: Array[Dictionary] = []
var _next_task := 0
var _previous_focus: WeakRef
var _current_key := ""
var _box_open := false
var _closing := false
var _closed_confirmations: Array[int] = []


## 提示在后续渲染帧出现；同步重活仍须由调用方分帧调度，不能阻塞主线程。
func begin_task(message: String) -> int:
	var first := _tasks.is_empty()
	if not is_active():
		var focus := get_viewport().gui_get_focus_owner()
		if focus != null:
			_previous_focus = weakref(focus)
			focus.release_focus()
	_next_task += 1
	_tasks[_next_task] = message
	if first:
		_activity.play("activity")
		_activity.advance(0)
	_refresh()
	return _next_task


func end_task(task: int, confirmation: String = "") -> void:
	if not _tasks.has(task):
		push_error("Unknown busy overlay task: %d" % task)
		return
	_tasks.erase(task)
	if not confirmation.is_empty():
		_confirmations.append({"task": task, "message": confirmation})
	_refresh()


func _restore_focus() -> void:
	if _previous_focus != null:
		var focus := _previous_focus.get_ref() as Control
		_previous_focus = null
		if is_instance_valid(focus) and focus.is_visible_in_tree() and \
				get_viewport().gui_get_focus_owner() == null:
			focus.grab_focus()


func is_busy() -> bool:
	return not _tasks.is_empty()


func is_active() -> bool:
	return is_busy() or not _confirmations.is_empty() or _box_open or _closing


func message_text() -> String:
	if is_busy():
		return _tasks.values().back()
	if not _confirmations.is_empty():
		return str(_confirmations[0].message)
	return ""


func _desired_key() -> String:
	if is_busy():
		return "task:%d" % int(_tasks.keys().back())
	if not _confirmations.is_empty():
		return "confirmation:%d" % int(_confirmations[0].task)
	return ""


func _refresh() -> void:
	var desired := _desired_key()
	if not is_busy():
		_activity.stop()
	_blocker.visible = not desired.is_empty() or _box_open or _closing
	if _closing:
		return
	if _box_open:
		if desired == _current_key:
			if is_busy():
				_present_message()
			return
		if not _box.is_transitioning():
			_closing = true
			_box.close_window()
		return
	if desired.is_empty():
		_restore_focus()
		return
	_current_key = desired
	if is_busy():
		_box.present_status(message_text(), indicator)
	else:
		_box.present_message(message_text())
	_box_open = true
	_box.open_window()


func _present_message() -> void:
	_box.set_status_indicator(indicator)


func _on_box_transition_finished(opened: bool) -> void:
	if opened:
		_refresh.call_deferred()
	else:
		_box_open = false
		_current_key = ""
		_finish_close.call_deferred()


func _finish_close() -> void:
	_closing = false
	var completed := _closed_confirmations.duplicate()
	_closed_confirmations.clear()
	for task: int in completed:
		confirmation_closed.emit(task)
	_refresh()


## 宿主的 _input 可能先于 autoload 执行，必须先交这里处理，不能直接吞掉确认键。
func handle_key_event(event: InputEvent) -> bool:
	if not is_active():
		return false
	if not is_busy() and (event.is_action_pressed("game_accept") or \
			event.is_action_pressed("game_space") or event.is_action_pressed("game_cancel") or \
			event.is_action_pressed("game_menu")):
		_box.accept()
	return true


func _on_confirmed() -> void:
	if is_busy() or _confirmations.is_empty():
		return
	var result: Dictionary = _confirmations.pop_front()
	_closed_confirmations.append(int(result.task))
	_refresh()


func _input(event: InputEvent) -> void:
	if not is_active():
		return
	if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
		if is_busy():
			get_viewport().set_input_as_handled()
		return
	handle_key_event(event)
	get_viewport().set_input_as_handled()
