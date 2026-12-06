extends Control
## 战斗转场：抓取当前画面，播放准备动画，再交接战斗并完成淡出。
##
## 原生分两段：`Game_Ready_Battle_mPaint`（接触后的「战斗准备」动画 15 帧）
## 之后 `BattleCanvas_init` 进 `BATTLE_STATE_READY`，由
## `Battle_Ready_mPaint` 用 5 帧把黑幕 alpha 从 256 收到 0（就是「淡出战斗准备动画」），
## 同时 BATTLE／MONSTER 两个图案每帧右移 10px；`Battle_Ready_mRun` 在
## `run_counter > 5` 才切 `BATTLE_STATE_BASIC` 正式开打。
## 场景 Timeline 驱动子动画：缩放、遮罩、艺术字进场及退场位移和透明度连续线性插值，
## 保留原生采样点与两段时长；可见性、精灵帧序列和音效触发仍是离散事件。

signal battle_ready
signal completed
signal effect_requested(resource_id: int)
signal captured(image: Image)

var effect_played := false
var finished := false

@onready var timeline: AnimationPlayer = $Timeline
@onready var snapshot: TextureRect = $Snapshot
@onready var shade: ColorRect = $Shade
@onready var hero_visual: Node2D = $Hero
@onready var runner: Node2D = $Runner


func capture(hero: Vector2) -> void:
	hide()
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return
	start(get_viewport().get_texture().get_image(), hero)


func start(image: Image, hero: Vector2) -> void:
	effect_played = false
	finished = false
	_present_snapshot(image, hero)
	captured.emit(image)
	show()
	timeline.play("encounter")


func _present_snapshot(image: Image, hero: Vector2) -> void:
	snapshot.texture = ImageTexture.create_from_image(image)
	snapshot.material.set_shader_parameter("hero_uv", hero / Vector2(399, 239))


func _play_effect() -> void:
	if not effect_played:
		effect_played = true
		effect_requested.emit(124)


## 「战斗准备」播完：先让战斗界面在下面开起来，再播淡出（黑幕 256 → 0 + 图案右移）。
func _finished(animation: StringName) -> void:
	if animation == &"encounter":
		battle_ready.emit()
		timeline.play("ready")
		return
	if not finished:
		finished = true
		completed.emit()
