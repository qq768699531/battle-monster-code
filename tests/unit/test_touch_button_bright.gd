extends "res://tests/unit/gut_case.gd"

## 触控按钮的常亮（原生 `GRP_MODE_BRIGHT`，自动战斗时的 AUTO 键）：
## 原生不是关键帧动画，而是每帧按帧号算亮度（`EFC_mainTouchDRAW:140-161`），一轮 8 帧
## 在 0 与 128 之间来回。这里同样由 `touch_button._process` 逐帧写材质参数，并且透明度
## 跟着亮度从 idle 的 0.5 拉到 1.0（原生常亮按不透明画，见 `EFC_mainTouchBUTTON2:73`）。

const BUTTON_SCENE := "res://engine/ui/touch_button/touch_button.tscn"


func _button() -> Control:
	var button: Control = (load(BUTTON_SCENE) as PackedScene).instantiate()
	add_child_autofree(button)
	return button


func _brightness(button: Control) -> int:
	return int(button.bright_material.get_shader_parameter("native_brightness"))


func test_bright_state_breaths_every_frame() -> void:
	var button := _button()
	button.set_bright(true)
	var material: ShaderMaterial = button.bright_material
	assert_not_null(material, "场景要给 bright_material（常亮材质）")
	assert_eq(button.sprites[0].material, material, "常亮时两层精灵都挂亮材质")
	assert_eq(_brightness(button), 0, "常亮起点亮度为 0")
	# 手动推进时钟（用例里不发帧，避免引擎的 _process 插进来）：
	button._process(0.1)
	var quarter := _brightness(button)
	button._process(0.1)
	var peak := _brightness(button)
	var peak_alpha: float = button.get_node("Anchor/Visuals").modulate.a
	button._process(0.2)
	var trough := _brightness(button)
	var trough_alpha: float = button.get_node("Anchor/Visuals").modulate.a
	assert_true(quarter > 0 and quarter < 128 and peak > quarter,
		"亮度要沿周期往上走（呼吸），四分之一处 %d、半周期处 %d" % [quarter, peak])
	assert_eq(peak, 128, "半周期处到峰值 128")
	assert_eq(trough, 0, "一个周期回到 0")
	assert_true(peak_alpha == 1.0 and trough_alpha == 0.5,
		"透明度跟着呼吸：峰值不透明（原生 BRIGHT）、谷值回到 idle 的 0.5")


func test_turning_bright_off_returns_to_idle_look() -> void:
	var button := _button()
	button.set_bright(true)
	button.set_bright(false)
	assert_eq(button.sprites[0].material, null, "关掉常亮要摘掉亮材质")
	assert_false(button.get_node("Anchor/Visuals/BaseCopy").visible, "读屏拷贝点也要收起")
	assert_eq(button.get_node("Anchor/Visuals").modulate.a, 0.5, "回到 idle 的半透明")
	assert_eq(button.get_node("AnimationPlayer").current_animation, &"idle", "回 idle 片段")
