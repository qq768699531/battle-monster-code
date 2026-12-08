extends Node2D
## 以屏幕坐标裁剪的水平色带光柱。调用方提供帧配置、原点与方向；
## 本组件不认识物种，也不持有时钟。外侧四对色带与中心色带由资源分别指定。
## 有 ANI 末端色带时，按覆盖方向与色带高度识别最近的连接边，共用其纵向锚点；
## 原生光柱可以覆盖末端贴图的一部分，不要求两者边缘恰好重合。
## 没有贴图末端的纯程序光柱仍使用原版坐标参数。
## 资源可用 requires_endcap 将显隐交给端点的动画轨道，避免关键帧边界上
## 浮点帧索引尚未进位、端点却已关闭时多画一帧；未声明的程序光柱不受影响。

var _rectangles: Array[Dictionary] = []


func present(profiles: Array, origin: Vector2, to_left: bool, viewport_width: float,
		endcaps: Array[Rect2] = []) -> void:
	_rectangles.clear()
	for profile: Dictionary in profiles:
		var start: float
		var end: float
		if to_left:
			start = -origin.x
			end = -float(profile.x)
		else:
			start = float(profile.x)
			end = viewport_width - origin.x
		if end <= start:
			continue
		var top := -1.0 - float(profile.y)
		var attachment_x := float(profile.x)
		if to_left:
			attachment_x = -float(profile.x)
		var attachment_distance := INF
		for cap: Rect2 in endcaps:
			if cap.end.x < start or cap.position.x > end \
					or not is_equal_approx(cap.size.y, float(profile.height)):
				continue
			var edge := cap.end.x
			if to_left:
				edge = cap.position.x
			var distance := absf(edge - attachment_x)
			if distance < attachment_distance:
				attachment_distance = distance
				top = cap.position.y
		if bool(profile.get("requires_endcap", false)) and is_inf(attachment_distance):
			continue
		var bottom := top + float(profile.height)
		for band in range(4):
			var height := float(profile.bands[band])
			if height > 0:
				_add_rect(Rect2(start, top, end - start, height), int(profile.colors[band]))
				_add_rect(Rect2(start, bottom - height, end - start, height),
					int(profile.colors[band]))
			top += height
			bottom -= height
		if bottom > top:
			_add_rect(Rect2(start, top, end - start, bottom - top), int(profile.colors[4]))
	queue_redraw()


func rectangles() -> Array[Dictionary]:
	return _rectangles.duplicate()


func _add_rect(rect: Rect2, rgb: int) -> void:
	_rectangles.append({"rect": rect, "color": Color.hex(((rgb & 0xFFFFFF) << 8) | 0xFF)})


func _draw() -> void:
	for fill: Dictionary in _rectangles:
		draw_rect(fill.rect, fill.color)
