extends Control

## 名字条组件（原生 `Field_Emoticon` 的名字条）：按相位算尺寸/位置与透明度，
## 名字与图标只在相位 4 出现。页面通过 present() 传相位、文本、图标。

const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")


func present(phase: int, text: String, icon: Texture2D, has_icon := false) -> void:
	has_icon = has_icon or icon != null
	var shown := phase != 0 and phase > -4 and (not text.is_empty() or has_icon)
	visible = shown
	$Icon.visible = false
	$Name.visible = false
	if not shown:
		return
	var text_width := 0
	if not text.is_empty() and UI_THEME.default_font != null:
		text_width = ceili(UI_THEME.default_font.get_string_size(text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, UI_THEME.default_font_size).x)
	var width := maxi(24, text_width + 10 + (20 if has_icon else 0))
	var height := 24 if phase >= 4 else 12 if phase == 3 or phase == -1 else 16
	var top := -9.0 if height == 24 else -3.0 if height == 12 else -5.0
	size = Vector2(width, height)
	position = Vector2(-width / 2.0, top)
	queue_redraw()
	modulate.a = 0.5 if phase == 1 or phase == -3 else 1.0
	if phase != 4:
		return
	$Name.set("text", text)
	$Name.size = Vector2(width, 10)
	$Name.position = Vector2(10.0 if has_icon else 0.0, 7.0)
	$Name.visible = true
	if icon != null:
		$Icon.texture = icon
		$Icon.visible = true
