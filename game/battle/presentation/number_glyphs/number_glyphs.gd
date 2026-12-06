extends Node2D
## 战斗数字／MISS 字形组件：绑定 b_number 独立帧并按原生字距居中。
## `Param_activeNumber` 每位错开一帧，依次上升 39、52、46、48 像素。
## 本组件没有时钟；宿主传入场景播放器已走过的步骤，透明度由宿主场景轨道统一控制。

const SPRITE_IDENTITY := "obj/b_number/frame-%03d"
const GROUP_OFFSET := {&"damage": 0, &"critical": 10, &"heal": 20}
const MISS_FRAMES: Array[int] = [30, 31, 32, 32]
## `Param_activeNumber` 的 n12 = 6 * (group & 1) + 12。
const ADVANCE := 12
const CRITICAL_ADVANCE := 18
const RISE: Array[int] = [39, 52, 46, 48]

static var _frames_cache: Array[Texture2D] = []
var digit_count := 0
var glyphs: Array[Sprite2D] = []


func present(amount: int, kind: StringName) -> void:
	var frames := _frames_for(kind, amount)
	digit_count = frames.size()
	var advance := CRITICAL_ADVANCE if kind == &"critical" else ADVANCE
	var start := -((advance * digit_count) >> 1)
	while glyphs.size() < digit_count:
		var glyph := Sprite2D.new()
		glyph.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(glyph)
		glyphs.append(glyph)
	for index in range(glyphs.size()):
		var glyph := glyphs[index]
		glyph.texture = _frame_texture(frames[index]) if index < digit_count else null
		glyph.position.x = start + advance * index
	advance_digits(0)


func advance_digits(age: int) -> void:
	for index in range(glyphs.size()):
		var glyph := glyphs[index]
		var local := age - index
		glyph.visible = index < digit_count and local >= 0
		if glyph.visible:
			glyph.position.y = -RISE[mini(local, RISE.size() - 1)]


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
