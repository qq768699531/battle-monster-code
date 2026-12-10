extends Node2D
## 头顶叠加层：说话气泡（18 帧循环）、显式表情（优先）、任务图标与 NPC 名字条。
## 任务图标来自 `Field_Emoticon_procDraw`：原生按 NPC 对象最后那个任务码画
## `obj/f_emoticon` 的动作 11／13／12，绘制点与气泡同一个（根节点的 `position = (0, -50)`
## 就是 kind 3 的 `n40 = 50`；怪物走 `use_monster_anchor()` 换成 40）。
## 越过屏幕上边时**不夹取**：原生把 `(x, y − n40)` 直接交给 `Object_drawBASIC`，
## `Object_procDRAW` 只按身体 `draw_bounds` 剔除对象；`Map_posCENTER` 让地图顶端贴屏幕顶，
## 越界部分就由 400×240 帧缓冲裁掉。所以这里不改 Scene 的 `position`，也不要为了
## 「完整显示」把表情夹进屏幕——那会偏离原版。
## 名字条（同一函数的「当前面向对象」分支）：对象 `+264` 相位 1→4 展开、离场 −1→−3 收起；
## 相位 4 是 24 px 高、3／−1 是 12 px、其余 16 px，位置 `(x − 宽/2, y − 53／−55／−59)`。
## 它和气泡／显式表情／任务图标是同一个对象上的互斥分支：对话窗一开走气泡、显式表情优先，
## 只有「当前面向对象 + 消息窗关着」才画名字条并让任务图标让位。
## 项目规则另要求整段剧情演出隐藏名字条，不影响气泡、任务图标和动画相位。

## NPC 头顶任务图标码（`Qst_icoGET` 的返回，`Qst_icoSET` 写进对象 +275）的枚举
## 只有一份：`scripts/data/quest_mark.gd`（HUD 色块也按它选色，生产端同样是 `field_runtime`
## 写进 actor 的 `quest_status`）。0 是「无」，1 原生不产出、与 0 一样不画。
const QuestMark = preload("res://game/field/quests/quest_mark/quest_mark.gd")
## 名字条的宽度必须按原版点阵字量：`native_label` 用的是这份主题（`UI_THEME`），
## 不能用控件自己的 `theme`（那是项目主题，字体不同）。
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")

@onready var _talking: Node2D = $Talking
@onready var _scripted: Node2D = $Scripted
@onready var _quest: Node2D = $Quest
@onready var _animation: AnimationPlayer = $AnimationPlayer
@onready var _name_gate: Node2D = $NameGate
@onready var _name_plate: Control = $NameGate/NamePlate
var _request: Variant = null
var _quest_action := -1
var _actor: Dictionary = {}
var _name_text := ""
var _name_wanted := false
## NPC 记录第 18 字节（`NpcDefinition.interaction_code`）；`Field_Npc_resGET` 把它写进
## `out[34]`，`Field_Emoticon_procDraw` 用 `BYTE2(out_bytes[8]) - 1` 取 `ui_battle/frame-015`
## 的 16×16 图标（商店 3→2、6→5，公会/旅店/飞艇/精灵各一档）。
var _npc_code := 0
var _icon_sheet: Texture2D


func _ready() -> void:
	hide()
	_talking.visible = false
	_name_plate.visible = false
	var catalog := get_node_or_null("/root/AssetCatalog")
	if catalog != null and catalog.has_method("load_sprite"):
		_icon_sheet = catalog.load_sprite("common/ui_battle/frame-015")
	_scripted.set_manual(true)
	_quest.set_manual(true)
	_scripted.animation_finished.connect(_finish_explicit)


func use_monster_anchor() -> void:
	position += $MonsterOffset.position


func clear_layers() -> void:
	_request = null
	_quest_action = -1
	_name_wanted = false
	_name_plate.clear()
	_clear_emote_layers()
	hide()


## 收起气泡／显式表情／任务图标三层，但保留根节点与名字条（名字条是同一对象上的独立层）。
func _clear_emote_layers() -> void:
	_talking.visible = false
	_scripted.visible = false
	_animation.stop()
	_scripted.clear()
	_quest.clear()
	_quest.visible = false


func present(actor: Dictionary, speaking: bool, report: Callable, facing := false,
		name_text := "", npc_code := 0, dialogue_open := false, story_active := false) -> void:
	_actor = actor
	_name_text = name_text
	_npc_code = npc_code
	var explicit := actor.get("emotion") != null
	# 显示门独立于名字条动画的透明度轨道，动画推进不能重新打开剧情提示。
	_name_gate.visible = not dialogue_open and not story_active
	_set_name_wanted(facing and not explicit and \
		(not name_text.is_empty() or npc_code in [1, 2, 3, 4, 5, 6]))
	_present_layers(actor, speaking, explicit, report)
	# 原生先画面部表情再画名字条／任务图标：显式表情进行中、该 NPC 正是当前对话对象
	# （`Field_Basic_Chat` 打开对话时直接把任务码清 0）、或改画名字条时都不画任务图标。
	_sync_quest(actor, not explicit and not speaking and (not facing or dialogue_open), report)


func _present_layers(actor: Dictionary, speaking: bool, explicit: bool, report: Callable) -> void:
	var request: Variant = null
	if explicit:
		request = [actor.emotion, actor.get("emotionRevision", 0)]
	elif speaking:
		request = ["dialogue"]
	if request == _request:
		return
	_request = request
	if request == null:
		_clear_emote_layers()
		if not _name_wanted and not _name_plate.visible:
			hide()
		return
	show()
	_talking.visible = not explicit
	_scripted.visible = explicit
	if explicit:
		_animation.stop()
		if not _scripted.present("obj/f_emoticon", int(actor.emotion), 0, false):
			report.call(_scripted.last_error)
			hide()
			return
		_scripted.restart()
		_scripted.seek_frame(int(actor.get("emotionFrame", 0)))
	else:
		_scripted.clear()
		_animation.play(&"talk")
		_animation.advance(0.0)


## 任务图标码 → `obj/f_emoticon` 动作号；0／1 与未知值不画（返回 −1）。
static func quest_action(status: int) -> int:
	if status == QuestMark.Code.ACCEPTABLE:
		return AniAction.Emoticon.QUEST_AVAILABLE
	if status == QuestMark.Code.IN_PROGRESS:
		return AniAction.Emoticon.QUEST_IN_PROGRESS
	if status == QuestMark.Code.GOAL_REACHED or status == QuestMark.Code.EVENT:
		return AniAction.Emoticon.QUEST_COMPLETED
	return -1


func _sync_quest(actor: Dictionary, allowed: bool, report: Callable) -> void:
	var action := -1
	if allowed:
		action = quest_action(int(actor.get("quest_status", QuestMark.Code.NONE)))
	if action == _quest_action:
		return
	_quest_action = action
	_quest.visible = action >= 0
	if action < 0:
		_quest.clear()
		if _request == null and not _name_plate.visible:
			hide()
		return
	show()
	if not _quest.present("obj/f_emoticon", action, 0, true):
		report.call(_quest.last_error)
		_quest.visible = false
		_quest_action = -1


func advance(delta: float) -> void:
	_name_plate.advance(delta)
	if not _name_wanted and not _name_plate.visible and not _talking.visible and \
			not _scripted.visible and not _quest.visible:
		hide()
	if not visible:
		return
	if _talking.visible:
		_animation.advance(delta)
	else:
		_scripted.advance(delta)
		_actor["emotionFrame"] = _scripted.frame_index()
	if _quest.visible:
		_quest.advance(delta)


func _set_name_wanted(wanted: bool) -> void:
	_name_wanted = wanted
	if wanted:
		show()
	_apply_name_plate()


## 相位 1／2／−2／−3 → 16 px 高、3／−1 → 12 px、4 → 24 px（`Field_Emoticon_procDraw` 的三种
## `Menu_win_Box2_Draw` 高度）；相位 1 与 −3 用 alpha 128。**名字与图标只在相位 4 出现**：
## 原生 12/16 px 的两档只调 `Menu_win_Box2_Draw`，文字/图标在 `v24 < 0`（相位 4）分支里。
func _apply_name_plate() -> void:
	var icon_index := -1
	if _npc_code >= 1 and _npc_code <= 6:
		icon_index = _npc_code - 1
	var texture: Texture2D = null
	if icon_index >= 0:
		texture = _icon_texture(icon_index)
	_name_plate.present(_name_wanted, _name_text, texture, icon_index >= 0)


## `ui_battle/frame-015` 是 96×16 的 6 帧图标条（16×16/帧）；`load_sprite` 返回的是整条
## 的 `AtlasTexture`，这里按原版 `BYTE2-1` 再切一帧。
func _icon_texture(index: int) -> Texture2D:
	if not _icon_sheet is AtlasTexture:
		return null
	var sheet := _icon_sheet as AtlasTexture
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet.atlas
	atlas.region = Rect2(sheet.region.position + Vector2(16 * index, 0), Vector2(16, 16))
	return atlas


func _finish_explicit() -> void:
	_actor["emotionFrame"] = 0
	_actor["emotionRepeats"] = int(_actor.get("emotionRepeats", 1)) - 1
	if _actor.emotionRepeats > 0:
		_scripted.restart()
	else:
		_actor["emotion"] = null


func drawing() -> Dictionary:
	if not visible:
		return {}
	if _talking.visible:
		var clip := _animation.get_animation(&"talk")
		return {"path": "obj/f_emoticon", "action": 0, "frames": clip.get_meta("frame_count"),
			"frame": floori(_animation.current_animation_position / clip.length *
				int(clip.get_meta("frame_count")))}
	if _scripted.visible:
		return {"path": "obj/f_emoticon", "action": _scripted.playback_state().action,
			"frames": _scripted.frame_count(_scripted.playback_state().action),
			"frame": _scripted.frame_index()}
	if _quest.visible:
		return {"path": "obj/f_emoticon", "action": _quest_action,
			"frames": _quest.frame_count(_quest_action), "frame": _quest.frame_index()}
	if _name_gate.visible and _name_plate.visible and _name_plate.modulate.a > 0.0:
		return {"name_plate": true}
	return {}
