extends Node
## 固定设计视口的逻辑尺寸、内容定位及坐标转换统一由本单例提供。

func logical_size() -> Vector2:
	return get_viewport().get_visible_rect().size


func design_size() -> Vector2:
	return Vector2(ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height"))


func centered_offset() -> Vector2:
	return (logical_size() - design_size()) * 0.5


## 按指定边角或中心定位设计区域，不改变控件尺寸。
func aligned_offset(rect: Rect2, alignment: Vector2) -> Vector2:
	return rect.position + (rect.size - design_size()) * alignment


func corner_offset(rect: Rect2, design_point: Vector2) -> Vector2:
	var center := design_size() * 0.5
	var alignment := Vector2.ZERO
	if design_point.x >= center.x:
		alignment.x = 1.0
	if design_point.y >= center.y:
		alignment.y = 1.0
	return aligned_offset(rect, alignment)


func snapshot_logical_size(image: Image) -> Vector2:
	var pixels := Vector2(image.get_size())
	var design := design_size()
	return pixels / minf(pixels.x / design.x, pixels.y / design.y)


func viewport_to_local(item: CanvasItem, point: Vector2) -> Vector2:
	return item.get_global_transform().affine_inverse() * point


func local_to_viewport(item: CanvasItem, point: Vector2) -> Vector2:
	return item.get_global_transform() * point


func visible_rect_in(item: CanvasItem) -> Rect2:
	return item.get_global_transform().affine_inverse() * item.get_viewport_rect()
