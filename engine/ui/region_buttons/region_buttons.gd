extends Control
## 命中区按钮池：Prime 页每帧把「矩形 + 键码」交给 `bind()`，这里摆成透明 `Button`。
## 点击由按钮自己的 `pressed` 报出——不再由运行时拿坐标做判点，`mouse_filter` 也不再承担
## 「别抢点击」的职责。矩形与键码仍来自页面的布局数据（同一份 paint），只是命中改由控件完成。

signal activated(key: int, repeats: int)
## 松开：把运行时的「按住键」清回 0（原生触点抬起时也发一次 0）。
signal released


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## 重新摆放按钮：多出的隐藏，少的补齐；`rect` 是本层坐标（Prime 层根在原点）。
func bind(regions: Array[Dictionary]) -> void:
	while get_child_count() < regions.size():
		_add_button()
	var index := 0
	for region: Dictionary in regions:
		var button: Button = get_child(index)
		button.position = Vector2(region.x, region.y)
		button.size = Vector2(region.width, region.height)
		button.set_meta("key", int(region.key))
		button.set_meta("repeats", int(region.get("repeats", 1)))
		button.visible = true
		index += 1
	for hidden in range(index, get_child_count()):
		(get_child(hidden) as Button).visible = false


func _add_button() -> void:
	var button := Button.new()
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	# 按下即派发（触屏语义），不等到抬起才生效。
	button.button_down.connect(_on_button_down.bind(button))
	button.button_up.connect(_on_button_up)
	add_child(button)


func _on_button_down(button: Button) -> void:
	activated.emit(int(button.get_meta("key")), int(button.get_meta("repeats")))


func _on_button_up() -> void:
	released.emit()


