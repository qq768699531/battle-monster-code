extends RefCounted
class_name FieldAction
## 地图角色的 `action` 状态号（原生 `Field_Hero_procAction`／`Map_obj*` 用来选 ANI）。
##
## 只登记能对上原生分支的取值；剧情给的动作码（3／4／10／11 的基帧表在
## `field_actors.gd` 的 `HERO_ACTION_BASES`、`100 + N` 是 NPC 特殊动作）不在这里逐个命名。

const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")

## 原版 NPC 动作大于 99 时属于持续剧情姿态，不由普通交互恢复待机或转向。
const NPC_SCRIPTED_ACTION_BASE := 100

enum Hero {
	IDLE = FieldActorState.Action.IDLE,
	WALK = FieldActorState.Action.WALK,
	RUN = FieldActorState.Action.RUN,
	## 原生 `Field_Basic_mKeyPressed` 的 `Object_objHIT` 分支 `case 152: Object_objANI(hero, 3)`：
	## 面向帧 152 那一组宽物件（152–155，`Map_objCREATE` 的 16×8 档）按确认键时，英雄原地播一次
	## 动作 3。语义由数据对照确定：公共图组 `obj/obj_f_99` 动作 52 是水晶矿，地图 14 的 (9,5)
	## 有一处，事件 `evt0019.qst` 的触发 6 区域在 (10,5)，对应任务文本是「在矿石前按OK键采矿」。
	MINE_ORE = 3,
	## 原生 `Field_Basic_mKeyPressed:48-49` 的 `if (MapData.map_file_number == 0) return
	## Object_objANI(hero, 4)`：第 0 组地图上、面向帧 0／5／10 的物件按确认键时英雄播一次动作 4。
	## 这三帧在 `obj/obj_f_01` 里是阔叶树／针叶树；事件 `evt0016.qst` 的触发 6 区域旁边就有帧
	## 0／10 的树，对应任务文本是「敲击树木」/「寻找掉落在树丛中的锤子」。
	## 这三帧的物件只有第 0 组才被 `Map_objCREATE:88-100` 置 `active_state = 3`。
	SHAKE_TREE = 4,
	SCRIPT_WALK = FieldActorState.Action.SCRIPT_WALK,   ## 事件脚本逐格移动，与走路同基帧
	WARP = 10,         ## `Field_Hero_procNext` case 10：飞艇登船／出发，播完才 `Map_warpProc`
	ARRIVE = 11,       ## 同一函数的 case 11：换图后的落地动作，播完回待机
}

## 地图角色的朝向位（`lastDirection` / `direction_flags` 的低位）。
## 见 `field_runtime.gd` 的 `FACING_TILES` 与 `Field_Basic` 的移动方向表。
const Facing := FieldActorState.Facing

## 上下朝向的位掩码（`direction & VERTICAL_MASK` 判断是否朝上／下）。
const VERTICAL_MASK := FieldActorState.VERTICAL_MASK
