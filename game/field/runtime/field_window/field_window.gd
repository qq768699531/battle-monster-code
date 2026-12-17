extends Control

var window: Control:
	get: return get_node_or_null("Window")

## 野外服务页的共用关页生命周期。
##
## 原生这一族页各有自己的 `mKeyPressed` −16 分支与 `mRun` 相位 −4 收尾
## （`Field_Guild_List`／`Field_Item_List`／`Field_Item_Buy`／`Game_Monster_List` 等），
## 但三件事处处相同：关页只进一次、收拢动画播完才算关完、关完由宿主摘页（`closed`）。
## 所以本页只留三条路径：
## - `close()`：同一帧只走一次，`_closing` 同时是各页输入处理的前置守卫；
## - `_begin_close()`：默认播收拢动画（`Menu_win_Box4` 相位 −1…−4），原生瞬时关页的页覆盖成
##   `_finish_close()`；
## - `_on_window_finished()`：`transition_finished(false)` 后隐藏本页、复位标志并发 `closed`。

signal closed
## 转发窗口组件的开合/相位信号，子页仍可 `transition_finished.connect(...)`。
signal transition_finished(opened: bool)
signal phase_changed(phase: int)


## 窗口参数的转发属性（页面/测试仍按原窗口属性读写）。
var keep_previous: bool:
	get: return window.keep_previous
	set(value): window.keep_previous = value
var window_size: Vector2i:
	get: return window.window_size
	set(value): window.window_size = value
var header_height: int:
	get: return window.header_height
	set(value): window.header_height = value
var side_width: int:
	get: return window.side_width
	set(value): window.side_width = value
var content_follows_window: bool:
	get: return window.content_follows_window
	set(value): window.content_follows_window = value


## 关页已开始（也是输入处理的前置守卫）。
var _closing := false
var _after_close := Callable()

## 页面内容容器（页面根的直属子节点，运行期交给窗口内容区）。
var body: Control


func _ready() -> void:
	body = $Body
	window.set_content(body)
	window.transition_finished.connect(_on_window_finished)
	window.transition_finished.connect(transition_finished.emit)
	window.phase_changed.connect(phase_changed.emit)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_after_close = Callable()
		_closing = false


## 关页入口（原生 −16／CLR）。
func close() -> void:
	if _closing:
		return
	_closing = true
	_begin_close()


func closing() -> bool:
	return _closing


## 切页与关页共用播放器；目标动作只在完整收窗后执行。
func close_then(action: Callable) -> bool:
	if _closing or window.is_transitioning() or not action.is_valid():
		return false
	_closing = true
	_after_close = action
	window.close_window()
	return true


## 开始关页：播收拢动画，播完才走 `_on_window_finished(false)`。
func _begin_close() -> void:
	window.close_window()


## 收拢播完：`opened`（开窗结束）什么也不做；关窗走稳态收尾。
## 需要额外复位（提示行等）的页覆盖后先做自己的复位再 `super(opened)`。
func _on_window_finished(opened: bool) -> void:
	if opened:
		return
	if _after_close.is_valid():
		var action := _after_close
		_after_close = Callable()
		_call_after_close.call_deferred(action)
		return
	_finish_close()


func _call_after_close(action: Callable) -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		_closing = false
		return
	_closing = false
	action.call()


## 关页稳态：隐藏本页、复位标志、通知宿主摘页（瞬时关页也走这一条）。
func _finish_close() -> void:
	hide()
	_closing = false
	closed.emit()


func open_window() -> void:
	window.open_window()


func close_window() -> void:
	window.close_window()


func is_transitioning() -> bool:
	return window.is_transitioning()


func stop_transition() -> void:
	window.stop_transition()


func set_title(value: String) -> void:
	window.set_title(value)


func set_chrome_visible(value: bool) -> void:
	window.set_chrome_visible(value)
