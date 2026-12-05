extends Node2D
## 标题主菜单展示层。

@onready var prompt: Sprite2D = $Prompt


func _ready() -> void:
	hide()


func present(paint: Dictionary) -> void:
	visible = paint.scene == 10
	if not visible:
		return
	$Version.visible = paint.menu_open
	# 原生 `Prime_Title_DrawPrompt`：入场约 0.85 s 后出现，淡入淡出在 50 ms 采样点之间插值。
	var elapsed := float(paint.get("title_time_s", 0.0))
	var prompt_from := 0.85
	prompt.visible = not paint.menu_open and elapsed > prompt_from
	if prompt.visible:
		var phase := fmod((elapsed - prompt_from) / FramePacing.NATIVE_FRAME_SECONDS, 8.0)
		prompt.modulate.a = (64 * phase if phase <= 4 else 512 - 64 * phase) / 256.0
