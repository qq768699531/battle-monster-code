@tool
extends Control

func _get_minimum_size() -> Vector2:
	var size: Vector2 = get_parent().call("minimum_window_size")
	return size


## 遮罩只限制子节点绘制，不改变内容布局或层级。
var clip_inset := 0.0:
	set(value):
		clip_inset = value
		clip_contents = value <= 0.0
		if value > 0.0:
			clip_children = CanvasItem.CLIP_CHILDREN_ONLY
		else:
			clip_children = CanvasItem.CLIP_CHILDREN_DISABLED
		set_process(value > 0.0)
		refresh_mask_alpha()
		queue_redraw()


func _ready() -> void:
	set_process(clip_inset > 0.0)


func _process(_delta: float) -> void:
	refresh_mask_alpha()


## 遮罩自身不应再叠加一次祖先和内容节点的透明度。
func refresh_mask_alpha() -> void:
	if clip_inset <= 0.0:
		self_modulate.a = 1.0
		return
	var alpha := modulate.a
	var parent := get_parent()
	while parent is CanvasItem:
		alpha *= parent.modulate.a
		if parent.top_level:
			break
		parent = parent.get_parent()
	if alpha > 0.0:
		self_modulate.a = 1.0 / alpha
	else:
		self_modulate.a = 1.0


func _draw() -> void:
	if clip_inset > 0.0:
		var inset := Vector2(clip_inset, clip_inset)
		draw_rect(Rect2(inset, (size - inset * 2.0).max(Vector2.ZERO)), Color.WHITE)
