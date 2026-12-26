extends Node2D
## 捕捉演出的唯一时间轴在 capture_sequence.tscn。Battle_Capture_Hide_mRun 退场 6 帧，
## Battle_Capture_Action_mRun 待机 6 帧，Battle_Hero_procNext 在 16 帧投球结束时请求判定。
## 结果第 0 帧播 b_effect，成功第 21 帧入包，失败第 21 帧隐藏目标、第 27 帧判逃走。
## 第 31／28 帧后打开结果窗。关窗时队友按 Battle_Position_init 的淡入档回场。
signal entered
signal thrown
signal obtained
signal failed
signal finished

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const HERO := "hero/h_b_01"
const THROW_ACTION := 1  ## Battle_Hero_procAction 将原生动作 18 映射到 ANI 1。
## Battle_Capture_Action_mRun 在结果子状态首帧播放的 b_effect 动作。
enum Effect { SUCCESS = 37, FAILURE = 38 }

@onready var player: AnimationPlayer = $AnimationPlayer
@onready var hero: Node2D = $Hero
@onready var burst: Node2D = $Target/Burst
@onready var _mark: Marker2D = $Target

var _actors: Array = []
var _target := -1
var _origin: Vector2

## 场上对象由战斗场地持有，离散属性轨只在关键点分发给本次选中的对象。
var retreat: float:
	set(value):
		for index in _actors.size():
			if index != _target:
				_actors[index].motion_offset = Vector2(-value if index < 3 else value, 0)

var others_alpha: float:
	set(value):
		for index in _actors.size():
			if index != _target:
				_actors[index].modulate.a = value

var target_alpha: float:
	set(value):
		if _target >= 0:
			_actors[_target].modulate.a = value


func _ready() -> void:
	# 淡入由演出控制，投球图层仍保留原始加色混合。
	hero.set_alpha_locked(true)


func begin(actors: Array, target: int, origin: Vector2) -> void:
	reset()
	MonsterAnimation.warm(HERO)
	_actors = actors
	_target = target
	_origin = origin
	_actors[target].motion_offset = Vector2.ZERO
	player.play(&"throw")
	player.advance(0.0)


func _enter_stage() -> void:
	# Battle_Capture_Action_init：目标为槽 2 + 10，主角为槽 7 − 10。
	_actors[_target].motion_offset = _mark.position - _origin
	hero.visible = true
	hero.present(HERO, AniAction.Clip.IDLE, BattleSide.Code.PLAYER, true)
	entered.emit()


func _throw_ball() -> void:
	hero.present(HERO, THROW_ACTION, BattleSide.Code.PLAYER, false)


func play_result(caught: bool) -> void:
	hero.present(HERO, AniAction.Clip.IDLE, BattleSide.Code.PLAYER, true)
	player.play(&"success" if caught else &"failure")


func _success_effect() -> void:
	burst.present(Effect.SUCCESS, BattleSide.Code.ENEMY)


func _failure_effect() -> void:
	burst.present(Effect.FAILURE, BattleSide.Code.ENEMY)


func _obtain() -> void:
	obtained.emit()


func _fail() -> void:
	failed.emit()


func _clip_finished(clip: StringName) -> void:
	match clip:
		&"throw":
			thrown.emit()
		&"success", &"failure":
			finished.emit()
		&"restore":
			_actors = []
			_target = -1


func restore() -> void:
	hero.hide()
	hero.clear()
	burst.hide()
	player.play(&"restore")
	player.advance(0.0)


func reset() -> void:
	player.stop(true)
	for actor: Control in _actors:
		actor.modulate.a = 1.0
		actor.motion_offset = Vector2.ZERO
	_actors = []
	_target = -1
	hero.hide()
	hero.clear()
	burst.hide()
