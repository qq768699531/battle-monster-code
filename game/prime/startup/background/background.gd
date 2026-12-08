extends Node2D
## 标题背景：只更新投影与颜色，不改 Scene 几何。
## LOGO 状态 `Fill` 填白（原版开机画面就是白底），其余场景填黑。
const Runtime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
var scene := -1
var captured: Texture2D

func present(next_scene: int, texture: Texture2D) -> void:
	scene = next_scene
	captured = texture
	if scene == Runtime.LOGO:
		$Fill.color = Color.WHITE
	else:
		$Fill.color = Color.BLACK
	$Capture.texture = captured
	# 原生 `Prime_Title_Capture` 只把标题画面叠一层 50% 黑，不再做边缘渐隐；
	# 抓取图本身就是整屏的标题画面，没有需要遮的矩形边。
	$Capture.visible = scene >= Runtime.SAVE_SELECT and captured != null
