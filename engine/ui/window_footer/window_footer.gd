extends Control
## 窗口页脚（左/中/右三个通用选项）；字形按原生 `Menu_win_Box_DrawKeyInfo` 的锚点定位。

## `Menu_battleDrawIcon17` 的图标顺序与宽度；页脚只认这些预定义图标，不接受自定义文本。
enum Glyph {
	OK, BACK, DELETE, EQUIP, PASSIVE, MIX, ENCHANT, PRESENT, FAVOURITE, DETAIL,
	SEND = 11,
	FRIEND = 7,
}
const GLYPH_WIDTHS := [15, 31, 36, 38, 40, 24, 42, 36, 42, 35, 15, 29]
const GLYPH_CENTERS := [19, 23, 21]
## 场景可预设左/右/中变体；-1 时由内部 `icon` 记录上一次变体。
@export var preset_kind := -1

var icon := 0

@onready var accept_frame: TextureRect = $Accept/Frame
@onready var back_frame: TextureRect = $Back/Frame
@onready var middle_frame: TextureRect = $Middle/Frame
@onready var accept_icon: TextureRect = $Accept/Icon
@onready var back_icon: TextureRect = $Back/Icon
@onready var middle_icon: TextureRect = $Middle/Icon


func set_selected(selected: bool) -> void:
	modulate = Color.WHITE
	if selected:
		modulate = Color("#ffcf66")


func _configure_kind(catalog: Object, kind: int) -> bool:
	icon = kind
	var frame: Texture2D = catalog.load_sprite("common/ui_battle/frame-011")
	var icons: Texture2D = catalog.load_sprite("common/ui_battle/frame-017")
	if frame == null or icons == null:
		return false
	var variants: Array[Node2D] = [$Accept, $Back, $Middle]
	var frames: Array[TextureRect] = [accept_frame, back_frame, middle_frame]
	var glyphs: Array[TextureRect] = [accept_icon, back_icon, middle_icon]
	for index in range(variants.size()):
		var variant: Node2D = variants[index]
		variant.visible = index == kind
		frames[index].texture.atlas = frame
		glyphs[index].texture.atlas = icons
	return true


## 三个通用页脚组件用：固定变体，只由 `Glyph` 枚举决定图标。
func configure_option(catalog: Object, glyph: Glyph) -> bool:
	var kind := icon
	if preset_kind >= 0:
		kind = preset_kind
	if not _configure_kind(catalog, kind):
		return false
	var frames: Array[TextureRect] = [accept_frame, back_frame, middle_frame]
	var glyphs: Array[TextureRect] = [accept_icon, back_icon, middle_icon]
	var index := clampi(kind, 0, frames.size() - 1)
	var sheet := catalog.load_sprite("common/ui_battle/frame-017") as AtlasTexture
	if sheet == null:
		return false
	var width: int = int(GLYPH_WIDTHS[glyph])
	var left := 0
	for preceding in range(int(glyph)):
		left += int(GLYPH_WIDTHS[preceding])
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet.atlas
	atlas.region = Rect2(sheet.region.position + Vector2(left, 0), Vector2(width, 8))
	var label_icon: TextureRect = glyphs[index]
	label_icon.texture = atlas
	label_icon.size = Vector2(width, 8)
	var center: int = GLYPH_CENTERS[index]
	if index == 0 and glyph == Glyph.SEND:
		center = 20
	label_icon.position = Vector2(center - int(width / 2), 2)
	return true
