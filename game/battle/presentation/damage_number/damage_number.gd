extends Control
## 原生命中伤害数字：`Param_dmgNUMBER` 在受击怪物处新建 kind 14 对象并播 ANI 40／41
## （`obj/b_effect.ani` 里这两条动作各 10 帧、无图层，只用来计时）。数字本身由
## `Param_activeDraw` 从 `obj/b_number.fbm` 逐位绘制：
## 字形分档、字距和逐位上升由 number_glyphs 组件负责。
## 场景 damage 统一控制伤害／暴击／治疗／MISS 的淡入、停留与淡出；
## 保留原生 10 × 50 ms 的寿命，新增首个 50 ms 淡入并在 0.5 秒完全透明，
## 这是连续化演出选择，并非原生淡入曲线。AnimationPlayer 是唯一时钟，
## 字形组件只消费其步骤，完成信号隐藏整组；复用槽位时重播同一片段。

const NumberGlyphs = preload("res://game/battle/presentation/number_glyphs/number_glyphs.gd")
const RISE = NumberGlyphs.RISE

@onready var digits: NumberGlyphs = $Digits
@onready var animation_player: AnimationPlayer = $AnimationPlayer

## 最近一次显示的数值与分档，供回归断言使用。
var value := 0
var kind: StringName = &"damage"
var digit_count: int:
	get:
		return digits.digit_count


func present(at: Vector2, amount: int, display_kind: StringName = &"damage") -> void:
	value = maxi(0, amount)
	kind = display_kind
	digits.present(value, kind)
	position = at
	visible = true
	animation_player.stop()
	animation_player.play(&"damage")
	animation_player.advance(0.0)


func _ready() -> void:
	visible = false


func _process(_delta: float) -> void:
	if animation_player.is_playing():
		var clip := animation_player.get_animation(&"damage")
		var age := int(animation_player.current_animation_position / clip.step)
		digits.advance_digits(mini(age, int(clip.get_meta("frame_count")) - 1))


func _animation_finished(_name: StringName) -> void:
	visible = false
