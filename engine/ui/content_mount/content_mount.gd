extends RefCounted

## 在 UI 容器间替换动态内容；已有父节点时保留其层级，只对齐容器位置。
static func replace_content(container: Control, previous: Control, next: Control) -> Control:
	if is_instance_valid(previous):
		if previous.get_parent() == container:
			container.remove_child(previous)
		else:
			previous.hide()
	if next != null:
		if next.get_parent() == null:
			container.add_child(next)
			next.position = Vector2.ZERO
		else:
			next.global_position = container.global_position
	return next


## 关窗可能发生在控件自己的信号里。立即停止显示和处理，保留父级直到帧末。
static func retire(view: CanvasItem) -> void:
	view.hide()
	view.process_mode = Node.PROCESS_MODE_DISABLED
	view.queue_free()


## 按子节点枚举当前选项的容器，同帧重建时也只能看到新选项。
static func retire_option(view: Control) -> void:
	var host := view.get_parent()
	retire(view)
	host.remove_child(view)
	host.add_child(view, false, Node.INTERNAL_MODE_BACK)
