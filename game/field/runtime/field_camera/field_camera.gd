extends RefCounted
## 野外镜头的目标、锁定和移动状态；宿主负责提供角色、应用画面位置及完成事件等待。
## 跟随和事件镜头沿用 Map_posFOCUS 的原生 50ms 步长。

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const FRAME_SECONDS := FramePacing.NATIVE_FRAME_SECONDS
const TILE := 16.0
## Map_posMOVE 每原生帧的快／慢速度；Map_posCENTER 相邻 1px 不再收敛。
const FAST_STEP := 7.0
const SLOW_STEP := 4.0
const SETTLE_PIXELS := 1.0

var focus := Vector2.ZERO
var center := Vector2.ZERO
var initialized := false
var actor_id := -1
var pan: Dictionary = {}
var completed_pan: Variant = null


func reset() -> void:
	initialized = false
	pan.clear()
	actor_id = -1
	completed_pan = null


func set_focus(position: Vector2) -> void:
	actor_id = -1
	focus = position


func begin_pan(position: Vector2, id: int, mode: int) -> void:
	set_focus(position)
	pan = {"id": id, "mode": mode}


func update(dimensions: Vector2, idle: bool, fixed_position: Variant,
		locked: Dictionary, hero: Dictionary, delta: float) -> void:
	if idle:
		actor_id = -1
	var fixed_tile := fixed_position != null
	var fixed_actor := false
	var target: Vector2
	# Map_posFOCUS 优先跟随事件锁定的角色，再看事件瓦片，最后才跟主角。
	if actor_id >= 0:
		if locked.is_empty():
			actor_id = -1
		else:
			fixed_actor = true
			target = _point(locked)
	if not fixed_actor and fixed_tile:
		target = _point(fixed_position)
	if not fixed_tile and not fixed_actor:
		if hero.is_empty():
			target = focus
		else:
			target = _point(hero)
			var direction := int(hero.get("lastDirection", int(hero.direction) & FieldAction.VERTICAL_MASK))
			match direction:
				FieldAction.Facing.LEFT: target.x -= 50
				FieldAction.Facing.RIGHT: target.x += 50
				FieldAction.Facing.UP: target.y -= 30
				FieldAction.Facing.DOWN: target.y += 30
	if dimensions.x < 400:
		target.x = dimensions.x / 2
	else:
		target.x = clampf(target.x, 200, dimensions.x - 200)
	if dimensions.y < 240:
		target.y = dimensions.y / 2
	else:
		target.y = clampf(target.y, 120, dimensions.y - 120)
	if not initialized:
		center = target
		initialized = true
	elif not pan.is_empty():
		step_pan(target, delta)
	elif fixed_tile or fixed_actor:
		center = target
	elif delta > 0:
		center = center.lerp(target, 1.0 - pow(0.75, delta / FRAME_SECONDS))


## 模式 2／3 到达目标，模式 4 距目标不超过 1px 时放行事件等待。
func step_pan(target: Vector2, delta: float) -> void:
	var mode := int(pan["mode"])
	if delta > 0.0:
		var native_frames := delta / FRAME_SECONDS
		match mode:
			Story.CameraMode.PAN_FAST:
				center = center.move_toward(target, FAST_STEP * native_frames)
			Story.CameraMode.PAN_SLOW:
				center = center.move_toward(target, SLOW_STEP * native_frames)
			Story.CameraMode.HALF_CONVERGE:
				center = center.lerp(target, 1.0 - pow(0.75, native_frames))
	var settle := 0.0
	if mode == Story.CameraMode.HALF_CONVERGE:
		settle = SETTLE_PIXELS
	if center.distance_to(target) <= settle:
		completed_pan = int(pan["id"])
		pan = {}


func take_completed_pan() -> Variant:
	var id: Variant = completed_pan
	completed_pan = null
	return id


static func _point(point: Dictionary) -> Vector2:
	return Vector2(float(point.x), float(point.y)) * TILE + Vector2(8, 8)
