extends RefCounted

## 原生 Box2 的条形相位固定为 16px 高，垂直居中。
const BOX2_BAR_HEIGHT := 16
## `Menu_win_Box4_DrawWindow`／`Menu_win_Box2_DrawWindow` 的相位掩码。
const BAR_PHASES := [-3, -2, 1, 2]
const STRIP_PHASES := [-1, 3]
const BODY_PHASES := [-1, 3, 4]
## `JC_grpSetMODE(GRP_MODE_ALPHA, 128)` 的参数使用 256 制。
const FADED_PHASES := [-3, 1]
const FADED_ALPHA := 128.0 / 256.0


## 条形相位画居中条，条文相位画 `y-6`、`height+12`，其余用原矩形。
static func box2_window_rect(rect: Rect2i, state: int) -> Rect2i:
	if state in BAR_PHASES:
		return Rect2i(rect.position.x, int((240 - BOX2_BAR_HEIGHT) / 2), rect.size.x, BOX2_BAR_HEIGHT)
	if state in STRIP_PHASES:
		return Rect2i(rect.position - Vector2i(0, 6), rect.size + Vector2i(0, 12))
	return rect


static func box4_window_rect(rect: Rect2i, state: int, collapsed_height: int = 22) -> Rect2i:
	if state in BAR_PHASES:
		return Rect2i(rect.position.x, int((240 - collapsed_height) / 2), rect.size.x, collapsed_height)
	if state in STRIP_PHASES:
		return Rect2i(rect.position - Vector2i(0, 6), rect.size + Vector2i(0, 12))
	return rect


static func phase_alpha(state: int) -> float:
	if state in FADED_PHASES:
		return FADED_ALPHA
	return 1.0


## 标题只补上本次位移与上次位移的差，避免相位切换累积偏移。
static func follow_window_title(title: Control, delta_y: float, applied_delta: float) -> float:
	title.offset_top += delta_y - applied_delta
	title.offset_bottom += delta_y - applied_delta
	return delta_y


## 原生 `Menu_win_Box4_DrawWindow` 在 400×240 屏幕内居中。
static func box4_window_frame(size: Vector2i) -> Rect2i:
	return Rect2i(int((400 - size.x) / 2.0), int((240 - size.y) / 2.0), size.x, size.y)
