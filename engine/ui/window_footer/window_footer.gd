extends Control
## 窗口页脚（左/中/右三个通用选项）。

## `Menu_battleDrawIcon17` 的图标顺序与宽度；页脚只认这些预定义图标，不接受自定义文本。
enum Glyph {
	OK, BACK, DELETE, EQUIP, PASSIVE, MIX, ENCHANT, PRESENT, FAVOURITE, CHECK,
	DETAIL, SEND,
}
const GLYPH_WIDTHS := [15, 31, 36, 38, 40, 24, 42, 36, 42, 35, 15, 29]
## 场景可预设左/右/中变体；-1 时由内部 `icon` 记录上一次变体。
@export var preset_kind := -1

var icon := 0


func _configure_kind(catalog: Object, kind: int) -> bool:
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


## 三个通用页脚组件用：固定变体，只由 `Glyph` 枚举决定图标。
func configure_option(catalog: Object, glyph: Glyph) -> bool:
	var kind := preset_kind if preset_kind >= 0 else icon
	if not _configure_kind(catalog, kind):
		return false
	var variants := [$Accept, $Back, $Middle]
	var variant: Node2D = variants[clampi(kind, 0, variants.size() - 1)]
	var sheet := catalog.load_sprite("common/ui_battle/frame-017") as AtlasTexture
	if sheet == null:
		return false
	var width: int = int(GLYPH_WIDTHS[glyph])
	var left := 0
	for index in range(int(glyph)):
		left += int(GLYPH_WIDTHS[index])
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet.atlas
	atlas.region = Rect2(sheet.region.position + Vector2(left, 0), Vector2(width, 8))
	var label_icon := variant.get_node("Icon") as TextureRect
	# 按钮尺寸、帧、图标位置都在 `.tscn` 固定；这里只换枚举对应的图集区域。
	label_icon.texture = atlas
	return true
