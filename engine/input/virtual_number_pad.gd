extends RefCounted
## Hardware navigation codes remain distinct from touch regions, whose OK submits directly.

enum Key { UP = 120, DOWN, LEFT, RIGHT, ACCEPT, DIGIT, DELETE }

const DIGIT_0 := 100
const COLUMNS := 3
const ROWS := 4
const DIGITS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 0]


static func digit_of(event: InputEvent) -> int:
	if not event is InputEventKey or event.echo or event.alt_pressed or \
			event.ctrl_pressed or event.meta_pressed:
		return -1
	var code: int
	if event.physical_keycode != 0:
		code = event.physical_keycode
	else:
		code = event.keycode
	if code >= KEY_0 and code <= KEY_9:
		return code - KEY_0
	if code >= KEY_KP_0 and code <= KEY_KP_9:
		return code - KEY_KP_0
	return -1


static func from_keycode(keycode: int) -> int:
	match keycode:
		KEY_UP: return Key.UP
		KEY_DOWN: return Key.DOWN
		KEY_LEFT: return Key.LEFT
		KEY_RIGHT: return Key.RIGHT
		KEY_ENTER, KEY_KP_ENTER: return Key.ACCEPT
		KEY_SPACE: return Key.DIGIT
		_: return 0


static func move(cursor: int, key: int) -> int:
	var column := cursor % COLUMNS
	var row := cursor / COLUMNS
	match key:
		Key.UP: row = posmod(row - 1, ROWS)
		Key.DOWN: row = posmod(row + 1, ROWS)
		Key.LEFT: column = posmod(column - 1, COLUMNS)
		Key.RIGHT: column = posmod(column + 1, COLUMNS)
	return row * COLUMNS + column


## 十个数字的最后一行只有居中的 0；方向导航不落到两侧空位或页面操作键。
static func move_digit(cursor: int, key: int) -> int:
	var zero_index := DIGITS.size() - 1
	var cell := cursor
	if cursor == zero_index:
		cell = (ROWS - 1) * COLUMNS + COLUMNS / 2
	var moved := move(cell, key)
	if moved >= zero_index:
		return zero_index
	return moved
