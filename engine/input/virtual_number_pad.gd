extends RefCounted
## Hardware navigation codes remain distinct from touch regions, whose OK submits directly.

enum Key { UP = 120, DOWN, LEFT, RIGHT, ACCEPT }

const COLUMNS := 3
const ROWS := 4


static func digit_of(event: InputEvent) -> int:
	if not event is InputEventKey or event.echo or event.alt_pressed or \
			event.ctrl_pressed or event.meta_pressed:
		return -1
	var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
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
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: return Key.ACCEPT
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
