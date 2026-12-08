extends Node2D
## 战斗数字／MISS 字形组件：绑定 b_number 独立帧并按原生字距居中。
## 场景 motion 用少量端点与缓动曲线连续化 `Param_activeNumber` 的上升／回弹，
## 每位按场景 stagger_delay 延后淡入；不再量化帧号或查逐帧上升表。
## 本组件没有时钟：唯一播放器的 elapsed 轨道驱动曲线采样，宿主场景统一淡出。

const SPRITE_IDENTITY := "obj/b_number/frame-%03d"
const GROUP_OFFSET := {&"damage": 0, &"critical": 10, &"heal": 20}
const MISS_FRAMES: Array[int] = [30, 31, 32, 32]
## `Param_activeNumber` 的 n12 = 6 * (group & 1) + 12。
const ADVANCE := 12
const CRITICAL_ADVANCE := 18
enum MotionTrack { RISE, FADE_IN }

@export var motion: Animation
@export var stagger_delay: float

static var _frames_cache: Array[Texture2D] = []
var digit_count := 0
var glyphs: Array[Sprite2D] = []
var elapsed: float:
	set(value):
		elapsed = value
		_update_glyphs()


func present(amount: int, kind: StringName) -> void:
	var frames := _frames_for(kind, amount)
	digit_count = frames.size()
	var advance := ADVANCE
	if kind == &"critical":
		advance = CRITICAL_ADVANCE
	var start := -((advance * digit_count) >> 1)
	while glyphs.size() < digit_count:
		var glyph := Sprite2D.new()
		glyph.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(glyph)
		glyphs.append(glyph)
	for index in range(glyphs.size()):
		var glyph := glyphs[index]
		if index < digit_count:
			glyph.texture = _frame_texture(frames[index])
		else:
			glyph.texture = null
		glyph.position.x = start + advance * index
	elapsed = 0.0


func initial_rise() -> float:
	return -float(motion.value_track_interpolate(MotionTrack.RISE, 0.0))


func _update_glyphs() -> void:
	for index in range(glyphs.size()):
		var glyph := glyphs[index]
		var local := elapsed - index * stagger_delay
		glyph.visible = index < digit_count and local >= 0
		if glyph.visible:
			glyph.position.y = float(motion.value_track_interpolate(MotionTrack.RISE, local))
			glyph.modulate.a = float(motion.value_track_interpolate(MotionTrack.FADE_IN, local))


func _frames_for(kind: StringName, amount: int) -> Array[int]:
	if amount <= 0 or kind == &"miss":
		return MISS_FRAMES
	var frames: Array[int] = []
	var base: int = GROUP_OFFSET[kind]
	for character in str(amount):
		frames.append(base + character.unicode_at(0) - 48)
	return frames


func _frame_texture(frame: int) -> Texture2D:
	if _frames_cache.is_empty():
		for index in 33:
			_frames_cache.append(AssetCatalog.load_sprite(SPRITE_IDENTITY % index))
	return _frames_cache[frame]
