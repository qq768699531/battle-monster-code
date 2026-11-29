extends "res://tests/unit/gut_case.gd"

## 剧情镜头移动后的 NPC 头顶表情。原生 `Field_Emoticon_procDraw` 由 `Object_drawSPRITE`
## 以**屏幕坐标**调用（`a1 = x`、`a2 = y − n40`，NPC 的 n40 = 50、怪物 40），所以表情的屏幕点
## 是「角色世界坐标 − 镜头原点」，而且画在所有对象之后：不能被场景、剧情遮罩或对话框盖住。

const ActorScene = preload("res://game/field/actors/actor/actor.tscn")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
## `field_runtime._position_camera()` 把 World 摆到 `(200,120) − 镜头中心`（含镜头震动）。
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


## 层级：压过场景与整扇对话框（`ChatView` 200 + 内部 1–4 的相对层）、剧情遮罩
## （`MapTint` 150／`Fade` 100／`Cover` 101），但仍低于各页窗口（`field_runtime` 统一开在 250）。
func test_emotion_draws_above_the_scene_and_dialogue() -> void:
	var field: Node = FieldScene.instantiate()
	var chat: Node = field.get_node("ChatView")
	var dialogue_top := _effective_z(chat)
	for node: Node in chat.find_children("*", "CanvasItem", true, false):
		dialogue_top = maxi(dialogue_top, _effective_z(node))
	assert_false(_emotion.z_as_relative, "表情用绝对 z，不被角色 group 的 z 30 累加")
	assert_gt(_emotion.z_index, dialogue_top, "压过对话框的每一层")
	assert_gt(_emotion.z_index, field.get_node("MapTint").z_index, "压过剧情遮罩")
	assert_gt(_emotion.z_index, field.get_node("Fade").z_index, "压过剧情淡入淡出层")
	assert_lt(_emotion.z_index, 250, "仍在各页窗口（field_runtime 的 250）之下")
	assert_lt(_emotion.z_index, field.get_node("TouchView").z_index, "仍在触控层之下")
	field.free()


## 名字条只是面向提示，不能盖过对话框与确认框：固定在绝对 199（低于 `ChatView` 200 与其 204），
## 但仍高于剧情遮罩（`MapTint` 150）。表情本体（气泡／任务图标）才压过对话框。
func test_the_name_plate_stays_below_the_dialogue() -> void:
	var field: Node = FieldScene.instantiate()
	var chat: CanvasItem = field.get_node("ChatView")
	var dialogue_top := _effective_z(chat)
	for node: Node in chat.find_children("*", "CanvasItem", true, false):
		dialogue_top = maxi(dialogue_top, _effective_z(node))
	var plate: CanvasItem = _emotion.get_node("NamePlate")
	assert_eq(_effective_z(plate), 199, "名字条用绝对 199，不受表情层的 210 影响")
	assert_lt(_effective_z(plate), dialogue_top, "名字条在对话框与确认键之下")
	assert_gt(_effective_z(plate), field.get_node("MapTint").z_index, "仍在剧情遮罩之上")
	field.free()


## `z_as_relative` 的累加：子树里最高的那个有效层就是「对话框」画到哪一层。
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
