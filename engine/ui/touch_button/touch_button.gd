@tool
extends Control
## 触控按钮：透明度/材质/位移由共用动画（idle／press）驱动，脚本只切换状态。
## 常亮（原生 `GRP_MODE_BRIGHT`）是**唯一例外**：原生按帧号算亮度（不是关键帧动画），
## 所以那一路由 `_process` 自己走时钟，见 `_apply_pulse`。

@export var base_texture: Texture2D
@export var icon_texture: Texture2D
@export var base_offset := Vector2.ZERO
@export var icon_offset := Vector2.ZERO
@export var base_flip_h := false
@export var base_flip_v := false
@export var icon_flip_h := false
@export var icon_flip_v := false
@export var key := 0
@export var style_mask := 0
@export var press_offset := Vector2.DOWN
@export_range(0.0, 1.0) var press_amount := 0.0:
	set(value):
		press_amount = value
		if is_node_ready():
			$Anchor/Visuals.position = press_offset * value
## 常亮时挂到 Base／Icon 两层上的材质：`native_mode = 8` 的读屏混合，亮度参数每帧写。
## 场景里给的就是动画时代留下的 `BrightMode` 子资源（`resource_local_to_scene`，每个实例一份）。
@export var bright_material: ShaderMaterial

@onready var sprites: Array[Sprite2D] = [$Anchor/Visuals/Base, $Anchor/Visuals/Icon]

## 常亮一轮 8 个原生帧：`EFC_mainTouchDRAW` 用 `frames_since_canvas_change` 取样，
## 8 × 0.05 秒 = 0.4 秒一圈；取样值 64／0／64／128 只是这 0→128→0 三角波的量化痕迹。
const PULSE_SECONDS := 0.4
## 亮度上限：`v18 = (t − 1) << 6` 在 `t = 3` 处的 128。
const PULSE_PEAK := 128.0
## 半透明档：原生 `JC_grpSetMODE(GRP_MODE_ALPHA128, 0)` 的 128/256。
const IDLE_ALPHA := 0.5
## 常亮峰值：原生 `EFC_mainTouchBUTTON2:73` 见到当前像素操作是 BRIGHT 就跳过 ALPHA128，
## AUTO 键按不透明画。
const PULSE_ALPHA := 1.0

var _pressed := false
var _bright := false
## 常亮时钟；负数表示不在常亮（`_process` 平时什么都不做）。
var _pulse_seconds := -1.0


func _ready() -> void:
	if base_texture != null:
		sprites[0].texture = base_texture
		sprites[0].offset = base_offset
		sprites[0].flip_h = base_flip_h
		sprites[0].flip_v = base_flip_v
	if icon_texture != null:
		sprites[1].texture = icon_texture
		sprites[1].offset = icon_offset
		sprites[1].flip_h = icon_flip_h
		sprites[1].flip_v = icon_flip_v


func set_pressed(pressed: bool) -> void:
	if _pressed == pressed:
		return
	_pressed = pressed
	_apply_animation()


## 常亮状态：原生 `EFC_mainTouchDRAW:138-162` 在自动战斗（`BattleData + 24 == 1`）时先
## `JC_grpSetMODE(GRP_MODE_BRIGHT, v18)` 再画 AUTO 键，`v18` 由帧号算出（64／0／64／128），
## 也就是亮度在 0 与 128 之间来回、一轮 8 帧。这里每帧写 `native_brightness`，
## 让亮度与不透明度同步呼吸（峰值就是原生的不透明亮键，谷值回到 idle 的半透明）。
func set_bright(bright: bool) -> void:
	if _bright == bright:
		return
	_bright = bright
	_pulse_seconds = 0.0 if bright else -1.0
	_apply_animation()


func _process(delta: float) -> void:
	if _pulse_seconds < 0.0:
		return
	_pulse_seconds = fmod(_pulse_seconds + delta, PULSE_SECONDS)
	_apply_pulse()


## 一个周期的三角波：0 → 128 → 0。亮度只走材质参数，透明度同时从 idle 的 0.5 拉到 1.0：
## 半透明底上的亮度差被混色吃掉一半，只呼吸亮度几乎看不出来。
func _apply_pulse() -> void:
	var triangle := 1.0 - absf(2.0 * (_pulse_seconds / PULSE_SECONDS) - 1.0)
	if bright_material != null:
		bright_material.set_shader_parameter("native_brightness", int(round(PULSE_PEAK * triangle)))
	for sprite: Sprite2D in sprites:
		sprite.material = bright_material
	$Anchor/Visuals/BaseCopy.visible = bright_material != null
	$Anchor/Visuals/IconCopy.visible = bright_material != null
	$Anchor/Visuals.modulate.a = lerpf(IDLE_ALPHA, PULSE_ALPHA, triangle)
	$Anchor/Visuals.position = Vector2.ZERO


func _apply_animation() -> void:
	# 原生 `EFC_mainTouchBUTTON2:73`：当前像素操作已是 `PIXEL_OPERATION_BRIGHT` 时跳过按下高亮，
	# 所以常亮优先于按下。
	if _bright:
		# 常亮不交给关键帧：亮度是原生按帧号算的（见 `_process`），片段只留给 idle／press。
		$AnimationPlayer.stop()
		_apply_pulse()
		return
	for sprite: Sprite2D in sprites:
		sprite.material = null
	$Anchor/Visuals/BaseCopy.visible = false
	$Anchor/Visuals/IconCopy.visible = false
	var clip: StringName = &"press" if _pressed else &"idle"
	if $AnimationPlayer.current_animation == clip:
		return
	$AnimationPlayer.play(clip)
	$AnimationPlayer.advance(0)
