extends Control
## 消息确认按钮（44×16，水平居中于分隔线下方）。
## 数字仍在编辑时，选中的确认键用灰底而不是活动焦点的橙底。


func present(text: String, selected: bool, active := true) -> void:
	$Highlight.visible = selected
	$Highlight.background_color = Color("#FF9200") if active else Color("#808080")
	$Caption.text = text
	$Caption.color = Color.BLACK if selected else Color("#808080")
