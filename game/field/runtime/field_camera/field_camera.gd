extends RefCounted
## 野外镜头的目标、锁定和移动状态；宿主负责提供角色、应用画面位置及完成事件等待。
## 普通野外跟随沿用原有收敛规则；剧情平移由场景中的公共移动组件驱动。

const FRAME_SECONDS := FramePacing.NATIVE_FRAME_SECONDS
const TILE := 16.0
## Map_posMOVE 每原生帧的快／慢速度。
const FAST_STEP := 7.0
const SLOW_STEP := 4.0

var focus := Vector2.ZERO
var center := Vector2.ZERO
var initialized := false
var actor_id := -1


func reset() -> void:
	initialized = false
	actor_id = -1


func set_focus(position: Vector2) -> void:
	actor_id = -1
	focus = position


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
	target = clamp_target(target, dimensions)
	if not initialized:
		center = target
		initialized = true
	elif fixed_tile or fixed_actor:
		center = target
	elif delta > 0:
		center = center.lerp(target, 1.0 - pow(0.75, delta / FRAME_SECONDS))


static func _point(point: Dictionary) -> Vector2:
	return Vector2(float(point.x), float(point.y)) * TILE + Vector2(8, 8)


static func clamp_target(target: Vector2, dimensions: Vector2) -> Vector2:
	if dimensions.x < 400:
		target.x = dimensions.x / 2
	else:
		target.x = clampf(target.x, 200, dimensions.x - 200)
	if dimensions.y < 240:
		target.y = dimensions.y / 2
	else:
		target.y = clampf(target.y, 120, dimensions.y - 120)
	return target
