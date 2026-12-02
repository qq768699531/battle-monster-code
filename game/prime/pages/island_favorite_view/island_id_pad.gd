extends Control
## 未知岛编号的数字键盘（212×144）：原生这一步用设备自带的数字键盘，没有绘制可抄，
## 这里是它的替身——4 行 3 列，最后一格是退格、0、确定。
##
## 本件只管几何与格子，不定义键码也不收输入：键码由 `island_runtime.gd` 给（数字 100…109，
## 因为本工程的 `normalize_key` 已占用 50／52／53／54／56，照原生用 ASCII 48…57 会被改写），
## 点击判定由喜欢页汇总的命中区完成。

const COLS := 3
const ROWS := 4
const CELL := Vector2i(60, 28)
const STEP := Vector2i(68, 34)
const ORIGIN := Vector2i(8, 4)
## 喜欢页里键盘左上角的位置（列表区左上角）。
const PAGE_ORIGIN := Vector2i(8, 22)

static var _cell_rects: Array[Rect2i] = []


## 每个格子在键盘坐标系里的矩形，顺序是 1…9、退格、0、确定。
static func cell_rects() -> Array[Rect2i]:
	if _cell_rects.is_empty():
		for index in range(COLS * ROWS):
			var column := index % COLS
			var row := int(index / COLS)
			_cell_rects.append(Rect2i(ORIGIN + Vector2i(STEP.x * column, STEP.y * row), CELL))
	return _cell_rects


## 同一批格子换算到页面（`Bounds`）坐标系。
static func page_rects() -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	for rect: Rect2i in cell_rects():
		result.append(Rect2i(rect.position + PAGE_ORIGIN, rect.size))
	return result
