extends Control
## 可复用的 4×3 数字键盘：页面提供输入、键码和位置，组件只显示键位和光标。

const COLS := 3
const ROWS := 4
const CELL := Vector2i(60, 28)
const STEP := Vector2i(68, 34)
const ORIGIN := Vector2i(8, 4)
static var _cell_rects: Array[Rect2i] = []

@onready var _keys: Array[Control] = [$Key1, $Key2, $Key3, $Key4, $Key5, $Key6,
	$Key7, $Key8, $Key9, $KeyBack, $Key0, $KeyOk]


func set_cursor(index: int, pressed_index := -1) -> void:
	for key_index in _keys.size():
		if key_index == pressed_index:
			_keys[key_index].border_color = Color("#ff9200")
		elif key_index == index:
			_keys[key_index].border_color = Color.WHITE
		else:
			_keys[key_index].border_color = Color("#196485")


## 每个格子在键盘坐标系里的矩形，顺序是 1…9、退格、0、确定。
static func cell_rects() -> Array[Rect2i]:
	if _cell_rects.is_empty():
		for index in range(COLS * ROWS):
			var column := index % COLS
			var row := int(index / COLS)
			_cell_rects.append(Rect2i(ORIGIN + Vector2i(STEP.x * column, STEP.y * row), CELL))
	return _cell_rects
