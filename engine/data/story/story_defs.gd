extends RefCounted

## 剧情／事件模型的词汇表：opcode、触发条件、地图滤镜、镜头模式等枚举，以及全部数值常量。
## 每条常量的出处写在注释里（原生函数名 + 行号）；行为模块只消费这里的名字，不另抄数字。
## 放在最底层：`story_rules.gd` 与所有行为模块都 `extends` 它，所以各模块里可直接写名字。

## Original native-chain event model, independent of scenes and persistence.
## Provider: synchronous load_map/load_event/load_dialogue/load_gameplay methods
## returning Dictionaries or Resources with Dictionary metadata named "payload".
## Drain effects after initialize/advance. Acknowledge dialogue and move effects
## with complete_effect(id); camera pans with complete_camera(id); battle effects
## with complete_battle(id).
## Call advance(_process delta in seconds). Paused/external waits accrue no time.
const ExperienceProgress = preload("res://engine/data/experience_progress/experience_progress.gd")
const MonsterTraits = preload("res://engine/data/monster_traits/monster_traits.gd")
const MonsterState = preload("res://engine/data/monster_state/monster_state.gd")
const FieldActorState = preload("res://engine/data/field_actor_state/field_actor_state.gd")
const MapCollision = preload("res://engine/data/map_collision/map_collision.gd")

const Book = preload("res://engine/data/book_records/book_records.gd")

const MapEffectCatalog = preload("res://engine/data/map_effect/map_effect.gd")

const MonsterAttribute = preload("res://engine/data/monster_attribute/monster_attribute.gd")

const SaveData = preload("res://engine/data/save_data/save_data.gd")

const QuestLogModel = preload("res://engine/data/quests/quest_log.gd")

## 事件记录的等待、淡入淡出、闪光与抖动都按帧计数（`Evt_stdPROC` 的 `step_count`），
## 折成秒一律乘 `FramePacing.NATIVE_FRAME_SECONDS`（原生默认档 50 ms/帧，
## `EFC_thrInitialize:14` → `EFC_thrSPEED(4)` → 50 ms；`EFC_thrPLAY:3-5`）。
const STANDARD_PROGRESS_POINTS_MAX := 99000

## 未知岛（原生 `Game_saveRefresh` / `Game_saveIsRefresh`）：岛群是 m97..m121 这 25 张图，
## 「今天的岛」= 两组各 5 件的货架 + 25 张图的每日宝箱是否还在。日界按原生口径：
## 时间 +12 小时再比日期（跨天即刷新）。
const ISLAND_MAP_FIRST := 97
const ISLAND_MAP_LAST := 121
const ISLAND_STOCK_SIZE := 5
const ISLAND_DAY_SHIFT_SECONDS := 43200
const ISLAND_DAY_SECONDS := 86400
## 原生道具组号（`Item_stdSet` 的第二参）：2 = 装备、4 = 技能书。
const ITEM_GROUP_EQUIPMENT := 2
const ITEM_GROUP_BOOK := 4
## 货架组号（`shops.tres` 与 `buy_groups()` 用的编号，和道具的 `type` 不是一套）：
## 1 = 装备货架、3 = 技能书货架。97 号地图这两组在 shops.tres 里标成 dynamic。
const ISLAND_SHELF_EQUIPMENT := 1
const ISLAND_SHELF_BOOKS := 3
## 书货架只收「没有品级」的书：`Game_saveRefresh` 遍历第 4 组时，只有
## `Item_datBasic` 回来后 `kind_specific_84_bits == 0` 的记录才进候选表（记录字节 0x84）。
## 这一位在书上是 `grade_index`；其余品级的书原表没有购买价（字段为空 → 0），
## 抽进店也只能拒绝成交（`Field_Item_Buy_Price` ≤ 0 → msg 80）。
const ISLAND_SHELF_BOOK_GRADE := 0
## 原生 `Map_boxSetData` 把这三张岛图的宝箱强制记成「不存在」（数据上它们本来也没有宝箱物件）。
const ISLAND_BOX_FORCED_MISSING := [100, 101, 102]

## `Param_stdSET@0x76B5C` 的累加常数：第 n 级需要 `20 × n` 点，满 99 级时本级阈值为 1980
## （`20 × 99`，也是 `Param_stdSET` 溢出分支写死的两个值）。
const STANDARD_PROGRESS_LEVEL_COST := 20
const STANDARD_PROGRESS_MAX_REMAINDER := 1980

## 经验 +20% 的剩余窗口毫秒数（`ParamData.standard_progress + 7`，随存档保存的运行时字段）。
## 道具 `Ball_stdUse:1060-1070` 写 3600000（1 小时），`GameCanvas_mPaint:29-40` 逐帧递减，
## 两处结算（`Battle_Win_SetResult:180`／`Field_Quest_Complete_SetResult:40`）在 `> 0` 时加成。
const EXP_BONUS_KEY := "exp_bonus_milliseconds"

const EXP_BONUS_MILLISECONDS := 3600000

## 加成口径：`Battle_Win_SetResult:181` 的 `n20 = 20`（百分比）与
## `Field_Quest_Complete_SetResult:41` 的 `v2 += v2 / 5` 是同一个 +20%，整数除法都是除以 5。
const EXP_BONUS_PERCENT := 20

const EXP_BONUS_DIVISOR := 5

## 存档校验上限：`validate_progress` 用 `_uint(parameter["moneyBalance"], MONEY_MAX)` 判钱；
## 加钱一律夹到这个上限（原生 `Param_moneySET` 的饱和值）。
const MONEY_MAX := 999999999

## 手动存档准入：原生 `ParamData.current_event_resource_id > 2` 才允许存档
## （`Field_Basic_mKeyPressed` 与 `Menu_Option_mKeyPressed` 两处入口同一道门）。
## 新手教程跑的是事件 0..2，事件号存在全局进度里；进事件 3 之后（即完成教程）永远放行。
const TUTORIAL_LAST_EVENT := 2


## 原生事件记录第一个字段的 opcode（`Evt_stdPROC` 的动作号）。触发条件（`_trigger`）与
## 指令（`_instruction`）共用同一个数值空间：0–9 既是首记录的触发条件，也是可执行指令。
## 名字取自反编译分支的实际行为；未接通的分支仍按数值报错。
enum Op {
	NONE = 0,
	JUMP = 1,
	FADE = 2,
	SCREEN_EFFECT = 3,
	NARRATION = 4,
	## `Evt_stdPROC:173-176`：`p[0]` 写进 `MapData.reserved_0x152[0]` 后 `Map_eftReset(1)`，
	## 该字节由 `Evt_eftSET` 读成 1 灰／2 暗滤镜。同一数值当首记录时是 `Trigger.RECT`
	## （`Evt_stdIsPROC:44-57` 判玩家在矩形里），两个名字不是一回事。
	MAP_FILTER = 5,
	FREE_RESOURCE = 6,
	PLACE_ACTOR = 7,
	REMOVE_ACTOR = 8,
	MOVE_ACTOR = 9,
	ACTOR_ANIMATION = 10,
	RELOAD_MAP = 11,
	CLEAR_ACTORS = 12,
	WARP_ENABLE = 13,
	LOAD_MAP = 14,
	## `Evt_stdPROC:306-325`：`p[0]` 帧优先，其次累计毫秒到 `1000 * p[1]`；
	## 等待期间的整屏填充见 `Evt_stdPAINT2:21-33`（`p[2]` 走 `WaitCover`）。
	WAIT = 15,
	WAIT_ANIMATIONS = 16,
	## `Evt_stdPROC:422-427`：`Item_stdAddEx(组 = p[0] / 1000, 号 = p[0] % 1000, 数量 = p[1])`；
	## 这一步不吞按键（`Evt_stdKEY:47-48` 原样放行）。
	ADD_ITEM = 17,
	REMOVE_ITEM = 18,
	CAMERA = 19,
	DIALOGUE = 20,
	SET_QUEST = 21,
	PAUSE_OBJECTS = 22,
	EMOTION = 23,
	MUSIC = 24,
	REFRESH = 25,
	EVENT_OBJECTS = 26,
	MOVE_RECTS = 27,
	NPC_RECORDS = 28,
	HEAL_PARTY = 29,
	INIT_PARAMETERS = 30,
	ADD_MONSTER = 31,
	## `Evt_stdPROC:1085-1104`：`Field_Basic_Capture()` + `GameCanvas_SetNext(GAME_STATE_CHARACTER_SELECT_15)`，
	## 回到野外后推进一步；`EFC_mainTouchSTYLE:375-380` 在等待期间只放行键码 35。
	MASTERY_SELECT = 32,
	## `Evt_stdPROC:1105-1108`：`Field_Basic_Capture()` + `GameCanvas_SetNext(GAME_STATE_GUILD_BATTLE_6, p[0])`。
	BATTLE = 33,
	## `Evt_stdPROC:1109-1123`：进 `GAME_STATE_HEROINE_SELECT`，回来按 `EvtData+13` 选 `p[1]`（选了）
	## 或 `p[0]`，再 `Game_saveSAVE()`；本移植没有 heroine 数据，只走 `p[0]`。
	JUMP_AND_SAVE = 34,
}


## `Evt_stdPAINT2:21-33`：等待（`Op.WAIT`）期间的整屏填充色，取自记录第三个参数
## （`EvtData.match_parameter`）。1 填黑、2 填白，0 与其它值不填。
enum WaitCover {
	NONE = 0,
	BLACK = 1,
	WHITE = 2,
}


## 原生 `ObjectAnimationEndModeType`：opcode 10 的 `p[2]` 被原样写进对象 `animation_end_mode`
## （`Evt_stdPROC` case 0xA），末帧由 `Object_procNEXT` 消费——1 重播、2 停末帧，
## 0 交给该 resource 的 next 回调（剧情动作在回调里同样重播）。
enum AnimationEndMode {
	CALLBACK_OR_RESTART = 0,
	RESTART = 1,
	HOLD_LAST_FRAME = 2,
}


## 初始精灵选择的两级（原生 `GAME_STATE_CHARACTER_SELECT_15` → `GAME_STATE_BOOK_MONSTER_16`，
## 两次选择都在 `Evt_stdPROC` case 0x20 的等待期内完成，见 wiki\growth\starter-select.md）。
enum MasteryStage {
	MASTERY = 0,  ## 六个流派候选（`Game_Character_Select_init`）
	STARTER = 1,  ## 所选流派的五只初始精灵（`Game_Book_Monster_init:12-35`）
}

## 剧情动作号从 `+100` 起（`Evt_stdPROC` case 0xA：`Object_objANI(obj, p[1] + 100)`）。
## `Field_Hero_procNext` 与 `Field_Npc_procNext` 对 100..199 重播，
## 只有 ≤99 的对象动作会在末帧 `Object_objANI(obj, 0)`。见 wiki\field\field-animation-wait.md。
const SCRIPTED_ANIMATION_FIRST := 100

## 原生 `Object_objDIRECT` 的方向表：下标 0–3 依次是左／右／下／上。
## `PLACE_DIRECTION_FLAGS` 写复合的 `direction_flags`，`PLACE_DIRECTION_CODES` 写 `direction_code`。
const PLACE_DIRECTION_FLAGS := [
	FieldActorState.Facing.LEFT | FieldActorState.Facing.DOWN,
	FieldActorState.Facing.RIGHT | FieldActorState.Facing.DOWN,
	FieldActorState.Facing.RIGHT | FieldActorState.Facing.DOWN,
	FieldActorState.Facing.RIGHT | FieldActorState.Facing.UP,
]

const PLACE_DIRECTION_CODES := [
	FieldActorState.Facing.LEFT, FieldActorState.Facing.RIGHT,
	FieldActorState.Facing.DOWN, FieldActorState.Facing.UP,
]

## JSON 数值上限（存档里 `emotionRevision` 只要求是非负整数）。
const MAX_SAFE_INTEGER := 9007199254740991


## 原指令 `SCREEN_EFFECT`（case 3）的子模式；其余子模式的含义未确认。
enum ScreenEffect {
	FLASH = 3,
	SHAKE = 4,
	## `Evt_stdPROC:105` 的子模式 5：`p[2] == 4` 时 `Map_eftSET(1, 3, 0, 0, 1)` 整屏黑，
	## 其余值 `Map_eftReset(1)`；两种都是立即推进记录。见 `wiki\field\map-effects.md`。
	MAP_EFFECT = 5,
	## `Evt_stdPROC:120-124` 的子模式 6 只把 `p[2]` 写进 `EvtData+0x11`（`cht_destroy_flag`），
	## 下一帧由 `Evt_stdPAINT2:88-92` 读到 1 才 `Evt_chtDESTROY()` 并清 0——销毁的是原版那扇
	## 常驻对话窗，**不是**全屏遮罩，任何一帧都不填色。见 `wiki\event\event-chain-audit.md`
	## 「动作／特效播放语义」。
	CHT_DESTROY = 6,
}

## `Evt_stdPAINT2:70-81` 的闪光曲线：`GRP_MODE_LINEAR_DODGE`（加色）叠加
## `RGB = 300 - 60 * 帧号`，负值按 0 处理；`Evt_stdPROC:132-133` 的 `step_count > 5`
## 决定闪 6 帧。加色 0 等于不画，所以闪光是「白光往透明收」，最后一帧不是黑色。
const FLASH_PEAK := 300

const FLASH_STEP := 60

const FLASH_FRAMES := 6


## 原生 `MapData+46` 的地图滤镜（`Evt_eftSET`／`Evt_eftRESET`）。
enum MapFilter {
	NONE = 0,
	GRAY = 1,
	DARK = 2,
}


## `Evt_camSET(a1, a2, a3, n2)` 的 `n2`：`MapData.reserved_0x126[26]`（+26）里存的
## 不是帧数而是「`Map_posFOCUS` 用哪条推进路径」的模式号。
enum CameraMode {
	## `n2 <= 0`：`+33 = 0` 回到跟随英雄，`+32 = 1` 立即放行。
	FOLLOW = 0,
	## `n2 == 1`：`Evt_camSET` 当场 `Map_posFOCUS()`（模式 1 → `Map_posCENTER(x, y, 1)` 一步定位）
	## 并把 `+32` 置 1，所以也不等待。
	INSTANT = 1,
	## `n2 == 2`：逐帧 `Map_posMOVE(&p_x, &p_y, x, y, 7)` 每帧 7 px，到位才置 `+32`。
	PAN_FAST = 2,
	## `n2 == 3`：同上，`n7 = 4`，每帧 4 px。
	PAN_SLOW = 3,
	## `n2 == 4`：逐帧 `Map_posCENTER(x, y, 0)` 半程收敛，`Map_posCENTER` 返回 2（没变化）才置 `+32`。
	HALF_CONVERGE = 4,
}

## 原生 `EvtData` 尾部两个在 IDB 里没有成员名的字段（反编译只能写成
## `EvtData.condition_probability_threshold + N`：该字段本身在 +0x1C，所以「+12 字节」＝ +0x28、
## 「+12 个 int」＝ +0x4C）：
##   +0x28 `pause_objects`（u8）＝ opcode 22 的对象处理暂停位。唯一写点 `Evt_stdPROC:465`
##     （case 0x16，整字节写入 `p[0]`）；唯一消费点 `Object_procRUN:13`（`!= 1` 时冻结对象池）。
##   +0x4C `event_music_track`（int）＝ 事件 BGM 轨道号，≤0 表示没有事件曲。写点
##     `Evt_stdPROC:473-476`（case 0x18，与旧值不同才写并 `EFC_mdaFreeALL()`）与
##     `Evt_stdINIT:42`（`step_kind != 0` 时置 −1 并 `EFC_mdaFreeALL()`）；读点
##     `GameCanvas_mdaPlay:110/118`（`<= 0` 回默认曲，否则 `EFC_mdaPlayBACK(轨道 + 100)`）。
## 暂停位是运行时标志（不进存档）；轨道号进存档，键名沿用 `music`（`field_runtime` 读同一个键）。
## 原生把 `p[0]` 整字节写进 `EvtData+0x28`（`pause_objects`），消费端 `Object_procRUN:13`
## 用 `!= 1` 判定，只有恰好 1 冻结对象池的逐帧推进，其余取值（含 0）都是恢复。
const PAUSE_OBJECTS_ON := 1

## `EvtData+0x4C`（`event_music_track`）在存档里的键名；字符串沿用 `music` 以兼容既有存档。
const MUSIC_TRACK_KEY := "music"

## `GameCanvas_mdaPlay:118` 的实参偏移：`EFC_mdaPlayBACK(轨道 + 100)`（资源号从 101 起）。
const MUSIC_CHANNEL_OFFSET := 100

## 没有事件曲的取值：`Evt_stdINIT:42` 写 −1，`GameCanvas_mdaPlay:110` 按 `<= 0` 判「没有事件曲」。
const MUSIC_TRACK_CLEARED := -1

## 存档校验的轨道号上限（沿用既有取值；原生是否恰为轨道上限未确认）。
const MUSIC_TRACK_MAX := 51

## 没有事件曲时的默认曲（`GameCanvas_mdaPlay:46-81`）：`MapData.map_file_number`（＝ MIF 头的地图组）
## 决定曲目，组 0→104、1／4→106、2→107、3→105、5→103、6→110；这三个地图号不看组号，一律 102。
## 现有的 MIF 只用到组 0–6，所以每张图都有默认曲（组 6 只有飞艇内部的 148）。
const MAP_MUSIC_TOWN := 102

const MAP_MUSIC_TOWN_MAP_IDS := [6, 36, 66]

const MAP_MUSIC_BY_GROUP := {0: 104, 1: 106, 2: 107, 3: 105, 4: 106, 5: 103}

const MAP_MUSIC_AIRSHIP_GROUP := 6

const MAP_MUSIC_AIRSHIP := 110

## 战斗曲（`GameCanvas_mdaPlay:84-92`）：战斗态固定一首。模式号由 `Game_Ready_Battle_mRun:10-23`
## 分配——野外战与剧情战 2（特殊转场 10）、公会排名挑战 3、事件脚本公会战 4；原生按
## 「模式 == 2 或 10」选 108，其余（公会战、联网战）109。
const BATTLE_MUSIC := 108

const GUILD_BATTLE_MUSIC := 109

## Game_Character_Select_init 载入的六个流派候选（Object_resLOAD(12, n + 1000)）。
## 每 22 个物种一组（`Book.MONSTER_SLOTS`），这六只是每组最后一只（`22 * m + 21`）。
const MASTERY_SPECIES := [21, 43, 65, 87, 109, 131]

## 二级页的可选格：`Game_Book_Monster_init:18-26` 把 `22 * 流派 + 4 .. + 8` 的
## `Param_bookIsMonster` 位置 1（其余清零），`:151` 确认前再按同一式子校验。
const STARTER_FIRST_SLOT := 4

const STARTER_COUNT := 5

## `Game_Book_Monster_mKeyPressed:69-80` 的 `Ball_stdSet` 实参：等级 1、未觉醒。
const STARTER_LEVEL := 1

const STARTER_AWAKENED := 0

## `Ball_stdSet` 的 `mastery_value`（`r3_0`）：初始精灵传 −1（同 `nativeArguments` 第 4 项）。
const STARTER_MASTERY_VALUE := -1

## 选完主精灵后还赠两只同伴（`Game_Book_Monster_mKeyPressed:85-94`）：所在组是
## `22 * ((流派 + 4) % 6)` 与 `22 * ((流派 + 2) % 6)`，组内序号取 `EFC_mainGetRAND() % 4`。
const COMPANION_GROUP_SHIFTS := [4, 2]

const COMPANION_SLOT_COUNT := 4

## 旅店一次住宿的金币（`Field_Inn_mKeyPressed` 的 `Param_moneySET(-50)`，要求钱 > 49）。
const INN_COST := 50

## 第 2／4 组道具的固定出手价（`Field_Item_Sell_Price`：`100 × 数量`）。
const SELL_FIXED_PRICE := 100

## 公会码（原生 `ParamData.guild_code_bits`，`ParamDataType+0xb3` 的 u8）。存档里就是
## `GameSaveFilePartialType.player_state.guild_code_bits`——`player_state` 在文件 +0x8、结构 664 字节，
## `Param_saveGET` 用 `memcpy(&ptr->player_state, &ParamData, sizeof(ptr->player_state))` 整块写、
## `Param_saveSET` 用 `memcpy(&ParamData, &ptr->player_state, 0x298)` 整块读回，
## 所以字节偏移是 `save1/2.dat + 0x8 + 0xb3 = +0xbb`。
## 初值 99 有据：`Param_stdInit` 的第三参数直接写 `ParamData.guild_code_bits`（0x98172），
## 开局调用点是 `Param_stdInit(0, 1, 0x63)`（0x53409，0x63 = 99）⇒ 99 = **最差名次**。
## 原生**没有**「0 = 未入会」这一态（0 只出现在 `Param_saveINIT` 的 memset 缓冲里）。
## 方向「数字越小越好」：`Battle_Win_mRun`（0x32888 起）只在 `kind == 3` 且
## `guild_code > 1` 时自减，`<= 1` 即最高名次（`Field_Guild_*` 回 fxt 49「最高公会排名」）；
## 于是 `Qst_stdQuest`（0x125056）与 NPC 页（0x125486）的
## `guild_rank != 0 && guild_code > guild_rank` 就是「名次比任务要求的数字更大（更差）→ 拒任务」。
## 新档 99 会让带 `guild_rank` 的公会任务全部被拒，与原生开局一致。
## 本工程只留一个存档键：顶层 `guildCode`。原生只有 `guild_code_bits` 一个字节，状态页
## RANK（`Menu_Hero_Draw1:42` 直接传 `ParamData.guild_code_bits`）与任务判定读的都是它；
## 老存档曾把它同时记在 `parameter.rank`，`initialize()` 把旧键迁到 `guildCode` 后删除。
const GUILD_CODE_KEY := "guildCode"

const GUILD_CODE_MIN := 1

const GUILD_CODE_MAX := 99

const GUILD_CODE_INITIAL := 99

## 飞艇传送前的原地记录（原生 `ParamData.warp_saved_map_id / warp_saved_tile_x / warp_saved_tile_y`，
## 结构 `ParamDataType` 里是 `u16 / u8 / u8`）。初值三项全 0：新档只有
## `Param_saveINIT` 的 `memset(a1, 0, sizeof(GameSaveFilePartialType))`，`Param_stdInit`
## 从头到尾不碰这三项；唯一写入点是 `Field_Warp1_mKeyPressed` 的 −5 分支（游标 0）：
## `warp_saved_map_id = MapData.map_id`、`warp_saved_tile_x/y = 英雄.x/y / 16`。
## 0 号地图在世界地图里是真实节点，所以没登过船时 `Field_Warp2_Draw:44-46` 展示的就是
## 0 号地图的 (0, 0)——与原生一致，不是「空图哨兵」。老存档读取方一律 `parameter.get(键, 默认)`。
const WARP_SAVED_MAP_INITIAL := 0

const WARP_SAVED_TILE_INITIAL := 0

## 原生 `Battle_Drop_BOX` 的两张 (道具号, 数量) 表（.rodata 0x97BB8／0x97C10）。
## 选哪张看该地图在世界地图记录里的列号（`Map_worldGET` 的 +38）：> 99 是室内层。
const BOX_DROPS_OUTDOOR := [
	[1003, 5], [1004, 5], [1006, 5], [1007, 3], [1017, 3], [1037, 5],
	[1019, 1], [1020, 1], [1021, 1], [1022, 1], [1023, 1], [1024, 1],
	[5000, 5], [7000, 1], [7004, 1], [7006, 1], [7013, 1], [7019, 1], [7020, 1],
	[26000, 1000], [26000, 2000], [26000, 3000],
]

const BOX_DROPS_INTERIOR := [
	[1003, 5], [1004, 5], [1006, 5], [1007, 5], [1017, 5],
	[1019, 1], [1020, 1], [1021, 1], [1022, 1], [1023, 1], [1024, 1],
	[7000, 1], [7002, 1], [7004, 1], [7005, 1], [7006, 1], [7007, 1],
	[7009, 1], [7010, 1], [7013, 1], [7014, 1], [7019, 1], [7020, 1],
	[26000, 2000], [26000, 3000], [26000, 4000], [26000, 5000],
]

## 主角流派的唯一存档键（原生 `ParamData.preferred_mastery_index`，一个整数）。建档时
## `Param_stdInit` 直接写 `EFC_mainGetRAND() % 6`，之后只有 `Game_Character_Select_mKeyPressed`
## 的确认会覆盖；存档槽卡片（`Prime_Game_DrawData` 的
## `Menu_battleDrawIcon0(…, preferred_mastery_index, …)`）、状态页的流派图标（`Menu_Hero_Draw1`）
## 与 `Param_expINIT` 的 120／130 系数读的都是它。早期移植把建档初值另记在 `parameter.trait`，
## `initialize()` 把它迁到本键后删除。
const PREFERRED_MASTERY_KEY := "preferredMastery"

const LEGACY_TRAIT_KEY := "trait"


## 原生 `EvtData.step_kind`：`Evt_stdSTYLE:32` 按 `step_index` 从当前 11 字节事件记录
## 取首字节写进去（记录布局 `<B5h`，见 `script/legacy/qst.py`）。停在首记录时它是触发条件
## （`Evt_stdIsPROC`），执行指令时同一个字节就是 `Op`，所以两套名字共用 0–9 的数值空间。
## 4 既是触发条件，也是 `Qst_icoGET:17` 判事件任务码用的取值。
## **只有 0–9 是触发条件**：`Evt_stdIsPROC:93-94` 的 `default` 落到 `LABEL_2` 返回 0，
## 所以 10 以上的取值（15／17／32–34 等）当首记录时事件永远不会开始，它们只在后续步骤里是 `Op`。
## 出货数据里首记录只出现 0–9，见 wiki\event\event-chain-audit.md「事件步骤类型取值表」。
enum Trigger {
	ALWAYS = 0,
	MAP = 1,
	MAP_WITHOUT_MONSTER = 2,
	ITEM_COUNT = 3,
	INTERACT_LATCH = 4,
	## `Evt_stdIsPROC:44-57`：同图且**主角**在矩形里；`Object_objNPC(0)` 等于 `Object_objFIND(1, 0)`
	## （`Object_objNPC:6-10`），组 1 号 0 就是主角（`Game_Next_mRun:9-13` 建的）。
	RECT = 5,
	AREA_ACTION = 6,
	BATTLE_RETURNED = 7,
	## 8 与 7 的置锁存点相同（`Battle_Win_mKeyPressed:18-22` 对 7／8 都写 `EvtData+9`），
	## 差别只在打输：`Battle_Position_mRun:504-508` 对 8 先 `Param_ballFULL(0)`（全队 HP／SP 回满）
	## 再置同一个锁存，所以 8 允许打输后继续剧情；7 与其它触发器打输走 `Battle_Die`。
	BATTLE_RETURNED_ALT = 8,
	LEVEL = 9,
}

## 原生 `EvtData.step_index` 的两个边界值：0 是 `Evt_stdINIT:20` 的初值（停在首记录等
## 触发器判定），−1 由 `:35` 写（事件链安静结束，工程用 `_step_index_idle` 表达）。中间的正数就是
## 正在执行／等待的那条记录下标。
const STEP_INDEX_TRIGGER := 0

const STEP_INDEX_ENDED := -1
