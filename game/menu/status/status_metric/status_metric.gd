extends Panel

## 状态指标组件（原生 `status_metric`）：图标 + 数值。页面只通过参数/方法配置，
## 不再往实例内部覆盖 `Icon`/`Number`。

@export var icon_texture: Texture2D


func _ready() -> void:
	if icon_texture != null:
		$Icon.texture = icon_texture


func set_value(text: String) -> void:
	$Number.present(text)


## 带「未知」占位切换的完整呈现：有值时显示数值、隐藏 Unknown；无值给占位文本。
func present_text(text: String) -> void:
	$Unknown.hide()
	$Number.show()
	$Number.present(text)
