extends Node2D
## 标题菜单单项（图 + 文字）。

const TITLE_SHINE = preload("res://game/prime/title/title_item/title_shine.gdshader")
const TITLE_GLEAM = preload("res://game/prime/title/title_item/title_gleam.webp")

var _shine_material: ShaderMaterial
var _base_y := 109.0
var _selected := false
var _interactive := false
var _dark_texture: Texture2D
var _bright_texture: Texture2D
var bounce_offset := 12.0:
	set(value):
		bounce_offset = value
		if is_node_ready():
			_apply_position()
var flash_phase := -1:
	set(value):
		flash_phase = value
		if is_node_ready():
			_shine_material.set_shader_parameter("phase", value)
			$Shine.visible = value >= 0
var selected_bright := false:
	set(value):
		selected_bright = value
		if is_node_ready():
			_apply_selection()


func _ready() -> void:
	# 每个按钮一份材质实例：闪光相位是逐按钮的，共用材质会一起闪。
	_shine_material = ShaderMaterial.new()
	_shine_material.shader = TITLE_SHINE
	_shine_material.set_shader_parameter("gleam_tex", TITLE_GLEAM)
	_shine_material.set_shader_parameter("phase", -1)
	# 闪光层压在文字之上：原生先 `JC_fntDrawChars` 再画白块/贴片，白块会盖住字。
	$Shine.material = _shine_material
	$Shine.hide()

func present(_item: Dictionary, text: String, texture: Texture2D) -> void:
	_dark_texture = texture
	$Image.show()
	$Label.text = text
	$Label.show()
	_apply_selection()


func set_menu_pose(base_y: float, opacity: float, shown: bool, selected: bool,
		interactive: bool, bright_texture: Texture2D) -> void:
	_base_y = base_y
	_bright_texture = bright_texture
	var changed := selected != _selected or interactive != _interactive
	_selected = selected
	_interactive = interactive
	visible = shown
	modulate.a = opacity
	if changed:
		$AnimationPlayer.stop()
		flash_phase = -1
		selected_bright = false
		if selected and interactive:
			$AnimationPlayer.play(&"highlight")
			$AnimationPlayer.advance(0)
	_apply_position()
	_apply_selection()


func reset_menu() -> void:
	$AnimationPlayer.stop()
	_selected = false
	_interactive = false
	flash_phase = -1
	selected_bright = false
	hide()


func _apply_position() -> void:
	var offset := 0.0
	if _selected and _interactive:
		offset = 11.0 - bounce_offset
	position = Vector2(200, _base_y + offset)


func _apply_selection() -> void:
	var bright := _selected and _interactive and selected_bright
	if bright:
		$Image.texture = _bright_texture
	else:
		$Image.texture = _dark_texture
	$Shine.texture = $Image.texture
	var color := Color("#7b7b7b")
	if bright:
		color = Color.WHITE
	$Label.add_theme_color_override("font_color", color)


func hit_rect() -> Rect2:
	var area: Control = $HitArea
	return Rect2(to_global(area.position), area.size)
