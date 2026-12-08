extends Control
## 用原数字图集拼接数值文本，保持原生字距与符号。

const Glyph = preload("res://engine/ui/atlas_glyph/atlas_glyph.tscn")
const NUMBER_WIDTHS := [6, 3, 6, 6, 6, 6, 6, 6, 6, 6, 4, 8, 5, 5, 3, 5]
const SYMBOL_DIGITS := {".": 10, "/": 10, "%": 11, "+": 12, "-": 13, ":": 14, "X": 15}
@export var sprite_id := "common/ui_number/frame-000"
@export var source_y := 14
@export var glyph_height := 7
@export var fixed_advance := 0
@export var compact_dot := false
@export var alignment: BoxContainer.AlignmentMode = BoxContainer.ALIGNMENT_END
@export var texture: Texture2D


func _ready() -> void:
	$Glyphs.alignment = alignment


func configure(catalog: Object) -> bool:
	# 图集由预设场景（ui/number/number_*.tscn）自带；只有未指定时才回落到目录查询。
	if texture == null:
		texture = catalog.load_sprite(sprite_id)
	return texture != null


func present(text: String, row: int = 0) -> void:
	while $Glyphs.get_child_count() < text.length():
		$Glyphs.add_child(Glyph.instantiate())
	var source_x := 0
	for index in range($Glyphs.get_child_count()):
		var glyph := $Glyphs.get_child(index)
		glyph.visible = index < text.length()
		if not glyph.visible:
			continue
		var character := text[index]
		var digit: int = SYMBOL_DIGITS.get(character, text.unicode_at(index) - 48)
		var width: int
		source_x = 0
		if fixed_advance > 0:
			width = 5
			if digit == 10:
				width = 1
			source_x = 5 * digit
		else:
			width = NUMBER_WIDTHS[digit]
		if fixed_advance == 0:
			for preceding in range(digit):
				source_x += NUMBER_WIDTHS[preceding]
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(source_x, source_y + glyph_height * row, width, glyph_height)
		var image: TextureRect = glyph.get_node("Image")
		image.texture = atlas
		var offset := 0
		if fixed_advance > 0 and digit == 10 and not compact_dot:
			offset = 2
		image.position.x = offset
		image.size = atlas.get_size()
		var advance := width - 1
		if fixed_advance > 0:
			advance = fixed_advance
		if fixed_advance > 0 and digit == 10 and compact_dot:
			advance = 2
		if index == text.length() - 1:
			if fixed_advance > 0:
				advance -= 1
			else:
				advance = width
		glyph.custom_minimum_size = Vector2(advance, glyph_height)
	$Glyphs.notification(Container.NOTIFICATION_SORT_CHILDREN)
