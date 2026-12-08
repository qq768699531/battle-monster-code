extends RefCounted
## 原生文字排版：按原版文字单元宽高计算换行与逐字形位置。
##
## 换行直接来自正文的 `\n`。原版颜色控制码由 NativeTextMarkup 统一转换，
## 与内联 `[color=#RRGGBB]…[/color]` 标记共用排版和测宽。

const TextMarkup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")
const SPACE_WIDTH := 6.0
const SINGLE_BYTE_WIDTH := 6.0
const DOUBLE_BYTE_WIDTH := 10.0
const TEXT_CELL_HEIGHT := 10
## 正文里的颜色标记：`[color=#RRGGBB]…[/color]`，与文字一起存在翻译资源里
## （见 `wiki\index.md` 的文本一节）。原生对应 `JC_fntDrawText:265-274` 的 `#C` 换色，
## 两者在量宽度时都按零宽跳过（`JC_fntGetSPACE` 同样先跳控制码）。
const COLOR_SPAN_OPEN_PREFIX := "[color="
const COLOR_SPAN_CLOSE := "[/color]"
const COLOR_SPAN_TERMINATOR := "]"
## 开标记里 `#RRGGBB` 的长度（`#` + 6 位十六进制）。
const COLOR_SPAN_HEX_LENGTH := 7


static func single_line_position(font: Font, text: String, at: Vector2, anchor: int,
		font_size: int, cell_height: int) -> Vector2:
	var size := Vector2(single_line_width(font, text, font_size), font.get_height(font_size))
	if anchor & 3 == 1:
		at.x -= floorf(size.x / 2.0)
	elif anchor & 3 == 2:
		at.x -= size.x
	if anchor & 0x30 == 0x10:
		at.y -= cell_height / 2
	elif anchor & 0x30 == 0x20:
		at.y -= cell_height
	at.y += ceilf((cell_height - size.y) / 2.0) + font.get_ascent(font_size)
	return at


## The bitmap font measures each codepoint additively, matching the game's glyph-cell layout.
static func single_line_width(font: Font, text: String, font_size: int) -> float:
	var width := 0.0
	for index in range(text.length()):
		width += font.get_char_size(text[index].unicode_at(0), font_size).x
	return width


## 原生 `JC_fntGetSPACE`／`JC_fntDrawText:284-289` 量宽时跳过控制码；
## 颜色标记不占宽度，跨行时闭合并在下一行重新打开颜色。
static func wrap_text(text: String, width: float, font: Font, font_size: int,
		default_color: Color = Color.WHITE) -> Array[String]:
	var lines: Array[String] = []
	var source := text
	var validation := _strip_color_markup(text)
	if not validation.error.is_empty():
		push_error(validation.error)
		return lines
	if text.contains(TextMarkup.COLOR_CODE_PREFIX) or text.contains(TextMarkup.PALETTE_CODE_PREFIX):
		source = TextMarkup.to_markup(text, default_color)
	var open := ""
	for paragraph: String in source.split("\n", true):
		var line := open
		var visible := ""
		var cursor := 0
		while cursor < paragraph.length():
			var token := markup_token_at(paragraph, cursor)
			if token == COLOR_SPAN_CLOSE:
				line += token
				open = ""
				cursor += token.length()
				continue
			if not token.is_empty():
				line += token
				open = token
				cursor += token.length()
				continue
			var character := paragraph[cursor]
			if not visible.is_empty() and single_line_width(font, visible + character,
					font_size) > width:
				lines.append(_close_wrapped_color(line, open))
				line = open
				visible = ""
			line += character
			visible += character
			cursor += 1
		lines.append(_close_wrapped_color(line, open))
	return lines


static func _close_wrapped_color(line: String, open: String) -> String:
	if not open.is_empty():
		return line + COLOR_SPAN_CLOSE
	return line


## 从 `cursor` 起的一个颜色标记；不是标记时返回空串。折行与量宽度共用一个文法。
static func markup_token_at(text: String, cursor: int) -> String:
	if text.substr(cursor, COLOR_SPAN_CLOSE.length()) == COLOR_SPAN_CLOSE:
		return COLOR_SPAN_CLOSE
	if text.substr(cursor, COLOR_SPAN_OPEN_PREFIX.length()) != COLOR_SPAN_OPEN_PREFIX:
		return ""
	var close := text.find(COLOR_SPAN_TERMINATOR, cursor)
	if close < 0:
		return ""
	var literal := text.substr(cursor + COLOR_SPAN_OPEN_PREFIX.length(),
		close - cursor - COLOR_SPAN_OPEN_PREFIX.length())
	if literal.length() != COLOR_SPAN_HEX_LENGTH or not literal.begins_with("#") or \
			not literal.substr(1).is_valid_hex_number():
		return ""
	return text.substr(cursor, close + 1 - cursor)


## 去掉颜色标记后的可见正文：折行与宽度计算只认它。标记写坏时按原文返回，
## 让排版侧照常报错而不是在这里吞掉。
static func plain_text(text: String) -> String:
	var styled := _strip_color_markup(text)
	if styled.error.is_empty() and (text.contains(TextMarkup.COLOR_CODE_PREFIX) or \
			text.contains(TextMarkup.PALETTE_CODE_PREFIX)):
		styled = _strip_color_markup(TextMarkup.to_markup(text))
	if not styled.error.is_empty():
		return text
	return String(styled.text)


static func layout(text: String, font: Font, font_size: int,
		width: float = 0.0, justify: bool = false, default_color: Color = Color.WHITE) -> Dictionary:
	if font == null or font_size <= 0 or width < 0.0:
		return {"error": "Invalid native text font, size or line width."}
	var styled := _strip_color_markup(text)
	if not styled.error.is_empty():
		return styled
	if text.contains(TextMarkup.COLOR_CODE_PREFIX) or text.contains(TextMarkup.PALETTE_CODE_PREFIX):
		styled = _strip_color_markup(TextMarkup.to_markup(text, default_color))
		if not styled.error.is_empty():
			return styled
	var plain: String = styled.text
	var colors_at: Dictionary = styled.colors_at
	var lines: Array[Dictionary] = []
	var glyphs: Array[Dictionary] = []
	var line_width := 0.0
	var color: Color = default_color
	for index in range(plain.length()):
		if colors_at.has(index):
			var span: Variant = colors_at[index]
			color = default_color
			if span != null:
				color = span
		var character := plain[index]
		if character == "\n":
			lines.append(_finish_line(glyphs, line_width, width, false, justify))
			glyphs = []
			line_width = 0.0
			continue
		var codepoint := character.unicode_at(0)
		if codepoint < 32 or not font.has_char(codepoint):
			return {"error": "Native text has an unavailable glyph or control: U+%04X." % codepoint}
		# The original renderer skips leading ASCII spaces and gives each remaining space six pixels.
		if character == " " and glyphs.is_empty():
			continue
		var advance := DOUBLE_BYTE_WIDTH
		if codepoint < 128:
			advance = SINGLE_BYTE_WIDTH
		if width > 0.0 and advance > width:
			return {"error": "Native text line is narrower than a glyph."}
		if width > 0.0 and not glyphs.is_empty() and line_width + advance > width:
			lines.append(_finish_line(glyphs, line_width, width, true, justify))
			glyphs = []
			line_width = 0.0
			if character == " ":
				continue
		glyphs.append({"character": character, "x": line_width, "advance": advance,
			"color": color, "text_index": index})
		line_width += advance
	if lines.is_empty() or not plain.ends_with("\n"):
		lines.append(_finish_line(glyphs, line_width, width, false, justify))
	return {"error": "", "lines": lines}


## 剥离颜色标记，返回正文、按正文下标记录的颜色切换点以及纯文本长度。
## 颜色切换点的值为 null 表示颜色在该处回到调用方给出的默认色。
static func _strip_color_markup(text: String) -> Dictionary:
	var plain := ""
	var colors_at: Dictionary = {}
	var open := false
	var offset := 0
	while offset < text.length():
		if text.substr(offset, 7) == "[color=":
			if open:
				return {"error": "Native text color spans must not nest."}
			var close := text.find("]", offset)
			if close < 0:
				return {"error": "Native text color span is unterminated."}
			var literal := text.substr(offset + 7, close - offset - 7)
			if literal.length() != 7 or not literal.begins_with("#") or \
					not literal.substr(1).is_valid_hex_number():
				return {"error": "Native text color span requires a #RRGGBB value."}
			colors_at[plain.length()] = Color8(literal.substr(1, 2).hex_to_int(),
				literal.substr(3, 2).hex_to_int(), literal.substr(5, 2).hex_to_int())
			open = true
			offset = close + 1
			continue
		if text.substr(offset, 8) == "[/color]":
			if not open:
				return {"error": "Native text color span ends without a start."}
			colors_at[plain.length()] = null
			open = false
			offset += 8
			continue
		plain += text[offset]
		offset += 1
	if open:
		return {"error": "Native text color span is unterminated."}
	return {"error": "", "text": plain, "colors_at": colors_at}


static func _finish_line(glyphs: Array[Dictionary], natural_width: float, width: float,
		soft_wrap: bool, justify: bool) -> Dictionary:
	var trailing_space: bool = soft_wrap and not glyphs.is_empty() and glyphs[-1].character == " "
	var content_width := natural_width
	if trailing_space:
		content_width -= SPACE_WIDTH
	var spaces := 0
	for index in range(glyphs.size()):
		if glyphs[index].character == " " and not (trailing_space and index == glyphs.size() - 1):
			spaces += 1
	var remaining := 0
	if justify and soft_wrap:
		remaining = maxi(0, int(floorf(width - content_width)))
	var expansion := 0
	var text := ""
	for index in range(glyphs.size()):
		var glyph: Dictionary = glyphs[index]
		glyph.x += expansion
		text += glyph.character
		if remaining > 0 and glyph.character == " " and \
				not (trailing_space and index == glyphs.size() - 1):
			var extra := int(remaining / float(spaces))
			expansion += extra
			remaining -= extra
			spaces -= 1
	return {"text": text, "glyphs": glyphs, "width": content_width + expansion, "soft_wrap": soft_wrap}
