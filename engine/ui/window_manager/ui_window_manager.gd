extends Node
## 窗口与确认框的唯一管理者（autoload `UiWindows`）。
##
## 原生只有一套窗层：一帧里当前页 `Menu_win_Box4_DrawWindow`（窗口）与弹出框
## `Menu_win_Box2_DrawWindow`（确认框）各最多一扇；开窗前 `Field_Basic_Capture`／
## `Battle_info_Capture` 把整帧画面写成半透明黑 + 模糊的背景层（`MapRes.map_scratch_image`），
## 之后所有窗层每帧 `Map_Copy()` 都画同一张。重制里窗框仍由各页自己的 `WindowTransition`
## 场景承担，本管理器只做三件事：
##
## 1. **入栈／出栈**：动画窗口切换先完整收起旧窗、再展开新窗；普通窗口按宿主分槽，
##    确认框共用全局槽。关窗时窗层自己出栈，被保留的旧窗重新展开。
## 2. **背景层**：只要栈里还有可见的窗层，就把唯一的 `ScreenShade` 挂在**最底层那一扇的
##    紧下方**（同一个父节点、同 `z_index`、排在它前面），所以背景只压暗一次、也只模糊
##    到窗层下面的场景；确认框叠在窗口上时不会把窗口本身也糊掉。最后一扇收起才隐藏。
## 3. **冻结判据**：`any_open()` 给野外判断「现在该停住推进」。
##
## 旧窗层的去向由开窗方决定（`Previous`）：`DISMISS` 出栈，`KEEP_HIDDEN` 保留并在新窗
## 关闭完成后重新展开。无动画接口的静态窗仍按显隐管理，不人为增加动画。
## 等待中的实例不可见且不可接收输入；退出或取消时从队列移除，时钟只有场景播放器。

## 窗层种类：窗口（原生 Box4）与确认框（原生 Box2）。
enum Kind { WINDOW, DIALOG }
## 旧窗层的去向。
enum Previous {
	## 出栈，调用方负责释放。
	DISMISS,
	## 留在栈里并收起，本窗层出栈时恢复显示。
	KEEP_HIDDEN,
}

const SCREEN_SHADE_SCENE := preload("res://engine/ui/screen_shade/screen_shade.tscn")
## 逻辑分辨率：背景层按整屏铺，和 400×240 的窗口坐标系一致。
const LOGICAL_SIZE := Vector2(400, 240)
## 场景画布使用第 1 层，窗口与背景组件使用第 2 层；独立视口只读取场景层。
const SCENE_CANVAS_MASK := 1

## 入栈顺序（栈底在前）。`host` 记入栈时的父节点：出栈时窗层可能已经被换父或释放。
var _entries: Array[Dictionary] = []
## 各槽共用同一切换队列；确认框占全局槽，普通窗口按宿主分槽。
var _sequences: Dictionary = {}
var _grant: CanvasItem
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
## 抓帧结束后才展示背景，避免定格图尚未就绪时先显示空背景。
var _captures_in_flight := 0
## 背景层会话还开着：栈空过但没超过换页宽限期。换页时栈会瞬间变空（前一页收起、后一页入栈），
## 这期间要沿用同一张定格帧、不重新抓帧也不收背景层，否则会闪一帧「没有半透明模糊」。
var _session_open := false
## 会话收尾的取消计数：栈空了先等宽限期，期间有窗入栈就 +1 取消收尾。
var _session_epoch := 0
## 栈空后等这么久都没有新窗，才真收背景层并放掉定格帧。
const SESSION_GRACE_FRAMES := 2


## 显隐回调与 open_window() 共用准入，避免调用方先 show 时顶掉旧窗。
func request_open(layer: CanvasItem) -> bool:
	if layer == _grant:
		return true
	var key: Variant = _sequence_key(layer)
	if key == null:
		return true
	if _sequences.has(key):
		var sequence: Dictionary = _sequences[key]
		if sequence.owner.get_ref() == layer:
			return false
		for reference: WeakRef in sequence.waiting:
			if reference.get_ref() == layer:
				return false
		_queue_window(layer, sequence)
		return false
	if _index_of(layer) >= 0:
		return true
	var index := _sequence_current(layer)
	if index < 0 or bool(_entries[index].hidden):
		return true
	var old: CanvasItem = _entries[index].layer
	if old == layer or not old.has_method("close_window") or \
			not old.has_method("is_transitioning") or not old.has_signal("transition_finished"):
		return true
	var new_sequence := {"owner": weakref(old), "waiting": [], "entry": _entries[index]}
	_sequences[key] = new_sequence
	_queue_window(layer, new_sequence)
	_watch_window(key, old)
	return false


func _sequence_key(layer: CanvasItem) -> Variant:
	if int(layer.call("window_kind")) == Kind.DIALOG:
		return -1
	var host := layer.get_parent()
	if host == null:
		return null
	return host.get_instance_id()


func _sequence_current(layer: CanvasItem) -> int:
	var kind := int(layer.call("window_kind"))
	if kind == Kind.DIALOG:
		return _index_of(top(Kind.DIALOG))
	return _latest(kind, layer.get_parent())


func _queue_window(layer: CanvasItem, sequence: Dictionary) -> void:
	sequence.waiting.append(weakref(layer))
	layer.call("set_waiting", true)
	layer.hide()


func cancel_open(layer: CanvasItem) -> void:
	for sequence: Dictionary in _sequences.values():
		for index in range(sequence.waiting.size() - 1, -1, -1):
			var reference: WeakRef = sequence.waiting[index]
			if reference.get_ref() == layer:
				sequence.waiting.remove_at(index)
	layer.call("set_waiting", false)


func _watch_window(key: Variant, owner: CanvasItem) -> void:
	owner.connect("transition_finished", _window_finished.bind(key, owner))
	owner.tree_exited.connect(_window_exited.bind(key, owner))
	if not bool(owner.call("is_transitioning")):
		owner.call("close_window")


func _window_finished(opened: bool, key: Variant, owner: CanvasItem) -> void:
	if not _sequences.has(key):
		return
	var sequence: Dictionary = _sequences[key]
	if opened:
		if not sequence.waiting.is_empty():
			owner.call("close_window")
		else:
			_release_window(key, owner)
		return
	sequence.reopen = true
	_release_window(key, owner)


func _window_exited(key: Variant, owner: CanvasItem) -> void:
	_release_window(key, owner)


func _release_window(key: Variant, owner: CanvasItem) -> void:
	if not _sequences.has(key):
		return
	var sequence: Dictionary = _sequences[key]
	var finished := _window_finished.bind(key, owner)
	var exited := _window_exited.bind(key, owner)
	if is_instance_valid(owner):
		if owner.is_connected("transition_finished", finished):
			owner.disconnect("transition_finished", finished)
		if owner.tree_exited.is_connected(exited):
			owner.tree_exited.disconnect(exited)
	_open_next_window.call_deferred(key, weakref(owner), sequence)


func _open_next_window(key: Variant, reference: WeakRef, sequence: Dictionary) -> void:
	if not _sequences.has(key) or _sequences[key] != sequence:
		return
	var owner := reference.get_ref() as CanvasItem
	while not sequence.waiting.is_empty():
		var pending: WeakRef = sequence.waiting.pop_front()
		var layer := pending.get_ref() as CanvasItem
		if layer == null or not layer.is_inside_tree() or layer.is_queued_for_deletion():
			continue
		layer.call("set_waiting", false)
		if _sequence_key(layer) != key:
			continue
		var host := layer.get_parent() as CanvasItem
		if host != null and not host.is_visible_in_tree():
			continue
		if int(layer.call("window_previous")) == Previous.KEEP_HIDDEN and \
				is_instance_valid(owner) and owner.is_inside_tree() and \
				owner.get_parent() == layer.get_parent():
			var entry: Dictionary = sequence.entry
			entry.hidden = true
			_entries.append(entry)
			_hide_by_manager(entry)
		_sequences.erase(key)
		_grant = layer
		layer.call("open_window")
		_grant = null
		for queued: WeakRef in sequence.waiting:
			var next := queued.get_ref() as CanvasItem
			if is_instance_valid(next) and next.is_inside_tree():
				request_open(next)
		return
	_sequences.erase(key)
	if sequence.get("reopen", false) and is_instance_valid(owner) and owner.is_inside_tree() \
			and owner.is_visible_in_tree():
		_grant = owner
		owner.call("open_window")
		_grant = null


## 窗口自己状态变了（可见性／开合相位）就调它同步一次：开着的入栈，关掉的出栈。
## 管理器只认窗口的契约方法 `window_open()`／`window_kind()`／`window_previous()`，不认具体窗类；
## 外面（宿主页、调用方）不需要也不应该手工登记窗口。
func sync(window: CanvasItem) -> void:
	if window == null or not is_instance_valid(window) or not window.is_inside_tree():
		return
	if bool(window.call("window_open")):
		if window.has_method("set_waiting") and not request_open(window):
			return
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
		var older: CanvasItem = _entries[latest].layer
		if not _sequences.has(_sequence_key(layer)) and is_instance_valid(older):
			if layer.has_signal("transition_finished") and layer.is_visible_in_tree() and \
					layer.has_method("is_transitioning") and bool(layer.call("is_transitioning")):
				layer.connect("transition_finished", _restore_window.bind(older), CONNECT_ONE_SHOT)
			else:
				_restore_window(false, older)
	_sync_shade()


func _restore_window(opened: bool, older: CanvasItem) -> void:
	if opened or not is_instance_valid(older) or not older.is_inside_tree():
		return
	var index := _index_of(older)
	if index < 0 or not bool(_entries[index].hidden):
		return
	_entries[index].hidden = false
	if older.has_method("open_window"):
		older.call("open_window")
	else:
		older.show()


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
	if image == null or image.is_empty():
		push_error("窗口背景抓帧为空，无法设置定格背景。")
		return
	_background = image
	_last_background = image
	if _shade != null and is_instance_valid(_shade):
		_shade.set_snapshot(_background)


## 窗层会话的第一扇窗：等宿主把 HUD 收起后，通过独立视口抓取场景画布。
## 抓到的图就是原生 `Field_Basic_Capture` 写进 `MapRes.map_scratch_image` 的那一张
## （`Map_Draw` + `Object_procDRAW`，不含 HUD、也不含窗本身）；之后同一会话里的子窗都画
## 这一张，背景完全静止。窗口与遮罩的画布位不在视口掩码里，独立 CanvasLayer 也不共享，
## 因此不需要在抓帧时更改窗口、交互、提示或点击反馈的绘制状态。
func _begin_window_session(layer: CanvasItem) -> void:
	if layer == null:
		return
	if layer.has_method("window_reuses_background") and layer.call("window_reuses_background"):
		if _last_background == null:
			push_error("窗口要求复用背景，但没有先前的定格背景。")
			return
		_session_open = true
		_background = _last_background
		_sync_shade()
		return
	_captures_in_flight += 1
	_session_open = true
	# process_frame 在宿主的 _process 之前发出，视口仍可能保留带 HUD 的上一帧。
	# 先留出完整的逻辑更新，再等这一帧实际画完。
	var viewport := layer.get_viewport()
	var capture_viewport := SubViewport.new()
	capture_viewport.disable_3d = true
	add_child(capture_viewport)
	capture_viewport.world_2d = viewport.world_2d
	capture_viewport.canvas_cull_mask = SCENE_CANVAS_MASK
	capture_viewport.size = Vector2i(viewport.get_visible_rect().size)
	capture_viewport.canvas_transform = viewport.canvas_transform
	capture_viewport.global_canvas_transform = viewport.global_canvas_transform
	capture_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := capture_viewport.get_texture().get_image()
	capture_viewport.queue_free()
	set_background(image)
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
	var key: Variant = _sequence_key(layer)
	if _sequences.has(key) and not layer.is_visible_in_tree() and not _manager_hidden.has(layer):
		var sequence: Dictionary = _sequences[key]
		if sequence.owner.get_ref() == layer:
			_release_window(key, layer)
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
		# 定格图就绪后再展示背景层。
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
