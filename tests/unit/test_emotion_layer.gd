extends "res://tests/unit/gut_case.gd"

## 剧情镜头移动后的 NPC 头顶表情。原生 `Field_Emoticon_procDraw` 由 `Object_drawSPRITE`
## 以**屏幕坐标**调用（`a1 = x`、`a2 = y − n40`，NPC 的 n40 = 50、怪物 40），也就是
## 「角色世界坐标 − 镜头原点」；它属于对象层，跟着 `Object_procDRAW` 一起被 HUD／对话框压住，
## 不能单独提到 UI 层上面（否则运镜时表情会从剧情遮罩／窗口里露出来）。

const ActorScene = preload("res://game/field/actors/actor/actor.tscn")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
## `field_runtime._position_camera()` 把 World 摆到 `(200,120) − 镜头中心`。
const SCREEN_CENTER := Vector2(200, 120)
const EMOTION_LIFT := Vector2(0, -50)

var _world: Node2D
var _actor: Node2D
var _emotion: Node2D


func before_each() -> void:
	super()
	_world = Node2D.new()
	_world.position = SCREEN_CENTER - Vector2(100, 50)
	add_child_autofree(_world)
	_actor = ActorScene.instantiate()
	_actor.position = Vector2(48, 88)
	_world.add_child(_actor)
	_emotion = _actor.get_node("Emotion")


## 镜头原点 (100,50)：角色世界坐标 (48,88) → 屏幕 (48,88) − (100,50)，再抬 50 px。
func test_emotion_screen_point_is_world_minus_camera_origin() -> void:
	var camera_origin := Vector2(100, 50)
	var parent_offset := _world.get_global_position() - _world.position
	assert_eq(_emotion.get_global_position() - parent_offset,
		SCREEN_CENTER - camera_origin + _actor.position + EMOTION_LIFT,
		"屏幕点 = 角色世界坐标 − 镜头原点 − 50")


## 镜头右移 70、下移 60：表情要跟着移动同样的屏幕距离，不能留在原地。
func test_emotion_follows_the_moved_camera() -> void:
	var before := _emotion.get_global_position()
	_world.position -= Vector2(70, 60)
	assert_eq(_emotion.get_global_position() - before, Vector2(-70, -60),
		"镜头位移多少，表情的屏幕点就跟着移多少")


## 表情属于对象层：不单独提 z（继承 actor 的 z 30），会被 HUD／对话框／剧情遮罩按绘制序压住。
func test_emotion_stays_in_the_object_layer() -> void:
	assert_true(_emotion.z_as_relative, "表情不设绝对 z")
	assert_eq(_effective_z(_emotion), _effective_z(_actor), "与角色同层")
	assert_eq(_effective_z(_emotion.get_node("NamePlate")), _effective_z(_actor), "名字条同层")
	var field: Node = FieldScene.instantiate()
	assert_lt(_effective_z(_emotion), _effective_z(field.get_node("ChatView")), "在对话框之下")
	assert_lt(_effective_z(_emotion), _effective_z(field.get_node("Cover")), "在剧情遮罩之下")
	assert_lt(_effective_z(_emotion), _effective_z(field.get_node("HeroSummary")), "在 HUD 之下")
	field.free()


func test_name_plate_uses_object_delta_for_linear_open_and_close() -> void:
	_emotion.present({}, false, func(_error: String) -> void: pass, true, "NPC")
	var plate: Control = _emotion.get_node("NamePlate")
	_emotion.advance(0.1)
	var bar_height := plate.size.y
	_emotion.advance(0.025)
	var halfway_height := plate.size.y
	_emotion.advance(0.0)
	assert_almost_eq(plate.size.y, halfway_height, 0.001, "零时间不推进名字条")
	_emotion.advance(0.025)
	assert_almost_eq(halfway_height, (bar_height + plate.size.y) / 2.0, 0.01,
		"展开的中间帧按时间线性插值")
	_emotion.present({}, false, func(_error: String) -> void: pass, false, "NPC")
	_emotion.advance(0.15)
	assert_false(plate.visible, "离开后收窗完成才隐藏")


func test_dialogue_gates_name_plate_rendering_without_closing_it() -> void:
	var report := func(_error: String) -> void: pass
	var plate: Control = _emotion.get_node("NamePlate")
	_emotion.present({}, false, report, true, "NPC")
	_emotion.advance(0.3)
	var phase: float = plate.geometry_phase
	_emotion.present({}, false, report, true, "NPC", 0, true)
	assert_eq(plate.modulate.a, 0.0, "对话期间立即阻止名字条及其子节点绘制")
	_emotion.present({}, false, report, true, "NPC", 0, false)
	assert_eq(plate.modulate.a, 1.0, "关闭对话后恢复绘制")
	assert_eq(plate.geometry_phase, phase, "对话切换不重开名字条动画")


## `z_as_relative` 的累加：子树里最高的那个有效层就是它画到哪一层。
func _effective_z(item: CanvasItem) -> int:
	var z := 0
	var node: Node = item
	while node is CanvasItem:
		var canvas := node as CanvasItem
		z += canvas.z_index
		if not canvas.z_as_relative:
			break
		node = node.get_parent()
	return z
