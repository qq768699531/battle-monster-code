extends Control
## 命中区按钮池：Prime 页每帧把「矩形 + 键码」交给 `bind()`，这里摆成透明 `Button`。
## 点击由按钮自己的 `pressed` 报出——不再由运行时拿坐标做判点，`mouse_filter` 也不再承担
## 「别抢点击」的职责。矩形与键码仍来自页面的布局数据（同一份 paint），只是命中改由控件完成。

signal activated(key: int, repeats: int)
signal hovered(key: int)
## 松开：把运行时的「按住键」清回 0（原生触点抬起时也发一次 0）。
signal released

## 正在按下的那颗：页面在按下后立刻切页时按钮会先被隐藏，`button_up` 就来不了，
## 这时要由 `bind()` 补发一次 `released`，否则运行时的按住键一直不清、同一个键再按会被忽略。
var _active: Button = null
var _signature := ""


func pressed_key() -> int:
	if _active == null:
		return 0
	return int(_active.get_meta("key"))


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## 命中区一变就重建按钮。
##
## 不这么做的话，`BaseButton` 会卡在「已按下」：按下的那一帧命中区就变了（比如欢迎页确认后进 LOGO），
## 按钮在抬起之前被 `visible = false`，它永远等不到 release，内部 `press_attempt` 一直是 true，
## 之后再按同一颗按钮就再也不发 `button_down`（表现就是「点一次之后怎么点都没反应」）。
## 重建让状态归零，代价只是状态切换那几帧重建几颗空按钮。
func bind(regions: Array[Dictionary]) -> void:
	var signature := _signature_of(regions)
	if signature == _signature:
		return
	_signature = signature
	_clear_active()
	# 旧按钮在帧末释放前仍归本组件管理，内部节点不参与当前命中区的枚举。
	for button: Button in get_children():
		button.hide()
		remove_child(button)
		add_child(button, false, Node.INTERNAL_MODE_BACK)
		button.queue_free()
	for region: Dictionary in regions:
		var button := _add_button()
		button.position = Vector2(region.x, region.y)
		button.size = Vector2(region.width, region.height)
		button.set_meta("key", int(region.key))
		button.set_meta("repeats", int(region.get("repeats", 1)))


static func _signature_of(regions: Array[Dictionary]) -> String:
	var parts: PackedStringArray = []
	for region: Dictionary in regions:
		parts.append("%d,%d,%d,%d,%d,%d" % [int(region.x), int(region.y), int(region.width),
			int(region.height), int(region.key), int(region.get("repeats", 1))])
	return "|".join(parts)


func _add_button() -> Button:
	var button := Button.new()
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	# 按下即派发（触屏语义），不等到抬起才生效。
	button.button_down.connect(_on_button_down.bind(button))
	button.button_up.connect(_on_button_up)
	button.mouse_entered.connect(_on_mouse_entered.bind(button))
	add_child(button)
	return button


func _on_button_down(button: Button) -> void:
	_active = button
	activated.emit(int(button.get_meta("key")), int(button.get_meta("repeats")))


func _on_mouse_entered(button: Button) -> void:
	hovered.emit(int(button.get_meta("key")))


func _on_button_up() -> void:
	_clear_active()


func _clear_active() -> void:
	if _active == null:
		return
	_active = null
	released.emit()


