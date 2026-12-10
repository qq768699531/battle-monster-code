extends Control
## 带可替换内容和右侧图标／数字的列表行；业务数据由调用方准备。

const ContentMount = preload("res://engine/ui/content_mount/content_mount.gd")

@export var sender_icon: Texture2D
@onready var _background: Control = $Background
@onready var _content: Control = $Content
@onready var _icon: TextureRect = $SenderIcon
@onready var _number: Control = $SenderNumber
var _mounted_content: Control


func _ready() -> void:
	_icon.texture = sender_icon


func set_content(content: Control) -> void:
	if content == _mounted_content:
		return
	_mounted_content = ContentMount.replace_content(_content, _mounted_content, content)


func present(number: String, selected: bool) -> void:
	_background.present("", selected)
	_number.present(number)
