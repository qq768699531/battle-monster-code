extends Control
## 窗口页脚（左/中/右三个通用选项）。

## `Menu_battleDrawIcon17` 的图标顺序与宽度。
enum Text {
	OK, BACK, DELETE, EQUIP, PASSIVE, MIX, ENCHANT, PRESENT, FRIEND, CHECK,
	DETAIL, SEND,
}
const LABEL_WIDTHS := [15, 31, 36, 38, 40, 24, 42, 36, 42, 35, 15, 29]
## 场景可预设左/右/中变体；-1 继续用旧的 `configure(catalog, kind)` 方式。
@export var preset_kind := -1

var icon := 0


func configure(catalog: Object, kind: int) -> bool:
	icon = kind
	var frame: Texture2D = catalog.load_sprite("common/ui_battle/frame-011")
	var icons: Texture2D = catalog.load_sprite("common/ui_battle/frame-017")
	if frame == null or icons == null:
		return false
	var variants := [$Accept, $Back, $Middle]
	for index in range(variants.size()):
		var variant: Node2D = variants[index]
		variant.visible = index == kind
		variant.get_node("Frame").texture.atlas = frame
		variant.get_node("Icon").texture.atlas = icons
	return true


## 三个通用页脚组件用：固定变体，只由 `Text` 枚举决定图标文本。
func configure_option(catalog: Object, text: Text) -> bool:
	var kind := preset_kind if preset_kind >= 0 else icon
	if not configure(catalog, kind):
		return false
	var variants := [$Accept, $Back, $Middle]
	var variant: Node2D = variants[clampi(kind, 0, variants.size() - 1)]
	var sheet := catalog.load_sprite("common/ui_battle/frame-017") as AtlasTexture
	if sheet == null:
		return false
	var width: int = int(LABEL_WIDTHS[text])
	var left := 0
	for index in range(int(text)):
		left += int(LABEL_WIDTHS[index])
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet.atlas
	atlas.region = Rect2(sheet.region.position + Vector2(left, 0), Vector2(width, 8))
	var glyph := variant.get_node("Icon") as TextureRect
	var frame := variant.get_node("Frame") as TextureRect
	var frame_width := frame.size.x
	# 原生中点 MIX 用 Icon11 索引 1 的 42×12 帧，DELETE 才是 52 宽中格。
	if text == Text.MIX:
		var frames := catalog.load_sprite("common/ui_battle/frame-011") as AtlasTexture
		if frames != null:
			var frame_atlas := AtlasTexture.new()
			frame_atlas.atlas = frames.atlas
			frame_atlas.region = Rect2(frames.region.position + Vector2(42, 0), Vector2(42, 12))
			frame.texture = frame_atlas
			frame.offset_left = 0.0
			frame.offset_right = 42.0
			frame.offset_top = 0.0
			frame.offset_bottom = 12.0
			frame_width = 42.0
	glyph.texture = atlas
	glyph.offset_left = (frame_width - width) / 2.0
	glyph.offset_right = glyph.offset_left + width
	glyph.offset_top = 2.0
	glyph.offset_bottom = 10.0
	return true
