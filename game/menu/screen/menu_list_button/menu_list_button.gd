extends Button
## 列表按钮：标题由页面在实例根上声明（`caption`），页面不写组件内部的 `Caption`。

@export var caption := ""

@onready var _caption: Node = $Caption


func _ready() -> void:
	if not caption.is_empty():
		_caption.set("text", caption)
