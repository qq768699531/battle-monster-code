extends Panel

## 状态指标组件（原生 `status_metric`）：图标 + 数值。
## 节点引用用类型化 @onready 成员；脚本不出现 get_node。

@export var icon_texture: Texture2D
## 无值时 `Unknown` 的占位文案；页面在根节点声明（如 `--/--`），不写组件内部。
@export var unknown_text := "--"
@onready var icon: TextureRect = $Icon
@onready var number: Control = $Number
@onready var unknown: Control = $Unknown


func _ready() -> void:
	if icon_texture != null:
		icon.texture = icon_texture
	unknown.set("text", unknown_text)


func set_value(text: String) -> void:
	number.present(text)


## 带「未知」占位切换的完整呈现：有值时显示数值、隐藏 Unknown；无值给占位文本。
func present_text(text: String) -> void:
	unknown.hide()
	number.show()
	number.present(text)
