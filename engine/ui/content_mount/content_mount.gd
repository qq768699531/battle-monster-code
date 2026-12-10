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
