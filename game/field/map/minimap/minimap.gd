extends Control
## 小地图：按 MDT 通行标志生成像素并按原生顺序做 RGB565 处理。

## 对象 id 段：原生 `Map_miniDRAW` 按 object_kind 分辨，工程里落到 actor 的 id。
const HERO_ID := 0
const MONSTER_ID_MIN := 1000
## 原生小地图方块边长（tile = 2 逻辑像素）与黑色外框向左上外扩的宽度。
const MARKER_TILE := 2
const MARKER_BORDER := 1
## 原生主循环 20 fps（`FramePacing.NATIVE_FRAME_SECONDS`）：`Field_Basic_mPaint` 每帧把锚点推进一半，
## 8 帧（0.4 s）收敛到 1 px；场景 `slide` 轨道按同样 8 段采样。
## 场景 `slide` 轨道（`Bounds:position:x`）在该 AnimationPlayer 的默认库里。
const SLIDE_ANIMATION := &"slide"
const SLIDE_TRACK := 0

## NPC 头顶任务码的枚举只有一份：`scripts/data/quest_mark.gd`（`Qst_icoGET` 的结果，
## 由 field_runtime 落到 actor 的 `quest_status`；头顶图标与 HUD 色块共用）。
const QuestMark = preload("res://game/field/quests/quest_mark/quest_mark.gd")

@export var terrain_opacity := 0.625
@export var player_color := Color.GREEN
@export var monster_color := Color.RED
## `Map_miniDRAW`：码 2／4／5（可接、目标达成、事件任务）画 `0xFFFF00`。
@export var quest_available_color := Color(1, 1, 0)
## `Map_miniDRAW`：码 3（进行中）画 `0x808080`。
@export var quest_progress_color := Color(0.501961, 0.501961, 0.501961)
@export var enabled_warp_color := Color.BLUE
@export var disabled_warp_color := Color.RED
@export var marker_border_color := Color.BLACK

@onready var bounds: Control = $Bounds
@onready var slide: AnimationPlayer = $Slide
@onready var pulse_player: AnimationPlayer = $Pulse
@onready var terrain_view: Sprite2D = $Bounds/Terrain

var _warps: Array = []
var _warp_views: Array[ColorRect] = []
var _actors: Array = []
var _warp_enabled: Dictionary = {}
## 场景 `slide` 轨道的归一化形状（0 → 1），`_ready` 时从 Scene 读一次。
var _slide_shape := PackedFloat32Array()
var _target_left_edge := 0.0
var _left := false
@export var pulse := 0.0:
	set(value):
		pulse = value
		if is_node_ready():
			_refresh_warps()
			queue_redraw()
var _has_map := false
var _positioned := false
var _terrain_cache: Array[Dictionary] = []


func _ready() -> void:
	_slide_shape = _scene_slide_shape()
	hide()


func set_map(map: Dictionary) -> void:
	var terrain: Dictionary = map.terrain
	var texture := _terrain_texture(terrain, int(map.info.map_group))
	terrain_view.texture = texture
	terrain_view.modulate.a = terrain_opacity
	bounds.size = texture.get_size()
	_warps = map.info.warps
	for dot: ColorRect in _warp_views:
		dot.free()
	_warp_views.clear()
	for warp: Dictionary in _warps:
		var dot := ColorRect.new()
		dot.position = Vector2(warp.tile_x, warp.tile_y) * 2 - Vector2.ONE
		dot.size = Vector2(4, 4)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		$Bounds/Warps.add_child(dot)
		_warp_views.append(dot)
	_has_map = true
	_positioned = false
	var was_active := pulse_player.active
	pulse_player.active = true
	pulse_player.stop()
	pulse_player.play(&"pulse")
	pulse_player.advance(0)
	pulse_player.active = was_active


## 只保留最近两份地形；快照比较保证动态地形修改不会复用旧图。
func _terrain_texture(terrain: Dictionary, group: int) -> Texture2D:
	for index in _terrain_cache.size():
		var entry: Dictionary = _terrain_cache[index]
		if entry.group == group and entry.terrain == terrain:
			_terrain_cache.remove_at(index)
			_terrain_cache.append(entry)
			return entry.texture
	var width: int = int(terrain.width_tiles) * 2
	var height: int = int(terrain.height_tiles) * 2
	var pixels := PackedInt32Array()
	pixels.resize(width * height)
	if group not in [7, 8, 12]:
		_fill_walkable_terrain(pixels, terrain, width, height)
	# JC_grpFillBLUR updates RGB565 in place, from bottom-right to top-left.
	for y in range(height - 1, -1, -1):
		for x in range(width - 1, -1, -1):
			pixels[y * width + x] = _blur_pixel(pixels, x, y, width, height)
	var image := Image.create(width, height, false, Image.FORMAT_RGB8)
	for y in range(height):
		for x in range(width):
			var pixel := pixels[y * width + x]
			image.set_pixel(x, y, Color8(((pixel >> 11) & 31) << 3,
				((pixel >> 5) & 63) << 2, (pixel & 31) << 3))
	var texture := ImageTexture.create_from_image(image)
	if _terrain_cache.size() == 2:
		_terrain_cache.pop_front()
	_terrain_cache.append({"group": group, "terrain": terrain.duplicate(true), "texture": texture})
	return texture


func present(actors: Array, warp_enabled: Dictionary, hero_screen: Vector2) -> void:
	_actors = actors
	_warp_enabled = warp_enabled
	_left = hero_screen.x > size.x / 2 and hero_screen.y < size.y / 2
	_show_anchor()
	_refresh_warps()
	queue_redraw()


## 只暂停标记相位；锚点滑动仍由独立的 Slide 轨道负责。
func set_pulse_active(active: bool) -> void:
	pulse_player.active = active


static func _fill_walkable_terrain(pixels: PackedInt32Array, terrain: Dictionary,
		width: int, height: int) -> void:
	for y in range(height):
		for x in range(width):
			if (int(terrain.cell_flags[y >> 1][x >> 1]) & 7) == 0:
				pixels[y * width + x] = 0xffff


static func _blur_pixel(pixels: PackedInt32Array, x: int, y: int, width: int, height: int) -> int:
	var red := 0
	var green := 0
	var blue := 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if x + dx < 0 or y + dy < 0 or x + dx >= width or y + dy >= height:
				continue
			var horizontal_weight := 1
			var vertical_weight := 1
			if dx == 0:
				horizontal_weight = 2
			if dy == 0:
				vertical_weight = 2
			var weight := horizontal_weight * vertical_weight
			var pixel := pixels[(y + dy) * width + x + dx]
			red += ((pixel >> 11) & 31) * weight
			green += ((pixel >> 5) & 63) * weight
			blue += (pixel & 31) * weight
	return ((red >> 4) << 11) | ((green >> 4) << 5) | (blue >> 4)


## 首次出现与换图后直接落到目标左边界；之后锚点翻转才由场景轨道滑过去。
func _show_anchor() -> void:
	var target := _target_left_edge_of(_left)
	if _positioned and is_equal_approx(target, _target_left_edge):
		return
	_target_left_edge = target
	if not _positioned:
		slide.stop()
		bounds.position = Vector2(target, bounds.position.y)
		_positioned = true
		return
	_slide_to(target)


## 两种锚点各对应一个箱体左边界：右锚对齐箱体右边缘（原生 `n110 = viewport.width - 52`），
## 左锚对齐箱体左边缘（原生 `n110 = 110`）；箱体宽度随地图变化，所以端点按当前宽度换算。
func _target_left_edge_of(left: bool) -> float:
	if left:
		return $LeftAnchor.position.x
	return $RightAnchor.position.x - bounds.size.x


## 轨道端点按「起点 = 当前左边界、终点 = 目标左边界」写一次，逐帧位移全在 `Bounds:position:x` 上。
## 同名动画的 play() 不会重置播放进度；反向前保留当前坐标并停止旧段，避免新轨道从中途采样而跳变。
func _slide_to(left_edge: float) -> void:
	var animation: Animation = slide.get_animation(SLIDE_ANIMATION)
	var start: float = bounds.position.x
	slide.stop(true)
	var span := left_edge - start
	for index in _slide_shape.size():
		animation.track_set_key_value(SLIDE_TRACK, index, start + span * _slide_shape[index])
	slide.play(SLIDE_ANIMATION)


## 场景轨道的归一化形状：原生每帧取一半，前段快后段缓，与 `(n110 + x) >> 1` 的收敛一致。
func _scene_slide_shape() -> PackedFloat32Array:
	var animation: Animation = slide.get_animation(SLIDE_ANIMATION)
	var count := animation.track_get_key_count(SLIDE_TRACK)
	var first: float = animation.track_get_key_value(SLIDE_TRACK, 0)
	var last: float = animation.track_get_key_value(SLIDE_TRACK, count - 1)
	var shape := PackedFloat32Array()
	shape.resize(count)
	for index in count:
		shape[index] = (animation.track_get_key_value(SLIDE_TRACK, index) - first) / (last - first)
	return shape


func _refresh_warps() -> void:
	for index in _warps.size():
		var warp: Dictionary = _warps[index]
		var enabled: bool = bool(_warp_enabled.get(str(int(warp.destination_map_id)), false))
		var color := disabled_warp_color
		var brightness := pulse / 255.0
		if enabled:
			color = enabled_warp_color + Color(brightness, brightness, brightness, 0)
		else:
			color -= Color(brightness, brightness, brightness, 0)
		_warp_views[index].color = color.clamp()


func _draw() -> void:
	if not _has_map:
		return
	var origin: Vector2 = bounds.position
	for actor: Dictionary in _actors:
		# Object kinds: hero=1, monster=2, NPC=3. Packaged NM marker bytes are all zero.
		if int(actor.id) < MONSTER_ID_MIN:
			continue
		_square_marker(origin + _marker_point(actor), monster_color)
	for actor: Dictionary in _actors:
		var id := int(actor.id)
		if id <= HERO_ID or id >= MONSTER_ID_MIN:
			continue
		var color := quest_marker_color(actor)
		if color.a <= 0.0:
			continue
		_square_marker(origin + _marker_point(actor), color)
	for actor: Dictionary in _actors:
		if int(actor.id) == HERO_ID:
			var point := origin + _marker_point(actor)
			_round_marker(point - Vector2.ONE, 4, player_color, false)
			_round_marker(point - Vector2(2, 2), 6, marker_border_color, true)
			break


## NPC 的任务码 → 小地图方块色，透明表示该 NPC 不画标记。
func quest_marker_color(actor: Dictionary) -> Color:
	return quest_color(int(actor.get("quest_status", QuestMark.Code.NONE)))


## `Map_miniDRAW`：码 2／4／5 黄，码 3 灰，码 0／1 不画。
func quest_color(code: int) -> Color:
	match code:
		QuestMark.Code.ACCEPTABLE, QuestMark.Code.GOAL_REACHED, QuestMark.Code.EVENT:
			return quest_available_color
		QuestMark.Code.IN_PROGRESS:
			return quest_progress_color
	return Color.TRANSPARENT


static func _marker_point(actor: Dictionary) -> Vector2:
	return Vector2(floorf(float(actor.x) * 2 + 1), floorf(float(actor.y) * 2 + 1))


func _square_marker(point: Vector2, color: Color) -> void:
	draw_rect(Rect2(point, Vector2(MARKER_TILE, MARKER_TILE)), color)
	_square_outline(Rect2(point - Vector2(MARKER_BORDER, MARKER_BORDER),
		Vector2(MARKER_TILE + MARKER_BORDER * 2, MARKER_TILE + MARKER_BORDER * 2)),
		marker_border_color)


func _square_outline(rect: Rect2, color: Color) -> void:
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 1)), color)
	draw_rect(Rect2(rect.position.x, rect.end.y - 1, rect.size.x, 1), color)
	draw_rect(Rect2(rect.position, Vector2(1, rect.size.y)), color)
	draw_rect(Rect2(rect.end.x - 1, rect.position.y, 1, rect.size.y), color)


func _round_marker(point: Vector2, width: int, color: Color, outline: bool) -> void:
	draw_rect(Rect2(point + Vector2(1, 0), Vector2(width - 2, 1)), color)
	draw_rect(Rect2(point + Vector2(1, width - 1), Vector2(width - 2, 1)), color)
	if outline:
		draw_rect(Rect2(point + Vector2(0, 1), Vector2(1, width - 2)), color)
		draw_rect(Rect2(point + Vector2(width - 1, 1), Vector2(1, width - 2)), color)
		for y in [1, width - 2]:
			for x in [1, width - 2]:
				draw_rect(Rect2(point + Vector2(x, y), Vector2.ONE), color)
	else:
		draw_rect(Rect2(point + Vector2(0, 1), Vector2(width, width - 2)), color)
