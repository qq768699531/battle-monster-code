extends Control
## 消息确认按钮（44×16，水平居中于分隔线下方）。
## 数字仍在编辑时，选中的确认键用灰底而不是活动焦点的橙底。


func present(text: String, selected: bool, active := true) -> void:
	$Highlight.visible = selected
	if active:
		$Highlight.background_color = Color("#FF9200")
	else:
		$Highlight.background_color = Color("#808080")
	$Caption.text = text
	if selected:
		$Caption.color = Color.BLACK
	else:
		$Caption.color = Color("#808080")
