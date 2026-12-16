extends Node
## 窗口与确认框的唯一管理者（autoload `UiWindows`）。
##
## 原生只有一套窗层：一帧里当前页 `Menu_win_Box4_DrawWindow`（窗口）与弹出框
## `Menu_win_Box2_DrawWindow`（确认框）各最多一扇；开窗前 `Field_Basic_Capture`／
## `Battle_info_Capture` 把整帧画面写成半透明黑 + 模糊的背景层（`MapRes.map_scratch_image`），
## 之后所有窗层每帧 `Map_Copy()` 都画同一张。重制里窗框仍由各页自己的 `WindowTransition`
## 场景承担，本管理器只做三件事：
##
## 1. **入栈／出栈**：同一宿主（窗层的 `get_parent()`）同一类（`Kind`）里只允许一扇可见，
##    后入栈的把先入栈的顶掉；关窗时窗层自己出栈，栈顶若是被收起的那一扇就恢复它。
## 2. **背景层**：只要栈里还有可见的窗层，就把唯一的 `ScreenShade` 挂在**最底层那一扇的
##    紧下方**（同一个父节点、同 `z_index`、排在它前面），所以背景只压暗一次、也只模糊
##    到窗层下面的场景；确认框叠在窗口上时不会把窗口本身也糊掉。最后一扇收起才隐藏。
## 3. **冻结判据**：`any_open()` 给野外判断「现在该停住推进」。
##
## 旧窗层的去向由开窗方决定（`Previous`）：`DISMISS` 是出栈（管理器把它收起，调用方自己
## 关窗／释放），`KEEP_HIDDEN` 是留在栈里先收起，本窗关掉后自动恢复显示。`WindowTransition`
## 用 `keep_previous` 声明，默认出栈——与原生「一页换一页」一致；菜单收起 `Frame` 后开二级
## 选择窗那一类「旧的还要回来」的页面才用 `KEEP_HIDDEN`。
## Box2 独占全局提示槽：新实例等待旧实例完成开窗与收窗并发出结束信号，才开始开窗。
## 等待中的实例不可见且不可接收输入；退出或取消时从队列移除，不改动普通窗口的栈规则。

## 窗层种类：窗口（原生 Box4）与确认框（原生 Box2）。
enum Kind { WINDOW, DIALOG }
## 旧窗层的去向。
enum Previous {
	## 出栈：管理器把旧窗层收起并停止追踪，调用方负责关窗／释放。
	DISMISS,
	## 留在栈里并收起，本窗层出栈时恢复显示。
	KEEP_HIDDEN,
}

const SCREEN_SHADE_SCENE := preload("res://engine/ui/screen_shade/screen_shade.tscn")
## 逻辑分辨率：背景层按整屏铺，和 400×240 的窗口坐标系一致。
const LOGICAL_SIZE := Vector2(400, 240)

## 入栈顺序（栈底在前）。`host` 记入栈时的父节点：出栈时窗层可能已经被换父或释放。
var _entries: Array[Dictionary] = []
var _waiting_dialogs: Array[WeakRef] = []
var _dialog_owner: WeakRef
var _dialog_grant: CanvasItem
## 管理器自己收起的窗层：紧随其后的 `visibility_changed` 不算调用方关窗。
var _manager_hidden: Array[CanvasItem] = []
## 整个栈共用的背景层；最后一扇窗层收起后保留实例、只隐藏，下次开窗接着用。
var _shade: ScreenShade
## 背景层挂载会动树（reparent／move_child），不能在可见性传播、节点进出树的途中做，统一推到空闲帧。
var _shade_queued := false
## 开窗那一刻定格的整帧（原生 `Field_Basic_Capture` 写 `MapRes.map_scratch_image`）：
## 栈空时第一扇窗层入栈后、绘制前抓一次，同一栈里的子窗（确认框、二级页）都复用它；
## 栈空了才放掉，下一次开窗重新抓。
var _background: Image
## 原版 MapRes.map_scratch_image 在关窗后仍存在，进化演出会复用上一张。
var _last_background: Image
## 正在抓帧的会话数。抓帧期间背景层必须保持不画：快照要的是窗层下面的原始画面，
## 背景层自己要是也被抓进去，画快照时就会再压暗一次（两次各压 50% ≈ 只余四分之一亮度），
## 看起来就是「不透明黑」而不是半透明模糊。
var _captures_in_flight := 0
## 背景层会话还开着：栈空过但没超过换页宽限期。换页时栈会瞬间变空（前一页收起、后一页入栈），
## 这期间要沿用同一张定格帧、不重新抓帧也不收背景层，否则会闪一帧「没有半透明模糊」。
var _session_open := false
## 会话收尾的取消计数：栈空了先等宽限期，期间有窗入栈就 +1 取消收尾。
var _session_epoch := 0
## 栈空后等这么久都没有新窗，才真收背景层并放掉定格帧。
const SESSION_GRACE_FRAMES := 2


## 窗口在真正展示前请求提示槽，避免先 show 导致旧窗被同步隐藏。
func request_dialog_open(layer: CanvasItem) -> bool:
	_prune_dialog_queue()
	if layer == _dialog_grant:
		return true
	if _waiting_dialog_index(layer) >= 0:
		return false
	var current := top(Kind.DIALOG)
	if _dialog_owner == null and _waiting_dialogs.is_empty() and (current == null or current == layer):
		return true
	_waiting_dialogs.append(weakref(layer))
	layer.call("set_dialog_waiting", true)
	layer.hide()
	if _dialog_owner == null and current != null:
		_watch_dialog(current)
	elif _dialog_owner == null:
		_open_next_dialog.call_deferred()
	return false


func cancel_dialog_open(layer: CanvasItem) -> void:
	var index := _waiting_dialog_index(layer)
	if index >= 0:
		_waiting_dialogs.remove_at(index)
		layer.call("set_dialog_waiting", false)


func _waiting_dialog_index(layer: CanvasItem) -> int:
	for index in _waiting_dialogs.size():
		if _waiting_dialogs[index].get_ref() == layer:
			return index
	return -1


func _prune_dialog_queue() -> void:
	for index in range(_waiting_dialogs.size() - 1, -1, -1):
		var layer := _waiting_dialogs[index].get_ref() as CanvasItem
		if layer == null or not layer.is_inside_tree() or layer.is_queued_for_deletion():
			_waiting_dialogs.remove_at(index)
	if _dialog_owner != null and _dialog_owner.get_ref() == null:
		_dialog_owner = null


func _watch_dialog(layer: CanvasItem) -> void:
	_dialog_owner = weakref(layer)
	layer.connect("transition_finished", _dialog_finished)
	layer.tree_exited.connect(_dialog_exited)
	if not bool(layer.call("is_transitioning")):
		layer.call("close_window")


func _dialog_finished(opened: bool) -> void:
	var owner: CanvasItem = null
	if _dialog_owner != null:
		owner = _dialog_owner.get_ref() as CanvasItem
	if owner == null:
		return
	if opened:
		if not _waiting_dialogs.is_empty():
			owner.call("close_window")
		else:
			_release_dialog()
	else:
		_release_dialog()


func _dialog_exited() -> void:
	_release_dialog()


func _release_dialog() -> void:
	var previous: CanvasItem = null
	if _dialog_owner != null:
		previous = _dialog_owner.get_ref() as CanvasItem
	_dialog_owner = null
	if is_instance_valid(previous):
		if previous.is_connected("transition_finished", _dialog_finished):
			previous.disconnect("transition_finished", _dialog_finished)
		if previous.tree_exited.is_connected(_dialog_exited):
			previous.tree_exited.disconnect(_dialog_exited)
	_open_next_dialog.call_deferred()


func _open_next_dialog() -> void:
	_prune_dialog_queue()
	if _dialog_owner != null:
		return
	while not _waiting_dialogs.is_empty():
		var reference: WeakRef = _waiting_dialogs.pop_front()
		var layer := reference.get_ref() as CanvasItem
		if layer == null or not layer.is_inside_tree():
			continue
		layer.call("set_dialog_waiting", false)
		var parent := layer.get_parent() as CanvasItem
		if parent != null and not parent.is_visible_in_tree():
			continue
		_dialog_grant = layer
		layer.call("open_window")
		_dialog_grant = null
		if not _waiting_dialogs.is_empty() and is_instance_valid(layer):
			_watch_dialog(layer)
		return


## 窗口自己状态变了（可见性／开合相位）就调它同步一次：开着的入栈，关掉的出栈。
## 管理器只认窗口的契约方法 `window_open()`／`window_kind()`／`window_previous()`，不认具体窗类；
## 外面（宿主页、调用方）不需要也不应该手工登记窗口。
func sync(window: CanvasItem) -> void:
	if window == null or not is_instance_valid(window) or not window.is_inside_tree():
		return
	if bool(window.call("window_open")):
		_push(window, int(window.call("window_kind")), int(window.call("window_previous")))
	else:
		_pop(window)


## 窗层入栈。同一宿主同一类里已经有一扇时按 `previous` 收起它，再让 `layer` 成为新的栈顶。
## 重复入栈同一层只刷新背景（页面重开动画时不该再顶掉自己）。只由 `sync()` 调用。
func _push(layer: CanvasItem, kind: Kind, previous: Previous) -> bool:
	if layer == null or not is_instance_valid(layer):
		return false
	if _index_of(layer) >= 0:
		_sync_shade()
		return false
	var session_start := _entries.is_empty()
	var host := layer.get_parent()
	_supersede(host, kind, previous)
	_entries.append({"layer": layer, "host": host, "kind": kind, "hidden": false})
	# 窗层自己变可见／不可见都要回流：可见时补挂背景层（宿主可能晚一帧才 show 整页），
	# 不可见时（关窗动画播完、整页被宿主收起）就是出栈信号。
	var on_visibility := _on_visibility_changed.bind(layer)
	if not layer.visibility_changed.is_connected(on_visibility):
		layer.visibility_changed.connect(on_visibility)
	var on_exit_tree := _on_tree_exited.bind(layer)
	if not layer.tree_exited.is_connected(on_exit_tree):
		layer.tree_exited.connect(on_exit_tree)
	if session_start:
		if _session_open:
			_sync_shade()
		else:
			_begin_window_session(layer)
	else:
		_sync_shade()
	return true


## 窗层出栈：若它当时是该宿主该类的栈顶，栈里剩下的最新一扇（被 `KEEP_HIDDEN` 收起的）
## 恢复显示，再把背景层挪到新的最底层下面。只由 `sync()` 与树/可见性回流调用。
func _pop(layer: CanvasItem) -> void:
	# 管理器自己收起的那一扇：它的可见性变化不算关窗，不能把自己从栈里摘掉。
	if _manager_hidden.has(layer):
		return
	var index := _index_of(layer)
	if index < 0:
		return
	var entry: Dictionary = _entries[index]
	_entries.remove_at(index)
	if bool(entry.hidden):
		# 被收起的那一扇只是离开栈，不是关窗：不再有「恢复旧的」这回事。
		_sync_shade()
		return
	var latest := _latest(int(entry.kind), entry.host)
	if latest >= 0 and bool(_entries[latest].hidden):
		_entries[latest].hidden = false
		var older: CanvasItem = _entries[latest].layer
		if is_instance_valid(older):
			older.show()
	_sync_shade()


## 该类当前可见的栈顶（`KEEP_HIDDEN` 收起的层不算）。
func top(kind: Kind) -> CanvasItem:
	var found: CanvasItem = null
	for entry: Dictionary in _entries:
		if int(entry.kind) == int(kind) and not bool(entry.hidden):
			found = entry.layer
	return found


## 页脚快捷键按实际窗层可见性准入；确认框盖住窗口时不能触发下层动作。
func footer_available(slot: int) -> bool:
	if top(Kind.DIALOG) != null:
		return false
	var window := top(Kind.WINDOW)
	return window != null and window.has_method("footer_available") and \
		bool(window.call("footer_available", slot))


## 当前是否还有可见的窗口／确认框（野外据此停住推进）。
func any_open() -> bool:
	for entry: Dictionary in _entries:
		var layer: CanvasItem = entry.layer
		if is_instance_valid(layer) and layer.is_visible_in_tree():
			return true
	return false


## 整个栈共用的背景层；还没建过或已被宿主释放时为 null。
func shade() -> ScreenShade:
	if _shade != null and is_instance_valid(_shade):
		return _shade
	return null


## 当前定格的整帧；不在窗层会话里时为 null。
func background() -> Image:
	return _background


func last_background() -> Image:
	return _last_background


## 换掉定格的整帧并立刻让背景层改用它（抓帧器与用例的入口）。
func set_background(image: Image) -> void:
	var valid_image: Image = null
	if image != null and not image.is_empty() and not _is_blank(image):
		valid_image = image
	_background = valid_image
	if _background != null:
		_last_background = _background
	if _shade != null and is_instance_valid(_shade):
		_shade.set_snapshot(_background)


## 抓帧可能撞上「场景还没画出来」的那一帧（战斗结算、切场景时都遇到过）：
## 全黑快照画出来就是整屏黑。这种快照宁可不存，让 `ScreenShade` 退回实时采样——
## 至少能看到半透明模糊的场景，而不是黑色盖住一切。
func _is_blank(image: Image) -> bool:
	var step_x: int = maxi(1, image.get_width() / 8)
	var step_y: int = maxi(1, image.get_height() / 8)
	var samples := 0
	for y in range(0, image.get_height(), step_y):
		for x in range(0, image.get_width(), step_x):
			var color := image.get_pixel(x, y)
			# 只看颜色深浅，不看 alpha：视口抓帧是不透明的（alpha 恒为 1），
			# 把 alpha 算进来会让任何一张全黑帧都不算 blank，检查形同虚设。
			if color.r > 0.03 or color.g > 0.03 or color.b > 0.03:
				return false
			samples += 1
	return samples > 0


## 窗层会话的第一扇窗：先让它在这一帧里不画，等宿主把 HUD 收起后抓一整帧，再把窗层放出来。
## 抓到的图就是原生 `Field_Basic_Capture` 写进 `MapRes.map_scratch_image` 的那一张
## （`Map_Draw` + `Object_procDRAW`，不含 HUD、也不含窗本身）；之后同一会话里的子窗都画
## 这一张，背景完全静止。抓帧必须在「窗层出现前」完成：实时采样屏幕纹理
## 独立视口共享场景画布，只捕获窗口以下的画面；交互、提示和点击反馈各自位于 CanvasLayer，
## 不参与快照，也不需要为抓帧改变这些层的可见性。
func _begin_window_session(layer: CanvasItem) -> void:
	if layer == null:
		return
	if layer.has_method("window_reuses_background") and layer.call("window_reuses_background"):
		_session_open = true
		_background = _last_background
		_sync_shade()
		return
	# 这一帧先不把窗层画进去：只关绘制、不改可见性，`any_open()` 与页面状态都不受影响。
	# 背景层同样不能画：上一会话刚收起时它的隐藏还排在空中帧里，不先压住就会连自己
	# 一起被抓进快照（叠两次压暗 = 近黑不透明），`_apply_shade` 在抓帧期间也不再放它出来。
	_captures_in_flight += 1
	_session_open = true
	if _shade != null and is_instance_valid(_shade):
		_shade.hide()
	# 只改 modulate.a、不改可见性：`any_open()` 与页面状态照旧，宿主这一帧照常收 HUD。
	layer.modulate.a = 0.0
	# process_frame 在宿主的 _process 之前发出，视口仍可能保留带 HUD 的上一帧。
	# 先留出完整的逻辑更新，再等这一帧实际画完；读取纹理后才能恢复窗层与背景层。
	var viewport := layer.get_viewport()
	var capture_viewport := SubViewport.new()
	capture_viewport.disable_3d = true
	add_child(capture_viewport)
	capture_viewport.world_2d = viewport.world_2d
	capture_viewport.size = Vector2i(viewport.get_visible_rect().size)
	capture_viewport.canvas_transform = viewport.canvas_transform
	capture_viewport.global_canvas_transform = viewport.global_canvas_transform
	capture_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := capture_viewport.get_texture().get_image()
	capture_viewport.queue_free()
	set_background(image)
	if is_instance_valid(layer):
		layer.modulate.a = 1.0
	_captures_in_flight -= 1
	_sync_shade()


## 栈空了先推一拍再决定：等 `SESSION_GRACE_FRAMES` 帧都没有新窗入栈，才收背景层并放掉
## 定格帧（下一场重新抓）。期间有任何窗入栈都会 +1 `_session_epoch` 取消这次收尾。
func _maybe_end_session() -> void:
	_session_epoch += 1
	var epoch := _session_epoch
	for _frame in SESSION_GRACE_FRAMES:
		await get_tree().process_frame
		if epoch != _session_epoch:
			return
	if _bottom_layer() != null:
		return
	_session_open = false
	_background = null
	if _shade != null and is_instance_valid(_shade):
		_shade.hide()


## 入栈顺序的快照（栈底在前），测试与诊断用。
func entries() -> Array:
	return _entries.duplicate()


## 一扇新窗层要进来：同宿主同类的旧窗层按 `previous` 收起。
func _supersede(host: Node, kind: Kind, previous: Previous) -> void:
	for index in range(_entries.size() - 1, -1, -1):
		var entry: Dictionary = _entries[index]
		if entry.host != host or int(entry.kind) != int(kind):
			continue
		if previous == Previous.DISMISS:
			_entries.remove_at(index)
		_hide_by_manager(entry)


## 管理器收回一扇窗层的可见性。`_manager_hidden` 只在这一帧生效：随后的
## `visibility_changed` 由 `_on_visibility_changed` 忽略，不会把它当成关窗。
func _hide_by_manager(entry: Dictionary) -> void:
	var layer: CanvasItem = entry.layer
	entry.hidden = true
	if not is_instance_valid(layer) or not layer.visible:
		return
	_manager_hidden.append(layer)
	layer.hide()
	_manager_hidden.erase(layer)


func _on_visibility_changed(layer: CanvasItem) -> void:
	if _dialog_owner != null and layer == _dialog_owner.get_ref() and not layer.is_visible_in_tree():
		_release_dialog()
	if _index_of(layer) < 0 or _manager_hidden.has(layer):
		return
	if is_instance_valid(layer) and not layer.is_visible_in_tree():
		_pop(layer)
	else:
		_sync_shade()


func _on_tree_exited(layer: CanvasItem) -> void:
	_pop(layer)


## 背景层：可见时挂在最底层那一扇窗层的紧下方，没有窗层就隐藏。
func _sync_shade() -> void:
	if _shade_queued:
		return
	_shade_queued = true
	_apply_shade.call_deferred()


func _apply_shade() -> void:
	_shade_queued = false
	if _captures_in_flight > 0:
		# 抓帧这一帧不能出现背景层（见 `_begin_window_session`）；抓完会再 `_sync_shade()`。
		return
	var bottom := _bottom_layer()
	if bottom == null:
		# 栈空了先别收：同一帧／下一帧可能马上又有窗入栈（换页），等宽限期再决定。
		# 会话还开着就推迟收尾，而不是先把背景层藏掉。
		if _session_open:
			# 宽限期内可能马上又有窗入栈，不能先收。
			_maybe_end_session()
		return
	var shade_instance := _ensure_shade(bottom.get_parent())
	_mount_under(shade_instance, bottom)
	# 每次挂载都补一次定格图：背景层隐藏时自己会把它放掉（`ScreenShade` 的可见性回流）。
	shade_instance.set_snapshot(_background)
	shade_instance.show()


## 最底层的可见窗层：按有效 `z_index` 取最小，同值取先入栈的（树序＝绘制序）。
func _bottom_layer() -> CanvasItem:
	var bottom: CanvasItem = null
	var bottom_z := 0
	for entry: Dictionary in _entries:
		var layer: CanvasItem = entry.layer
		if not is_instance_valid(layer) or not layer.is_visible_in_tree():
			continue
		var z := _effective_z(layer)
		if bottom == null or z < bottom_z:
			bottom = layer
			bottom_z = z
	return bottom


## 绝对 `z_index`：`z_as_relative` 的层把祖先的 `z_index` 累加进来，才能跨宿主比较。
func _effective_z(layer: CanvasItem) -> int:
	var z := 0
	var node: Node = layer
	while node is CanvasItem:
		var item := node as CanvasItem
		z += item.z_index
		if not item.z_as_relative:
			break
		node = node.get_parent()
	return z


func _ensure_shade(parent: Node) -> ScreenShade:
	if _shade != null and is_instance_valid(_shade) and _shade.get_parent() != parent:
		_shade.hide()
		_shade.queue_free()
		_shade = null
	if _shade == null or not is_instance_valid(_shade):
		_shade = SCREEN_SHADE_SCENE.instantiate()
		parent.add_child(_shade)
	return _shade


## 把背景层摆到 `layer` 前面一格：同父节点、同 `z_index`，所以它压住窗层下面的场景，
## 又不会盖住窗层本身；确认框是窗层的子节点时也仍然在这张背景之上。
func _mount_under(shade_instance: ScreenShade, layer: CanvasItem) -> void:
	var parent := layer.get_parent()
	if parent == null:
		return
	# 先挪到末尾，再插到窗层前面；否则从窗层前面往同一位挪会把它推到窗层之后。
	parent.move_child(shade_instance, parent.get_child_count() - 1)
	parent.move_child(shade_instance, layer.get_index())
	shade_instance.z_index = layer.z_index
	shade_instance.z_as_relative = layer.z_as_relative
	# 背景层固定铺满 400×240 逻辑屏幕，不跟父矩形走：图鉴的 `Book` 根节点没有尺寸，
	# 按父矩形铺会得到 0×0。
	shade_instance.set_anchors_preset(Control.PRESET_TOP_LEFT)
	shade_instance.size = LOGICAL_SIZE
	shade_instance.global_position = Vector2.ZERO


func _index_of(layer: CanvasItem) -> int:
	for index in range(_entries.size()):
		if _entries[index].layer == layer:
			return index
	return -1


## 同一宿主同一类里最后入栈的一层（可能已被 `KEEP_HIDDEN` 收起）。
func _latest(kind: int, host: Node) -> int:
	var found := -1
	for index in range(_entries.size()):
		if int(_entries[index].kind) == kind and _entries[index].host == host:
			found = index
	return found
