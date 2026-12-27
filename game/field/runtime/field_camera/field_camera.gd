extends RefCounted
## 野外镜头的目标、锁定和移动状态；宿主负责提供角色、应用画面位置及完成事件等待。
## 普通野外跟随沿用原有收敛规则；剧情平移由场景中的公共移动组件驱动。

const FRAME_SECONDS := FramePacing.NATIVE_FRAME_SECONDS
const TILE := 16.0
## 对应野外场景的 WorldViewport 与 StoryCameraViewport 固定视口，不随宿主窗口缩放。
const VIEW_SIZE := Vector2(400, 240)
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


## 剧情跟随与演员移动共用物理步。若 Camera2D 按渲染帧平滑，Web 长帧会让镜头越过目标再回跳，
## 违反原版 Map_posMOVE 到达目标即停的约束。小地图居中，首次启用时从上一镜位接续。
func update_story_follow(camera: Camera2D, dimensions: Vector2, actor: Dictionary) -> void:
	var target := clamp_target(_point(actor), dimensions)
	if not camera.enabled:
		var margin := (dimensions - VIEW_SIZE).min(Vector2.ZERO) * 0.5
		camera.limit_left = floori(margin.x)
		camera.limit_top = floori(margin.y)
		camera.limit_right = ceili(dimensions.x - margin.x)
		camera.limit_bottom = ceili(dimensions.y - margin.y)
		if not initialized:
			center = target
			initialized = true
		camera.position = center
		camera.enabled = true
		camera.reset_smoothing()
	camera.position = target
	center = camera.get_screen_center_position()


## 换图时保留平滑后的实际镜位，不把尚未到达的目标当作新起点。
func suspend_story_follow(camera: Camera2D) -> void:
	if camera != null and camera.enabled:
		center = camera.get_screen_center_position()
		camera.enabled = false


static func _point(point: Dictionary) -> Vector2:
	return Vector2(float(point.x), float(point.y)) * TILE + Vector2(8, 8)


static func clamp_target(target: Vector2, dimensions: Vector2) -> Vector2:
	if dimensions.x < VIEW_SIZE.x:
		target.x = dimensions.x / 2
	else:
		target.x = clampf(target.x, VIEW_SIZE.x / 2, dimensions.x - VIEW_SIZE.x / 2)
	if dimensions.y < VIEW_SIZE.y:
		target.y = dimensions.y / 2
	else:
		target.y = clampf(target.y, VIEW_SIZE.y / 2, dimensions.y - VIEW_SIZE.y / 2)
	return target
