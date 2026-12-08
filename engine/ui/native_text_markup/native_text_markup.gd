extends RefCounted
## 原生正文控制码的唯一解析处：`#C` 换调色板下标、`#P` 定义调色板、`[color=#RRGGBB]` 段色。
##
## 消息栈、对话正文及通用文字排版都从这里取段，不再各自扫一遍字符串：
## - `segments()`：切成「颜色 + 可见文本」段（消息栈、对话正文按段绘制）；
## - `visible_text()`：去掉所有码的可见正文（量宽度、折行）；
## - `to_markup()`：把两种控制码改写成 `[color=…]` 段色标记，交给 `NativeTextLayout` 排版。
##
## `#C<十六进制>` 换调色板下标（`JC_fntDrawText:265-274`），同时清掉正在生效的段色覆盖；
## `#P<3 位十六进制>` 改本段文本的调色板副本（`JC_fntSetPALETTE@0x20CC0:14-33`）后不画字形；
## `[color=#RRGGBB]` 开标记直接设色、`[/color]` 回到默认白。控制码与标记都不进可见文本。

## 行内换色控制码的前缀：`#C` + 1 位十六进制调色板下标。
const COLOR_CODE_PREFIX := "#C"
## 一个控制码占的字节数（`0x21D94:271` 的 `initial_byte_offset_3 += 3`）。
const COLOR_CODE_LENGTH := 3
## 调色板定义码的前缀：`#P` + 3 位十六进制 = 一条 5 字节、下标从 0 起逐条递增。
const PALETTE_CODE_PREFIX := "#P"
## 一条定义码占的字节数（`JC_fntSetPALETTE@0x20CC0:27`）。
const PALETTE_CODE_LENGTH := 5
## 3 位十六进制数字相对 `#P` 起点的偏移。
const PALETTE_CODE_RED_OFFSET := 2
const PALETTE_CODE_GREEN_OFFSET := 3
const PALETTE_CODE_BLUE_OFFSET := 4
## `JC_fntSetPALETTE@0x20CC0:28` 的 `(r << 20) | (g << 12) | (16 * b)`。
const PALETTE_CODE_RED_SHIFT := 20
const PALETTE_CODE_GREEN_SHIFT := 12
const PALETTE_CODE_BLUE_SCALE := 16
## 调色板可写条目数（`JC_fntSetRGB@0x20C78:7` 只接受 `palette_index <= 0xF`）。
const PALETTE_INDEX_LIMIT := 0x10
## 翻译资源的段色开标记：`[color=#RRGGBB]`。
const COLOR_SPAN_OPEN_PREFIX := "[color="
## 段色闭标记，回到 `DEFAULT_COLOR_INDEX` 的颜色。
const COLOR_SPAN_CLOSE := "[/color]"
## 开标记的总长度：`[color=`(7) + `#RRGGBB`(7) + `]`(1)。
const COLOR_SPAN_OPEN_LENGTH := 15
const COLOR_SPAN_HASH_PREFIX := "#"
const COLOR_SPAN_HEX_LENGTH := 6
const COLOR_SPAN_TERMINATOR := "]"
## 正文默认调色板下标：`Game_infoDraw:87` 每帧先 `JC_fntSetRGB(0, 0xFFFFFF)`。
const DEFAULT_COLOR_INDEX := 0
## 原生字体调色板 `FontData.rgb_palette_resource` 的 16 条 0xRRGGBB。
const PALETTE_RGB := {
	0: 0xFFFFFF,  # `Game_infoDraw:87` 每帧写白
	1: 0x000000,  # 从未写入，零初始化
	2: 0x000000,
	3: 0x000000,
	4: 0x000000,
	5: 0xFFFF00,  # `Item_Initialize:28`（任务名／道具名用 `#C5`）
	6: 0xFFFFFF,  # `Item_stdGradeRGB` 品级 0
	7: 0xC676FB,  # 品级 1
	8: 0xFCCF45,  # 品级 2
	9: 0xFF2020,  # 品级 3
	10: 0x20C0B2,  # `Ball_stdGradeRGB` 品级 0
	11: 0x226BFF,  # 球品级 1
	12: 0xFD7139,  # 球品级 2
	13: 0xB85EF3,  # 球品级 3
	14: 0x60A22A,  # 球品级 4
	15: 0xFCCF45,  # 球品级 5
}
const PALETTE_RED_SHIFT := 16
const PALETTE_GREEN_SHIFT := 8
const PALETTE_BYTE_MASK := 0xFF


## `0xRRGGBB` → Color（`JC_fntGetRGB@0x20C38:5-7` 的三字节拼装）。
static func rgb_color(rgb: int) -> Color:
	return Color8((rgb >> PALETTE_RED_SHIFT) & PALETTE_BYTE_MASK,
		(rgb >> PALETTE_GREEN_SHIFT) & PALETTE_BYTE_MASK, rgb & PALETTE_BYTE_MASK)


## 调色板下标 → 颜色（下标 > 15 取黑）。
static func palette_color(index: int) -> Color:
	return rgb_color(int(PALETTE_RGB.get(index, 0)))


## 把「控制码／段色标记」切成「颜色 + 可见文本」段。段里带解析当时的 `0xRRGGBB`。
static func segments(text: String, default_rgb: int = 0xFFFFFF) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	# 调色板副本：原生 `#P` 改写 `FontData.rgb_palette_resource`，只对本次文本生效。
	var palette: Dictionary = {}
	for index: int in PALETTE_RGB:
		palette[index] = PALETTE_RGB[index]
	palette[DEFAULT_COLOR_INDEX] = default_rgb
	var palette_definition_count := 0
	var color_index := DEFAULT_COLOR_INDEX
	# 段色标记生效期间直接给 `0xRRGGBB`；null 表示按调色板下标取色。
	var span_rgb: Variant = null
	var chunk := ""
	var cursor := 0
	while cursor < text.length():
		if _is_color_code(text, cursor):
			if not chunk.is_empty():
				result.append(_segment(chunk, color_index, palette, span_rgb))
				chunk = ""
			color_index = _hex_value(text[cursor + COLOR_CODE_PREFIX.length()])
			# 后写的 `#C` 覆盖段色：调用方会把 `#C5`–`#C9` 填进 `[color=…]` 包裹的记录里。
			span_rgb = null
			cursor += COLOR_CODE_LENGTH
			continue
		if _is_palette_code(text, cursor):
			if not chunk.is_empty():
				result.append(_segment(chunk, color_index, palette, span_rgb))
				chunk = ""
			if palette_definition_count < PALETTE_INDEX_LIMIT:
				palette[palette_definition_count] = _palette_code_rgb(text, cursor)
			palette_definition_count += 1
			cursor += PALETTE_CODE_LENGTH
			continue
		if _is_color_span_open(text, cursor):
			if not chunk.is_empty():
				result.append(_segment(chunk, color_index, palette, span_rgb))
				chunk = ""
			span_rgb = _color_span_rgb(text, cursor)
			cursor += COLOR_SPAN_OPEN_LENGTH
			continue
		if _is_color_span_close(text, cursor):
			if not chunk.is_empty():
				result.append(_segment(chunk, color_index, palette, span_rgb))
				chunk = ""
			color_index = DEFAULT_COLOR_INDEX
			span_rgb = null
			cursor += COLOR_SPAN_CLOSE.length()
			continue
		chunk += text[cursor]
		cursor += 1
	if not chunk.is_empty():
		result.append(_segment(chunk, color_index, palette, span_rgb))
	return result


## 去掉控制码与段色标记后的可见文本（量宽度、折行只认它）。
static func visible_text(text: String) -> String:
	var result := ""
	for segment: Dictionary in segments(text):
		result += String(segment.text)
	return result


## 正文里是否含任意一种控制码／段色标记。
static func has_codes(text: String) -> bool:
	return text.contains(COLOR_CODE_PREFIX) or text.contains(PALETTE_CODE_PREFIX) \
		or text.contains(COLOR_SPAN_OPEN_PREFIX)


## 把控制码改写成 `[color=#RRGGBB]…[/color]` 段色标记：`NativeTextLayout` 与 `Layout.wrap_text`
## 都认这种标记（零宽、可跨行重开），折行、排版与绘制共用同一条路径。
## 默认白以外的段各自包一层；相邻段颜色相同也各自闭合，标记不会互相嵌套。
static func to_markup(text: String, default_color: Color = Color.WHITE) -> String:
	if not has_codes(text):
		return text
	var default_rgb := default_color.to_rgba32() >> 8
	var result := ""
	for segment: Dictionary in segments(text, default_rgb):
		var chunk := String(segment.text)
		var rgb := int(segment.rgb)
		if rgb == default_rgb:
			result += chunk
		else:
			result += "[color=#%s]%s%s" % [
				("%06X" % rgb), chunk, COLOR_SPAN_CLOSE]
	return result


static func _segment(chunk: String, color_index: int, palette: Dictionary,
		span_rgb: Variant) -> Dictionary:
	var rgb: int
	if span_rgb != null:
		rgb = int(span_rgb)
	else:
		rgb = int(palette.get(color_index, 0))
	return {"text": chunk, "color_index": color_index, "rgb": rgb}


static func _is_color_code(text: String, cursor: int) -> bool:
	return text.substr(cursor, COLOR_CODE_PREFIX.length()) == COLOR_CODE_PREFIX \
		and cursor + COLOR_CODE_LENGTH <= text.length()


static func _is_palette_code(text: String, cursor: int) -> bool:
	return text.substr(cursor, PALETTE_CODE_PREFIX.length()) == PALETTE_CODE_PREFIX \
		and cursor + PALETTE_CODE_LENGTH <= text.length()


static func _is_color_span_open(text: String, cursor: int) -> bool:
	if text.substr(cursor, COLOR_SPAN_OPEN_PREFIX.length()) != COLOR_SPAN_OPEN_PREFIX:
		return false
	if cursor + COLOR_SPAN_OPEN_LENGTH > text.length():
		return false
	var hex_offset := cursor + COLOR_SPAN_OPEN_PREFIX.length() + COLOR_SPAN_HASH_PREFIX.length()
	if text[cursor + COLOR_SPAN_OPEN_PREFIX.length()] != COLOR_SPAN_HASH_PREFIX:
		return false
	if text[cursor + COLOR_SPAN_OPEN_LENGTH - COLOR_SPAN_TERMINATOR.length()] != COLOR_SPAN_TERMINATOR:
		return false
	return text.substr(hex_offset, COLOR_SPAN_HEX_LENGTH).is_valid_hex_number()


static func _color_span_rgb(text: String, cursor: int) -> int:
	return text.substr(cursor + COLOR_SPAN_OPEN_PREFIX.length() + COLOR_SPAN_HASH_PREFIX.length(),
		COLOR_SPAN_HEX_LENGTH).hex_to_int()


static func _is_color_span_close(text: String, cursor: int) -> bool:
	return text.substr(cursor, COLOR_SPAN_CLOSE.length()) == COLOR_SPAN_CLOSE


static func _palette_code_rgb(text: String, cursor: int) -> int:
	var red := _hex_value(text[cursor + PALETTE_CODE_RED_OFFSET])
	var green := _hex_value(text[cursor + PALETTE_CODE_GREEN_OFFSET])
	var blue := _hex_value(text[cursor + PALETTE_CODE_BLUE_OFFSET])
	return (red << PALETTE_CODE_RED_SHIFT) | (green << PALETTE_CODE_GREEN_SHIFT) \
		| (PALETTE_CODE_BLUE_SCALE * blue)


static func _hex_value(character: String) -> int:
	var code := character.unicode_at(0)
	var digit := code - "0".unicode_at(0)
	if digit >= 0 and digit <= 9:
		return digit
	var lower := code - "a".unicode_at(0)
	if lower >= 0 and lower <= 5:
		return lower + 10
	var upper := code - "A".unicode_at(0)
	if upper >= 0 and upper <= 5:
		return upper + 10
	return 0
