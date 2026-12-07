extends Resource
class_name NpcDefinition

## 原生 NPC 绑定记录（`npc.nm`）：贴图序号、交互码与待机移动闸门。
##
## 名字不在这里——它按 `npc:<id>` 存在翻译资源 `zh_CN.tres` 里，与其它正文同一处维护。

@export var id: int
## NPC 贴图序号，拼成 `npc/n_f_%02d`。
@export var field_sprite_id: int
@export var interaction_code: int
@export var idle_movement_gate: int
## 动作结束后的专用行为：正数为下一动作，-1 回待机，-2 停末帧，-3 移除；未列出的动作重播。
## 原版记录见各 NPC 的 `Field_NpcXX_procNext`，只在 CALLBACK_OR_RESTART 模式生效。
@export var animation_next: Dictionary[int, int] = {}
## 空值沿用原版对白来源规则；新 NPC 可在自己的定义中指定来源。
@export var dialogue_source: String = ""


func dialogue_source_id() -> String:
	return dialogue_source
