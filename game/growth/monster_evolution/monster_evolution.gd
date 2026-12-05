extends Node2D
## Game_Evolve_mPaint：52 帧、每帧 50ms，第 20 帧切觉醒形态；战斗画布结束后才显示。
## 场景时间轴负责位移、透明度、圆环和特效，精灵进出场线性移动并淡入淡出。

signal finished

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const NativeLabel = preload("res://engine/ui/native_label/native_label.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const AWAKENED_SPECIES_OFFSET := 1000

var _species := 0
var _monster_name := ""

@onready var monster: MonsterAnimation = $Body/Clip/Monster
@onready var ring: Sprite2D = $Body/Clip/Ring
@onready var effect_34: Node2D = $Body/Effect34
@onready var effect_1: Node2D = $Body/Effect1
@onready var _name: NativeLabel = $Body/Name
@onready var _awakened_name_color: Color = $Body/Name.color
@onready var _window: WindowTransition = $Window
@onready var _body: Control = $Body
@onready var _backdrop: ColorRect = $Backdrop
@onready var timeline: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	_window.set_content(_body)


func start(species: int, nickname: int, assets: Node, background: Image) -> bool:
	if background == null or background.is_empty():
		push_error("进化演出缺少原有窗口的背景快照")
		return false
	(_backdrop.material as ShaderMaterial).set_shader_parameter("snapshot",
		ImageTexture.create_from_image(background))
	_species = species % AWAKENED_SPECIES_OFFSET
	var names: Dictionary = assets.text_messages("common/item_mon.dat")
	var name_key := "item_mon.group.%d.name" % _species
	if not names.has(name_key):
		push_error("进化演出缺少精灵名称：%s" % name_key)
		return false
	_monster_name = str(names[name_key])
	if nickname > 0:
		_monster_name = assets.text_message(Msg.SOURCE, Msg.Id.NICKNAME_PREFIX + nickname) + " " + _monster_name
	_window.set_title(assets.text_message(Msg.SOURCE, 132))
	_name.text = _monster_name
	if not _show_form(false):
		return false
	timeline.play("evolve")
	return true


func _show_form(awakened: bool) -> bool:
	var species := _species + (AWAKENED_SPECIES_OFFSET if awakened else 0)
	if not monster.present(MonsterAnimation.battle_identity(species), 0):
		push_error(monster.last_error)
		return false
	_name.color = _awakened_name_color if awakened else Color.WHITE
	return true


func _on_animation_finished(animation_name: StringName) -> void:
	if animation_name == &"evolve":
		finished.emit()
