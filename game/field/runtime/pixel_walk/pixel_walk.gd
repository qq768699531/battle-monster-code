extends RefCounted
## 野外像素走位的纯几何核心（参考原生 `Map_tileMove` / `Field_Hero_procMOVE`）。
##
## 原生每次只走 1px，逐像素问 `Map_tileIsMoveRect`；碰撞盒 16×16 由调用方在 `is_free`
## 里表达（传入候选的**脚点像素**，脚点 = 碰撞盒中心）。被挡时沿垂直方向扫 1..32px
## 找可站位置，再把剩余距离沿侧向走掉。

## 原生侧滑候选顺序：横向先上后下，纵向先左后右。
const SLIDE_PERPENDICULARS := {
	Vector2i.RIGHT: [Vector2i.UP, Vector2i.DOWN],
	Vector2i.LEFT: [Vector2i.UP, Vector2i.DOWN],
	Vector2i.UP: [Vector2i.LEFT, Vector2i.RIGHT],
	Vector2i.DOWN: [Vector2i.LEFT, Vector2i.RIGHT],
}
const SLIDE_SCAN_PX := 32


## 从 `start`（脚点像素）沿 `direction` 走 `pixels` 像素；每 1px 判一次 `is_free`。
## 返回 `{"position": Vector2, "moved": int}`，`moved < pixels` 表示被挡。
static func move_step(start: Vector2, direction: Vector2i, pixels: int, is_free: Callable) -> Dictionary:
	var position := start
	var step := Vector2(direction)
	var moved := 0
	for _index in range(maxi(pixels, 0)):
		var candidate := position + step
		if not bool(is_free.call(candidate)):
			break
		position = candidate
		moved += 1
	return {"position": position, "moved": moved}


## 摇杆受阻时先沿主轴前进，再沿垂直方向寻找入口；小数位置也能对齐到像素边界。
static func move_vector(start: Vector2, direction: Vector2, pixels: int, is_free: Callable) -> Dictionary:
	var position := start
	var moved := 0.0
	var slide_facing := Vector2i.ZERO
	var primary := Vector2i(0, int(signf(direction.y)))
	if absf(direction.x) >= absf(direction.y):
		primary = Vector2i(int(signf(direction.x)), 0)
	for _index in range(maxi(pixels, 0)):
		var step := direction
		var step_facing := Vector2i.ZERO
		if not bool(is_free.call(position + step)):
			var resolved := _resolve_blocked_step(position, direction, primary, is_free)
			if resolved.is_empty():
				break
			step = resolved.step
			step_facing = resolved.facing
		position += step
		moved += step.length()
		slide_facing = step_facing
	return {"position": position, "moved": moved, "slide_direction": slide_facing}


static func _resolve_blocked_step(position: Vector2, direction: Vector2,
		primary: Vector2i, is_free: Callable) -> Dictionary:
	var forward := Vector2(0.0, direction.y)
	var sideways := Vector2(direction.x, 0.0)
	if primary.x != 0:
		forward = Vector2(direction.x, 0.0)
		sideways = Vector2(0.0, direction.y)
	if bool(is_free.call(position + forward)):
		return {"step": forward, "facing": primary}
	var slide := _stick_slide_direction(position, primary, is_free)
	if not slide.is_empty():
		var facing: Vector2i = slide.direction
		return {"step": Vector2(facing) * minf(float(slide.distance), 1.0), "facing": facing}
	if sideways == Vector2.ZERO or not bool(is_free.call(position + sideways)):
		return {}
	return {"step": sideways, "facing": Vector2i(int(signf(sideways.x)), int(signf(sideways.y)))}


static func _stick_slide_direction(foot: Vector2, direction: Vector2i, is_free: Callable) -> Dictionary:
	var perpendiculars: Array = SLIDE_PERPENDICULARS[direction]
	for offset in range(SLIDE_SCAN_PX):
		for perpendicular: Vector2i in perpendiculars:
			var coordinate := foot.y
			var sign := perpendicular.y
			if perpendicular.x != 0:
				coordinate = foot.x
				sign = perpendicular.x
			var first := ceilf(coordinate) - 1.0
			if sign > 0:
				first = floorf(coordinate) + 1.0
			var distance := absf(first - coordinate) + float(offset)
			var side := Vector2(perpendicular)
			if bool(is_free.call(foot + side * minf(distance, 1.0))) and \
					bool(is_free.call(foot + Vector2(direction) + side * distance)):
				return {"direction": perpendicular, "distance": distance}
	return {}


## 原生 `Field_Hero_procMOVE` 的侧滑选向：先看斜前方 1px，再按 1..32px 交替试两侧。
## 返回 `{"direction": Vector2i, "pixels": int}`（`pixels` 已夹到剩余距离），找不到返回空。
static func slide_direction(foot: Vector2, direction: Vector2i, leftover: int,
		is_free: Callable) -> Dictionary:
	if leftover <= 0:
		return {}
	var forward := Vector2(direction)
	var perpendiculars: Array = SLIDE_PERPENDICULARS.get(direction, [])
	for offset in range(1, SLIDE_SCAN_PX + 1):
		for perpendicular: Vector2i in perpendiculars:
			var candidate := foot + forward + Vector2(perpendicular) * float(offset)
			if bool(is_free.call(candidate)):
				return {"direction": perpendicular, "pixels": mini(offset, leftover)}
	return {}
