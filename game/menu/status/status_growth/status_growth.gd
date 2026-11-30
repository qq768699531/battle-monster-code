extends Control

## 成长行组件（原生 `Menu_Attr` 的行）：属性图标、进度标记、填充条与等级数字。
## 页面只通过方法配置，不再访问实例内部节点。

func set_attribute(texture: Texture2D) -> void:
	$Attribute.texture = texture


func set_marker(texture: Texture2D) -> void:
	$Marker.texture = texture


func set_fill(width: float) -> void:
	$Fill.size = Vector2(width, $Fill.size.y)


func present_number(assets: Node, value: Variant) -> void:
	var number: Control = $Number
	number.visible = value is int and value >= 0 and str(value).length() <= 20
	if not number.visible:
		return
	if not number.configure(assets):
		push_error("Native status number texture is unavailable.")
		number.hide()
		return
	number.present(str(value))
	for glyph: Control in number.get_node("Glyphs").get_children():
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
