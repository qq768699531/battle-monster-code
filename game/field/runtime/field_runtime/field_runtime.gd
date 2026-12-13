extends Node2D
const WorldMapRules = preload("res://game/field/map/world_map_rules/world_map_rules.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")

## 可行动状态（地图）的总控：驱动 Story、角色绘制、镜头、HUD、菜单与战斗的切换。
## 对应原生 Field_Basic / Map_* / Evt_* 这一层；具体规则由 story.gd 与各模型脚本承担，
## 这里只负责「本帧推进什么」以及各视图之间的协调。

signal title_requested
signal shared_page_requested(page: int)
signal music_requested(resource_id: int)
signal effect_requested(resource_id: int)
signal exclusive_effect_requested(resource_id: int)
signal evolution_requested(species: int, nickname: int)
signal audio_stop_requested
## 未知岛宝箱先由启动层确认事务，回执落盘后才在野外发奖。
signal island_box_requested(map_id: int, tile: Vector2i, interior: bool)
signal island_progress_requested(map_id: int)

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const BagFullIndicator = preload(
	"res://game/inventory/bag_full_indicator/bag_full_indicator.gd")
const FieldCamera = preload("res://game/field/runtime/field_camera/field_camera.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const ChatView = preload("res://game/field/dialogue/chat_view/chat_view.gd")
const TouchView = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const GameKeys = preload("res://engine/input/game_keys.gd")
const ItemIcon = preload("res://engine/ui/item_icon/item_icon.gd")
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const MenuProgressChange = preload("res://game/menu/screen/menu_progress_change/menu_progress_change.gd")
const Followers = preload("res://game/field/actors/party_followers/party_followers.gd")
const FieldActorState = preload("res://game/field/actors/field_actor_state/field_actor_state.gd")
const Wild = preload("res://game/field/encounters/wild_encounters/wild_encounters.gd")
const EncounterScene = preload("res://game/battle/presentation/battle_transition/encounter_transition.tscn")
const BattleScene = preload("res://game/battle/combat/battle.tscn")
const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const BookScene = preload("res://game/menu/book/book.tscn")
const WindowTransitionScript = preload("res://engine/ui/window_transition/window_transition.gd")
const GuildMenuScene = preload("res://game/field/guild/guild_menu/guild_menu.tscn")
const GuildInfoScene = preload("res://game/field/guild/guild_info/guild_info.tscn")
const ShopListScene = preload("res://game/field/shops/shop_list/shop_list.tscn")
const FoodShopScene = preload("res://game/field/shops/food_shop/food_shop.tscn")
const QuestDetailScene = preload("res://game/field/quests/quest_detail/quest_detail.tscn")
const QuestCompleteScene = preload("res://game/field/quests/quest_complete/quest_complete.tscn")
const GuildBattle = preload("res://game/field/guild/guild_battle/guild_battle.gd")
const InnScene = preload("res://game/field/shops/inn/inn.tscn")
const WarpConfirmScene = preload("res://game/field/map/warp_confirm/warp_confirm.tscn")
const WarpWorldScene = preload("res://game/field/map/warp_world/warp_world.tscn")
const MonsterMenuScene = preload("res://game/field/monsters/monster_menu/monster_menu.tscn")
const MonsterEnchantScene = preload("res://game/field/monsters/monster_enchant/monster_enchant.tscn")
const MonsterMixScene = preload("res://game/field/monsters/monster_mix/monster_mix.tscn")
const DebugMenuScene = preload("res://game/debug/debug_menu/debug_menu.tscn")
const GuildChallengeScene = preload("res://game/field/guild/guild_challenge/guild_challenge.tscn")
const GuildQuestScene = preload("res://game/field/guild/guild_quest/guild_quest.tscn")
const Book = preload("res://game/menu/book/book_model/book_model.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const WorldMapScene = preload("res://game/menu/world_map/world_map.tscn")
const WorldMap = preload("res://game/menu/world_map/world_map.gd")
const StoryPerformanceHost = preload("res://game/field/runtime/story_performance_host/story_performance_host.gd")
## 伪道具（组 23–26）的入手提示文案记录（`Item_datBasic@0x843D8:54-64`）：组 23／25 取
## `JC_fxt2Return(413)`「经验值」、组 24／26 取 `(414)`「金币」。正文由 `Item_stdAddEx:56-57`
## 套 `JC_fxt2Return(415)` 拼成，`Game_infoInit` 传 `0xFFFFFFFF`，所以**没有图标**。
## `Evt_msgSET@0x7CFC8:14` 的 `EX_knlSprintk(s, "#C5")`：任务提示正文的行内颜色码（调色板 5）。
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const MapNameView = preload("res://game/field/map/map_name_view/map_name_view.gd")
## 地图坐标单位；地形碰撞由地图的原生碰撞图层提供。
const TILE := 16.0
# Native 6/8px steps at the 50ms base interval; Engine.time_scale applies the speed setting.
const WALK_SPEED := 7.5
const RUN_SPEED := 10.0
## 原生 `Field_Basic_mRun` 每帧调一次 `Map_posFOCUS`，所以镜头推进与跟随
## 收敛都以一帧为步长；移植侧一帧按 50ms 基准间隔（`EFC_thrSPEED` 的档位）算。
const CAMERA_FRAME_SECONDS := FramePacing.NATIVE_FRAME_SECONDS
## 事件淡入淡出的黑色值（`Op.FADE` 的 `color`，原生 `Evt_stdPAINT2:58-60` 的 `JC_grpSetRGB(0)`）。
const BLACK_RGB := 0x000000
## 完全不透明的 alpha（`Evt_stdPAINT2:49` 的 `32 * 8` 满档）。
const OPAQUE_ALPHA := 1.0
const DASH_WINDOW_MS := 500
## 摇杆推至最大径向幅度的 95% 时切换跑步。
const STICK_RUN_THRESHOLD := 0.95
## `Field_Basic_hero_DrawUI:73`：剩余分钟按 `(+7 + 59999) / 60000` 向上取整（`/` 是整数除法）。
const EXP_BONUS_MINUTE_MS := 60000
const EXP_BONUS_MINUTE_ROUND_UP := 59999
const DIRECTION_KEYS := {KEY_LEFT: Vector2i.LEFT, KEY_RIGHT: Vector2i.RIGHT,
	KEY_UP: Vector2i.UP, KEY_DOWN: Vector2i.DOWN}
## 地图页触控键（`EFC_mainTouch` 的键码，定义在 `touch_controls.tscn`）。
## 同一个数字在不同页面含义不同——42 在地图是图鉴、在战斗是 MON INFO、战斗页的 AUTO 是 48——所以按页面命名。
## 地图页的面板键（正数）。确认／菜单／存档分别用通用的 `TouchCode.Key.OK`／`BACK`／`HELP`。
enum FieldKey {
	MAP = 35,       ## `Field_MiniMap_init` 的世界地图窗口（面板上的 Exit 键）
	BOOK = 42,      ## 图鉴（面板上的 Action 键）
	NETWORK = 48,   ## 原生 Field_Warp1（面板上的 Network 键）
}
## `Field_Basic_mKeyPressed` 的 key==48 分支：`(1 << map_file_number) & 0x2B`
## （分组 0／1／3／5）才开 `FIELD_STATE_WARP1`。`map_file_number` 就是 MIF 的地图组，
## 工程里是地图 Scene 根节点的 `map_group`（`wiki\field\npc-service-menu.md` §5.1）。
const WARP_BOARD_GROUPS := [0, 1, 3, 5]
## 同一分支的 `& 0x14`（分组 2／4）回 `common/msg.fxt` 37「暂时不可传送」；
## 其余分组（含 25／26 与 > 5）原生直接返回、什么都不显示。
const WARP_BLOCKED_GROUPS := [2, 4]
## `Field_Warp1_mKeyPressed`：登船后待定目的地是飞艇内部地图 148 的 tile (7,12)。
const AIRSHIP_MAP_ID := 148
const AIRSHIP_TILE := Vector2i(7, 12)
const DEBUG_NPC_ID := 52
## 一次性动作的动画结束模式：停末帧（原生 `ObjectAnimationEndModeType.HOLD_LAST_FRAME`）。
const ONE_SHOT_ANIMATION_END_MODE := Story.AnimationEndMode.HOLD_LAST_FRAME
## 主角朝向位（原生 `direction_code` 的低 4 位）→ 面前那一格。
const FACING_TILES := {
	FieldAction.Facing.LEFT: Vector2i.LEFT, FieldAction.Facing.RIGHT: Vector2i.RIGHT,
	FieldAction.Facing.UP: Vector2i.UP, FieldAction.Facing.DOWN: Vector2i.DOWN,
}

var story: StoryRuntime
## 野外提示。**静态文本提示已退役**：非空值一律转成一条提示栈消息（原生 `Game_infoInit`），
## 菜单打开时同时写进菜单页脚（原行为保留）。空串只用于清状态，不推消息。
var note := "":
	set(value):
		note = value
		if value.is_empty():
			return
		MessageStack.say(value)
var menu_open := false
var book_open := false
## 原生 `FieldCanvas` 状态 2（`Field_Save_*`）；页面自己在 `$Save` 里跑开窗／写盘／确认三段。
var save_open := false
## 野外服务页：原生 `FieldLink.state_callbacks[]` 里的那些页。原生只有一份
## `FieldData.current_state_index_bits`（`FieldCanvas_SetNext` 换页时先调旧页的
## `destroy_callback_address`、再置索引、再调新页的 `init_callback_address`），所以同一时刻至多一页在用；
## 这里用同一个字段表示它，不再给每页留一个 `*_open` 布尔。
## 每页的视图、按键与开关登记在 `SERVICE_PAGES`（唯一登记处）。
enum ServicePage {
	NONE,
	GUILD,           ## 状态 6／9：`Field_Guild_List_*`／`Field_Guild_Info_Detail_*`
	SHOP,            ## 状态 12／13／14／15：`Field_Item_List_*`／`Field_Item_Buy_*`／`Field_Item_Sell_*`
	QUEST,           ## 状态 8／10／11：`Field_Quest_Detail_*`／`Field_Quest_Complete_*`
	INN,             ## 状态 16：`Field_Inn_*`
	WARP_CONFIRM,    ## 状态 4：`Field_Warp1_*`（野外触控键 48 进）
	WARP_WORLD,      ## 状态 5：`Field_Warp2_*`（NPC 交互码 4 进）
	MONSTER_MENU,    ## `GAME_STATE_MONSTER_LIST`(21)：`Game_Monster_List_*`
	MONSTER_MIX,     ## `GAME_STATE_MONSTER_MIX`(22)：`Game_Monster_Mix_*`
	MONSTER_ENCHANT, ## `GAME_STATE_MONSTER_ENCHANT`(23)：`Game_Monster_Enchant_*`
	DEBUG,
}
## 当前在用的服务页（`ServicePage.NONE` = 地图本身）。
var service_page := ServicePage.NONE
var _service_direction_pad_enabled := true
## 野外是不是当前输入层：开 Prime 页时 `set_focused(false)` 暂停输入与剧情，页面收起恢复。
## 和窗口焦点无关——切窗只调 `release_input()` 松开按住的输入，野外照常推进。
var focused := true
var _island_box_transaction_pending := false
var dialogue: Dictionary = {}
var dialogue_index := 0
## 原生 Evt_scr 全屏字幕（opcode 4）与流派选择（opcode 32）各占一个模态层。
var narration: Dictionary = {}
var mastery: Dictionary = {}
var story_choice: Dictionary = {}
var battle_view: Control
var _pending_evolutions := 0
var _deferred_battle_outcome: Dictionary = {}
var menu_view: Control
var _cached_menu_view: Control
var book_view: Control
var world_map_view: WorldMap
## 公会页（原生状态 6／9）：`Field_Guild_List_*`／`Field_Guild_Info_Detail_*`。
var guild_menu_view: Control
var guild_info_view: Control
## 公会挑战页（原生状态 7）。
var guild_challenge_view: Control
## 公会任务页（原生状态 8，实际是任务详情/接受确认，复用 `quest_detail`）。
var guild_quest_view: Control
var _guild_quest_container: Control
## 打开公会的那个 NPC 的角色号（原生从 `ObjData+2424` 的当前交互对象取 `resource_id`）。
var guild_npc_id := -1
## 正在进行的是哪种公会战（`GuildBattle.KIND_CHALLENGE` = 3 / `KIND_EVENT` = 4），0 = 不是公会战。
var guild_battle_kind := 0
## 商店页（原生状态 12／13／14）：`Field_Item_List_*`／`Field_Item_Buy_*`／`Field_Item_Sell_*`。
var shop_view: Control
## 食物制作页（原生状态 15，从商店列表第三行进）。
var food_view: Control
var shop_mode_code := 0
## 任务详情页或任务完成页（两者互斥）。
var quest_view: Control
var _quest_container: Control
var _quests: QuestTable
## 旅店页（原生状态 16）：`Field_Inn_*`。
var inn_view: Control
## 飞艇登船确认页（原生状态 4 `FIELD_STATE_WARP1`）：野外触控键 48 进。
var warp_confirm_view: Control
## 飞艇世界地图页（原生状态 5 `FIELD_STATE_WARP2`）：NPC 交互码 4 进。
var warp_world_view: Control
## 精灵管理所（原生 `GAME_STATE_MONSTER_LIST`=21，`GameCanvas` 的落点）：NPC 交互码 2 进。
var monster_menu_view: Control
## 合成页（原生 `GAME_STATE_MONSTER_MIX`=22）：管理所游标 0 的 −5 进。
var monster_mix_view: Control
var monster_enchant_view: Control
var debug_menu_view: Control
## 待定传送（原生 `MapData.warp_target_map_id/tile_x/tile_y`）：WARP1／WARP2 只写目的地，
## 换图发生在英雄 ANI 10 播完之后（`Field_Hero_procNext` → `Map_warpProc`）。
var _pending_warp: Dictionary = {}
## 英雄 ANI 10 播完后只置位，等当前帧的对象池推进结束、下一帧 `advance` 再换图；
## 否则换图会在 `field_actors.advance` 的循环里重建 actor 节点，循环继续用已释放的节点崩溃。
var _warp_ready := false
var encounter_view: Control
var _store: RefCounted
var _resources: Object
var _assets: Node
var _map_view: Node2D
var _actors: Node2D
@onready var _story_performance_host: StoryPerformanceHost = \
	$WorldViewport/World/StoryPerformanceHost as StoryPerformanceHost
@onready var _world_viewport: SubViewport = $WorldViewport
@onready var _story_camera: Camera2D = $StoryCameraViewport/StoryCamera
@onready var _camera_pan_actor: FieldActor = $StoryCameraViewport/PanMotion
var _story_camera_mode: Story.CameraMode = Story.CameraMode.FOLLOW
var _camera_pan_id: int = -1
var _chat_view: Control
var _map_name_view: Control
## 原生第二条消息条（`Game_msgInit(0, …)` 的 index 0）：`Map_warpProc:59-60` 的 404 走这里，
## 不进 `Game_infoInit` 的 8 槽提示栈。场景里由 `bar_index = 0` 的同一个 `MapNameView` 实例上移 20 px。
var _warp_blocked_bar: Control

## 下一条地图名称条的来源（`MapNameView.Source`）：原生 `Map_warpProc:54` 在 `GameCanvas_mapLOAD`
## 之后无条件 `Game_msgInit(1, MapData.reserved_0x10)`，同图传送也弹一次；剧情 opcode 14
## （`Evt_stdPROC` 的 case 0xE）载入当前这张图时没有换图，不重播（bm-P2-104）。
var _map_name_source: int = MapNameView.Source.STORY
## 已渲染的地图号：`"map"` 效果与它不同才算真的换了图。
var _shown_map_id := -1
## 跟随对象已被 `Op.CLEAR_ACTORS` 销毁（原生 `Evt_stdPROC:292-293` 的
## `Map_summonREMOVE/FREE`）：要等下一次 `Map_summonLOAD/CREATE`（opcode 0xB 或地图加载）
## 才重建；重建之前一个都不画。
var _summons_removed := false
## 上一帧是否把跟随对象放进了绘制队列（`Followers.visible`）。事件执行期间 `_advance_wild()`
## 整段跳过、不每帧 `_sync_actors()`，所以可见性翻转那一帧要靠这个标志补一次 sync。
var _followers_visible := true
## 事件里是否已经整屏黑过（bm-P2-103）：原生在事件期间照常绘制跟随对象（`Field_Basic_mPaint:11`
## 的 `Object_procDRAW` 只按 `active_state > 0` 收集，`Field_procCurr:144` 只跳过演算），换掉它们
## 的是黑屏之后的 `Op.LOAD_MAP`／`Op.CLEAR_ACTORS`。所以隐藏点取「第一次黑屏」——淡黑期间
## 跟随精灵随画面一起淡出，黑屏之后到事件结束都不再单独画；步号回到 0 时解锁。
var _event_covered := false
var _hero_summary: Control
@onready var _bag_full_hud: Node2D = $BagFullHud
@onready var _bag_full_indicator: BagFullIndicator = $BagFullHud/BagFullIndicator
var _minimap: Control
## 经验 +20% 窗口的 HUD（`Field_Basic_hero_DrawUI:64-77`）：图标是第 7 组第 18 号道具，
## 下方数字是 `(+7 + 59999) / 60000` 的剩余分钟。
## 分钟容器宽 21：使奇数宽数字按 `JC_grpGetANCHOR` 的整数居中规则取整。
var _exp_bonus_hud: Control
@onready var _exp_bonus_icon: ItemIcon = $ExpBonus/Icon
var _exp_bonus_minutes: Control
var _exp_bonus_ms_remainder := 0.0
var _exp_bonus_shown_minutes := -1
var _touch_view: Node2D
var _fade: ColorRect
var _cover: ColorRect
## 世界画面滤镜（原生 `Evt_eftSET`）：世界渲染进 `WorldViewport`，滤镜材质挂在
## 显示它的 `WorldView` 上，读的是这张渲染目标而不是屏幕；关闭时把材质置空。
var _world_filter: ShaderMaterial
var _world_view: TextureRect
var _map_effect: Node2D
var _narration_view: Control
## 一级（状态 15，`Game_Character_Select`）与二级（状态 16，与图鉴同一张 `Game_Book_Monster`）。
var _mastery_view: Control
var _starter_view: Control
var _story_choice_view: Control
## 当前显示的是哪一级：原生 `current_state_index_bits` 的 15／16 两位。
var _mastery_stage := Story.MasteryStage.MASTERY
## 第 7 组 16「专家的印章」打开的流派页：不走剧情事件门，只写 `preferredMastery`。
var _mastery_item_active := false
var _save_view: Control
var _motions: Dictionary = {}
var _hero_motion_id := -1
## 地图编号从 0 起，-1 表示当前不与任何传送格接触。
const NO_WARP_CONTACT: Vector3i = Vector3i(-1, -1, -1)
var _walk_warp_contact: Vector3i = NO_WARP_CONTACT
var _manual_motion_id := -1
var _next_runtime_motion_id := -2
var _manual_motion_blocked := false
## 进行中的采集：`{kind, tile, facing, action, from_action, play, hit}`。两遍英雄动作，
## 每遍第 6 帧让物件反应一次，第二遍命中帧才发道具（见 `_tick_map_harvest`）。
## 只在主角还播着这场采集的动作时成立：动作被顶替（按移动键走／跑）就整场作废。
var _harvest: Dictionary = {}
var _camera := FieldCamera.new()
## NPC 待机游走（原生 `Field_Npc_procNext` → `Field_procNext(npc, 40)`）：
## 无事件时每段待机结束有 50% 概率在**出生点** ±40 px 内随机走一段（`Object_objARRIVE`
## 的目标就是 `&y+3/+4` 的 home 坐标），走近主角 30 px 内则 `Object_objLOOK` 转向主角。
const NPC_WANDER_RADIUS := 40.0
## 原生 `Field_procCurr` 的 NPC 逐帧位移约 1 px / 50 ms。
const NPC_IDLE_SPEED := 20.0
var _npc_home: Dictionary = {}
var _npc_home_map := -1
var _npc_idle: Dictionary = {}
var _shake := Vector2.ZERO
var _battle_id := -1
var _touch_key := 0
## 帧号分派见 `MapItemInteraction`（166 → 167、152 反应帧 153..155、0／5／10 只对第 0 组）。
## 组号门控（`MapData.map_file_number` 由 `Map_mifLOAD:47` 从 MIF 头读出，
## 对应地图 Scene 根节点的 `map_group`）。
const MAP_OBJECT_GROUP_0 := 0
var _walk_direction := Vector2i.ZERO
var _walk_stick := GameKeys.Stick.new()
## 方向键堆栈：后按下的在栈顶，移动方向永远取栈顶；松开栈顶就回到底下那个按着的方向。
var _walk_stack: Array[Vector2i] = []
## 当前所在格（只用于同步剧情坐标与传送判定）。
var _walk_tile := Vector2i(-1, -1)
var _running := false
var _last_walk_direction := Vector2i.ZERO
var _last_walk_time := -1
var _played_time_remainder := 0.0
var _legacy_time_reported := false
## 消息提示栈（`main.tscn` 的 `MessageStack`，原生 `Game_infoDraw`）。
var messages: Control
var _followers: Dictionary = {}
var _encounter: Dictionary = {}
var _wild_respawns: Dictionary = {}
## 战斗 ANI 场景预读队列（identity）。`MonsterAnimation.warm()` 读入该场景并清掉
## `resource_local_to_scene`——不预读时首次开战的 `_load_action` 会按「物种 × 动作」各
## `instantiate()` 一次，每次实例化都深拷贝整份动画库（实测 6 只的首次开战 ≈0.8 s，
## 预读后 ≈20 ms）。启动预载（`startup_preload.gd`）已把清单中的精灵场景装进缓存，
## 之后取一个 identity 只是缓存查表（复测 0.01–0.05 ms）；冷缓存仍要 12–16 ms，所以只在
## 进场与遇敌转场时逐帧读一个。见 `wiki\battle\battle-performance.md`「复核（2026-11-23）」。
var _battle_warmup: Array[String] = []
## 原生 `Evt_chtMENU` 的交互码（NPC 记录第 18 字节，`NpcDefinition.interaction_code`）：
## 只有 `MONSTER_LIST`／`WARP`／`INN` 三条分支不问任务门、直接切页；`GUILD`／`SHOP_BUY`／
## `SHOP_SELL` 先问 `Qst_chtMENU(id, 交互码)`，default（`NONE` 与 7 以上的任意码）只问
## `Qst_chtMENU`、不开任何页面。
enum InteractionCode {
	NONE = 0,          ## default 分支：`Qst_chtMENU(id, 交互码)`，返回 0 就停在野外
	GUILD = 1,         ## → `FIELD_STATE_GUILD_LIST`(6)，问 `Qst_chtMENU(id, 1)`
	MONSTER_LIST = 2,  ## → `GAME_STATE_MONSTER_LIST`(21)
	SHOP_BUY = 3,      ## → `FIELD_STATE_ITEM_LIST`(12) + `shop_mode_code = 1`
	WARP = 4,          ## → `FIELD_STATE_WARP2`(5)
	INN = 5,           ## → `FIELD_STATE_INN`(16)
	SHOP_SELL = 6,     ## → `FIELD_STATE_ITEM_LIST`(12) + `shop_mode_code = 0`
}

## `ItemData.shop_mode_code` 的两个取值（`Evt_chtMENU`：交互码 3 写 1 装备店、6 写 0 道具店）。
const SHOP_MODE_ITEMS = 0
const SHOP_MODE_EQUIPMENT = 1
## `SERVICE_ROUTES` 里的 `shop_mode` 取它表示这个交互码开的不是商店页。
const SHOP_MODE_NONE = -1

## 原生 `Evt_chtMENU` 的跳转表（`CMP R1,#6` + 7 项表，含 default）：
## 交互码 → `{page, shop_mode}`；目标状态写在 `InteractionCode` 各成员注释里（2 号的目标在
## `GameCanvas`，不是 `FIELD_STATE_*`）。`shop_mode` 只在 `FIELD_STATE_ITEM_LIST` 上有意义
## （3 = 装备商店买，6 = 道具商店卖），其余是 `SHOP_MODE_NONE`。
const SERVICE_ROUTES := {
	InteractionCode.GUILD: {"page": ServicePage.GUILD, "shop_mode": SHOP_MODE_NONE},
	InteractionCode.MONSTER_LIST: {"page": ServicePage.MONSTER_MENU, "shop_mode": SHOP_MODE_NONE},
	InteractionCode.SHOP_BUY: {"page": ServicePage.SHOP, "shop_mode": SHOP_MODE_EQUIPMENT},
	InteractionCode.WARP: {"page": ServicePage.WARP_WORLD, "shop_mode": SHOP_MODE_NONE},
	InteractionCode.INN: {"page": ServicePage.INN, "shop_mode": SHOP_MODE_NONE},
	InteractionCode.SHOP_SELL: {"page": ServicePage.SHOP, "shop_mode": SHOP_MODE_ITEMS},
}
## `Evt_chtMENU` 里不问任务门的三条分支（case 2／4／5 直接 `FieldCanvas_SetNext`）；
## 其余交互码都先问 `Qst_chtMENU`（`_quest_gate`）。
const SERVICE_QUEST_GATE_EXEMPT := [
	InteractionCode.MONSTER_LIST, InteractionCode.WARP, InteractionCode.INN]
## 服务页按键映射：原生各页 `mKeyPressed` 收到的都是同一次 `JC_keyMODIFY` 的结果码
## （`-5` 确认／`-16` 返回／`-3`／`-4` 左右／`-1`／`-2` 上下，见 `Field_Inn_mKeyPressed`），
## 这里把物理键折成页面 `handle_key()` 认的动作名。
const SERVICE_KEYS := {
	KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter", KEY_SPACE: "Space",
	KEY_LEFT: "ArrowLeft", KEY_RIGHT: "ArrowRight", KEY_UP: "ArrowUp", KEY_DOWN: "ArrowDown",
	KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Escape",
}
## `Game_Monster_List_mKeyPressed` 只收上下与确认／返回，没有左右分支。
const MONSTER_LIST_KEYS := {
	KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter", KEY_SPACE: "Space",
	KEY_UP: "ArrowUp", KEY_DOWN: "ArrowDown", KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Escape",
}
## 野外服务页的唯一登记处，对应原生 `FieldLink.state_callbacks[]` 的同一条目：
## `FieldCanvas_SetNext` 按 `current_state_index_bits` 取 destroy／init 回调，
## `FieldCanvas_mKeyPressed` 取 `key_pressed_callback_address`。列：
## - `views`：该页当前持有的视图，按顺序取第一个存在的（子页在前——原生换页后只有新页在跑）；
## - `key_map`：按键映射（各页 `mKeyPressed` 收的键码集合）；
## - `close`：关闭者（原生 `destroy_callback_address`），由 `close_service_page()` 统一调用。
## 表里不登记「打开者」：能由交互码进入的页只在 `_dispatch_npc_service()` 里显式列出（原生
## `Evt_chtMENU` 的六条分支）。`ServicePage.QUEST` 没有交互码路由——原生 `field_state` 表里也没有
## 「任务列表」这一档，`FIELD_STATE_QUEST_DETAIL`(10) 与 `FIELD_STATE_QUEST_COMPLETE`(11) 只由
## `Qst_chtMENU` 切进（`_quest_gate` → `_open_quest_detail`／`_open_quest_complete`）。
## 原生出处：公会 `Field_Guild_List_mKeyPressed`、商店 `Field_Item_List_mKeyPressed`、
## 任务 `Qst_chtKeyPress`／`Battle_Win_mKeyPressed`、旅店 `Field_Inn_mKeyPressed`、
## 飞艇 `Field_Warp1_mKeyPressed`／`Field_Warp2_mKeyPressed`、
## 精灵三页 `Game_Monster_{List,Mix,Enchant}_mKeyPressed`。
## 新增一页 = 在 `ServicePage` 加一个成员 + 这里加一行。
const SERVICE_PAGES := {
	ServicePage.GUILD: {
		"views": ["guild_info_view", "guild_challenge_view", "guild_quest_view", "guild_menu_view"],
		"key_map": SERVICE_KEYS, "close": "_close_guild"},
	ServicePage.SHOP: {
		"views": ["food_view", "shop_view"],
		"key_map": SERVICE_KEYS, "close": "_close_shop"},
	ServicePage.QUEST: {
		"views": ["quest_view"],
		"key_map": SERVICE_KEYS, "close": "_close_quest"},
	ServicePage.INN: {
		"views": ["inn_view"],
		"key_map": SERVICE_KEYS, "close": "_close_inn"},
	ServicePage.WARP_CONFIRM: {
		"views": ["warp_confirm_view"],
		"key_map": SERVICE_KEYS, "close": "_close_warp_confirm"},
	ServicePage.WARP_WORLD: {
		"views": ["warp_world_view"],
		"key_map": SERVICE_KEYS, "close": "_free_warp_world"},
	ServicePage.MONSTER_MENU: {
		"views": ["monster_menu_view"],
		"key_map": MONSTER_LIST_KEYS, "close": "_close_monster_menu"},
	ServicePage.MONSTER_MIX: {
		"views": ["monster_mix_view"],
		"key_map": SERVICE_KEYS, "close": "_close_monster_mix"},
	ServicePage.MONSTER_ENCHANT: {
		"views": ["monster_enchant_view"],
		"key_map": SERVICE_KEYS, "close": "_close_monster_enchant"},
	ServicePage.DEBUG: {
		"views": ["debug_menu_view"],
		"key_map": SERVICE_KEYS, "close": "_close_debug_menu"},
}


## 宿主（`main.gd`）在加入场景后挂上提示栈：全局顶层 HUD，位置与地图／菜单无关。
func set_messages(node: Control) -> void:
	messages = node


## `Game_infoInit(icon_frame, text)`：图标帧号 < 0 表示无图标。
func _push_message(icon_frame: int, text: String) -> void:
	MessageStack.notify(icon_frame, text)


## 任务页接取／完成提示：事件接取由事件执行时直接推送，见 StoryQuests。
func _present_quest_set(quest_id: int, source := QuestSet.QUEST_SOURCE,
		suffix_record := Msg.Id.QUEST_ACCEPT_SUFFIX) -> void:
	if quest_id < 0 or _assets == null:
		return
	var quest_title := _quest_title(quest_id, source)
	MessageStack.push_quest(quest_title, suffix_record)


func _ready() -> void:
	_camera_pan_actor.configure(-1)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	_map_view = get_node("WorldViewport/World/MapView")
	_map_effect = get_node("WorldViewport/World/MapEffect")
	_map_effect.settled.connect(_on_map_effect_settled)
	_actors = get_node("WorldViewport/World/Actors")
	_actors.connect("animation_finished", _on_actor_animation_finished)
	_actors.connect("actor_removed", _on_actor_removed)
	_actors.connect("motion_arrived", _on_actor_motion_arrived)
	_actors.connect("motion_position_changed", _on_actor_motion_position_changed)
	_actors.connect("motion_cancelled", _on_actor_motion_cancelled)
	_actors.connect("motion_blocked", _on_actor_motion_blocked)
	_story_performance_host.actor_visibility_changed.connect(_on_story_actor_visibility_changed)
	_story_performance_host.fade_changed.connect(_on_story_fade_changed)
	_story_performance_host.screen_covered.connect(_on_story_screen_covered)
	_story_performance_host.cover_changed.connect(_on_story_cover_changed)
	_story_performance_host.shake_changed.connect(_on_story_shake_changed)
	_story_performance_host.segment_finished.connect(_on_story_segment_finished)
	_chat_view = get_node("ChatView")
	# 对话窗的按钮与字幕的整屏点击都由各自 Control 报上来。
	_chat_view.key_touched.connect(_on_chat_key_touched)
	_map_name_view = get_node("MapNameView")
	_warp_blocked_bar = get_node("WarpBlockedBar")
	_hero_summary = get_node("HeroSummary")
	_minimap = get_node("Minimap")
	_exp_bonus_hud = get_node("ExpBonus")
	_exp_bonus_minutes = get_node("ExpBonus/Minutes")
	_touch_view = get_node("TouchView")
	# 面板的按键由控件自己报（纯 Godot 输入）：按下开始走／开菜单，抬起结束按住的方向。
	_touch_view.key_pressed.connect(_on_touch_key_pressed)
	_touch_view.key_released.connect(_on_touch_key_released)
	_fade = get_node("Fade")
	_cover = get_node("Cover")
	_world_view = get_node("WorldView")
	_world_filter = _world_view.material as ShaderMaterial
	_world_view.material = null
	_narration_view = get_node("Narration")
	_narration_view.tapped.connect(_on_narration_tapped)
	_mastery_view = get_node("Mastery")
	_starter_view = get_node("Starter")
	_starter_view.back_requested.connect(_return_starter)
	_starter_view.starter_confirmed.connect(submit_mastery)
	_story_choice_view = get_node("StoryChoice")
	_story_choice_view.chosen.connect(_on_story_choice_chosen)
	_save_view = get_node("Save")
	_save_view.save_requested.connect(_save_page_requested)
	_save_view.closed.connect(_close_save)


func start_slot(store: RefCounted, slot: int, resources: Object, assets: Node,
		start: Dictionary = {}) -> bool:
	_store = store
	_resources = resources
	_assets = assets
	if messages != null and messages.has_method("configure"):
		messages.call("configure", _assets)
	_chat_view.configure(assets)
	var loaded: Dictionary = store.load_slot(slot)
	if loaded.status == "error":
		push_error("存档 %d 无法读取：%s；未覆盖损坏存档。" % [slot + 1, error_string(loaded.error)])
		_refresh()
		return false
	if loaded.status == "empty":
		loaded.progress["networkId"] = Story.generate_network_id()
	# 未知岛：从网络页进岛时直接落在目标地图上（原生 `Online_Unknown_Target_mRun` 的进岛分支
	# 在切回 GameCanvas 前就写好了 `MapData.map_id` 与 `hero_tile`，不是「先读档再传送」）。
	if not start.is_empty():
		Story.place_hero(loaded.progress, int(start["map_id"]),
			Vector2i(int(start["tile_x"]), int(start["tile_y"])))
	_actors.configure(assets)
	_map_effect.clear()
	if story != null:
		if story.item_inventory().full_changed.is_connected(_bag_full_indicator.present):
			story.item_inventory().full_changed.disconnect(_bag_full_indicator.present)
		story.dispose()
	story = Story.new(resources, loaded.progress, StoryBattle)
	story.item_inventory().full_changed.connect(_bag_full_indicator.present)
	_bag_full_indicator.present(story.item_inventory().is_full())
	story.initialize(loaded.status == "ready")
	# 原生 `FieldCanvas_load`：载入存档／进野外画布时，HP 归 0 的精灵恢复成 1 HP。
	story.restore_downed_monsters()
	_prepare_exp_bonus_hud()
	_queue_party_battle_animations()
	if not _drain_effects():
		return false
	_refresh()
	return true


## 队伍成员的战斗 ANI 排进预读队列：脚本战斗与公会挑战没有遇敌转场可用，
## 只能靠进图时的前几帧预热（野生遇敌另在 `_begin_encounter` 排入本场实际出场的物种）。
func _queue_party_battle_animations() -> void:
	var catalog = _assets.load_gameplay_catalog()
	for index: int in MenuModel.native_party_order(story.progress):
		var details: Dictionary = MenuModel.native_member_details(story.progress, catalog, index)
		var ball: Variant = details.get("ball")
		if ball is Dictionary and not (ball as Dictionary).is_empty():
			_queue_battle_identity(MonsterAnimation.battle_identity_for(int(ball.species), Battle.is_awakened(ball)))


## 本场战斗的全部出场物种（我方 3 只 + 敌方）→ 预读队列；空球与重复 identity 跳过。
func _queue_battle_animations(balls: Array) -> void:
	for ball: Variant in balls:
		if ball is Dictionary and not (ball as Dictionary).is_empty():
			_queue_battle_identity(MonsterAnimation.battle_identity_for(int(ball.species), Battle.is_awakened(ball)))


func _queue_battle_identity(identity: String) -> void:
	if identity.is_empty() or _battle_warmup.has(identity):
		return
	_battle_warmup.append(identity)


func _advance_battle_warmup() -> void:
	if _battle_warmup.is_empty():
		return
	MonsterAnimation.warm(_battle_warmup.pop_front())


## 开战前把队列读空：脚本战／公会战没有遇敌转场，等不到逐帧推进。
func _flush_battle_warmup() -> void:
	while not _battle_warmup.is_empty():
		_advance_battle_warmup()


## 经验加成窗口（`ParamData.standard_progress + 7`）的 HUD 图标：原生画的就是第 7 组第 18 号
## 的道具图标（`Field_Basic_hero_DrawUI:66` 的 `Menu_Item_DrawItem(60, 9, {1, 0x120007})`）。
func _prepare_exp_bonus_hud() -> void:
	var icon: Texture2D = null
	if _assets != null and _resources != null and _resources.has_method("load_gameplay"):
		var catalog: Variant = _resources.call("load_gameplay")
		if catalog is GameplayData:
			var bonus: ItemDefinition = catalog.item(ItemKind.id_of(
				ItemKind.Kind.GROUP_7, ItemEffect.EXP_BONUS_INDEX))
			if bonus != null:
				icon = _assets.item_icon(bonus.icon)
	_exp_bonus_icon.texture = icon


## `GameCanvas_mPaint:29-40`：`+5` 记本帧累计毫秒、`+7` 按同样的耗时递减；本帧耗时已经
## 不小于剩余值时直接清零（原生 `+7 = 0`），所以不会出现负数。
func _advance_exp_bonus(delta: float) -> void:
	if story == null:
		return
	var parameter: Variant = story.progress.get("parameter")
	if not parameter is Dictionary:
		return
	var remaining := Story.exp_bonus_remaining(parameter)
	if remaining <= 0:
		_exp_bonus_ms_remainder = 0.0
		return
	_exp_bonus_ms_remainder += delta * 1000.0
	var elapsed := int(_exp_bonus_ms_remainder)
	if elapsed <= 0:
		return
	_exp_bonus_ms_remainder -= elapsed
	parameter[Story.EXP_BONUS_KEY] = maxi(0, remaining - elapsed)
	if menu_open and menu_view != null:
		menu_view.sync_exp_bonus_remaining(int(parameter[Story.EXP_BONUS_KEY]))


## HUD 只在 `+7 > 0` 且地图 HUD 本身可见时出现；原生以分钟向上取整并补齐两位。
func _sync_exp_bonus_hud(style: int) -> void:
	var remaining := 0
	if story != null:
		remaining = Story.exp_bonus_remaining(story.progress.get("parameter"))
	_exp_bonus_hud.visible = style != 0 and remaining > 0
	if not _exp_bonus_hud.visible:
		_exp_bonus_shown_minutes = -1
		return
	var minutes := (remaining + EXP_BONUS_MINUTE_ROUND_UP) / EXP_BONUS_MINUTE_MS
	if minutes != _exp_bonus_shown_minutes:
		_exp_bonus_shown_minutes = minutes
		_exp_bonus_minutes.call("present", str(minutes).pad_zeros(2))


## 每帧推进：先决定角色动画是否运行，再按「菜单／遇敌转场／普通对话／正常地图」分派。
## 返回到处保持幂等——任何分支都只影响自己的部分。
func advance(delta: float) -> void:
	if not is_finite(delta) or delta < 0:
		return
	if _story_performance_host != null:
		_story_performance_host.set_active(_story_timeline_should_advance())
	_advance_step(delta)


func _story_timeline_should_advance() -> bool:
	return story != null and focused and not story.paused and \
		not _island_box_transaction_pending and \
		battle_view == null and not menu_open and not book_open and not save_open and \
		not service_open() and not WindowTransitionScript.any_open() and narration.is_empty() and \
		not _mastery_item_active and mastery.is_empty() and \
		(_encounter.is_empty() or _encounter.stage == "battle") and \
		not dialogue.get("ordinary", false)


func _advance_step(delta: float) -> void:
	var hud_active := not _island_box_transaction_pending \
		and story != null and focused and is_finite(delta) and delta >= 0.0
	_map_name_view.set_animation_active(hud_active)
	_warp_blocked_bar.set_animation_active(hud_active)
	_minimap.set_pulse_active(hud_active and _minimap.visible \
		and not (menu_open or book_open or save_open or service_open() or WindowTransitionScript.any_open()) \
		and narration.is_empty() and not _mastery_item_active and mastery.is_empty() \
		and (_encounter.is_empty() or _encounter.stage == "battle"))
	if _island_box_transaction_pending:
		return
	# 原生 `Object_procRUN:13`：事件执行中（`EvtData.step_index > 0`）且暂停位（`EvtData+12`，
	# 事件 opcode 22 的首个参数）恰为 1 时，整轮对象池推进被跳过——帧位移
	# （`Object_procCURR` → `Object_procMOVE`）、`decode_frame`／`current_frame` 回调与
	# `recent_positions` 滚动都在这一轮里，所以英雄的逐格位移与逐帧动画一起冻结。
	# 这是本文件唯一的暂停判据：动画开关与位移推进都从它取。
	var objects_paused: bool = story != null and story.objects_paused()
	# 原生每次绘制都重算 `v13`，所以已显示的消息在切档时立刻跟着走，不等下一条。
	# `GameCanvas_mPaint:29-40` 在每次绘制里推进经验加成窗口，与本帧其余推进无关。
	_advance_exp_bonus(delta)
	_actors.set_motions_paused(_motions_paused())
	_actors.set_monster_running(story != null and focused and
		not menu_open and not book_open and not save_open and not service_open() and battle_view == null and
		_encounter.is_empty() and
		narration.is_empty() and mastery.is_empty() and
		not objects_paused)
	if story == null or not focused or \
			not is_finite(delta) or delta < 0:
		return
	# 预读排在菜单／转场／对话这些等待帧里做，不额外占一帧。
	_advance_battle_warmup()
	_position_camera(delta)
	if menu_open or book_open or save_open or service_open() or WindowTransitionScript.any_open():
		return
	if not narration.is_empty():
		_narration_view.advance(delta)
		_advance_narration()
		_refresh()
		return
	if _mastery_item_active or not mastery.is_empty():
		_refresh()
		return
	if not _encounter.is_empty() and _encounter.stage != "battle":
		return
	# 原生存的是环绕的毫秒累计，这里按整数毫秒进位后回写，保持与原版一致的回绕行为。
	if story.progress.has("playedTimeMs"):
		_played_time_remainder += delta * 1000.0
		var elapsed := int(_played_time_remainder)
		_played_time_remainder -= elapsed
		story.progress.playedTimeMs = (int(story.progress.playedTimeMs) + elapsed) & 0xFFFFFFFF
	elif not _legacy_time_reported:
		push_warning("Legacy save has no recorded play time; its historical duration remains unknown.")
		_legacy_time_reported = true
	if battle_view == null:
		if _warp_ready and not _pending_warp.is_empty():
			_apply_pending_warp()
			return
		# 镜头等交接可能已排入新的移动指令，先同步它们，不能让旧目标抢先推进。
		if not _drain_effects():
			return
		if not dialogue.get("ordinary", false):
			story.pump()
		if not _drain_effects():
			return
		objects_paused = story.objects_paused()
		_actors.set_motions_paused(_motions_paused())
		_actors.set_monster_running(story != null and focused and
			not menu_open and not book_open and not save_open and not service_open() and battle_view == null and
			_encounter.is_empty() and narration.is_empty() and mastery.is_empty() and
			not objects_paused)
		_ensure_manual_motion()
		if not _drain_effects():
			return
		# 步号回到 0（事件链结束）就解锁「黑屏后不画」；隐藏点由淡黑那一帧的
		# `_mark_event_screen_black()` 落地，这里只补可见性翻转时那一次 sync。
		if not Followers.event_step_running(story.progress):
			_event_covered = false
		_refresh_followers()
		_advance_npc_idle(delta)
		_advance_actor_animations(delta, objects_paused)
		_tick_map_harvest()
		if not _drain_effects():
			return
		_chat_view.advance(delta)
		_advance_wild_respawns(delta)
		_advance_wild(delta)
	_refresh()


func _advance_actor_animations(delta: float, objects_paused: bool) -> void:
	var manual_movement := _manual_motion_id != -1
	_actors.advance(delta, not objects_paused,
		not manual_movement or _actors.hero_pushing_terrain())


func _advance_wild_respawns(delta: float) -> void:
	if not dialogue.is_empty() or int(story.progress.cursor) > 0:
		return
	for index: int in _wild_respawns.keys():
		_wild_respawns[index] = float(_wild_respawns[index]) - delta
		if float(_wild_respawns[index]) <= 0.000000001:
			if story.respawn_wild(index):
				_wild_respawns.erase(index)
				_sync_actors()
			else:
				push_error("野怪刷新失败，详见错误日志。")
				_clear_walk_input()
				return


func _advance_wild(delta: float) -> void:
	if not _encounter.is_empty() or \
			story.stable_state().is_empty():
		return
	var hero := Vector2(_actor(0).x, _actor(0).y) * TILE
	var contacted := Wild.contact(story.progress.actors, hero)
	if contacted.is_empty():
		var remaining := delta
		while remaining > 0.0:
			var step := minf(remaining, CAMERA_FRAME_SECONDS)
			Wild.advance(story.progress.actors, story.map.terrain, hero, step, story._roll)
			remaining -= step
			contacted = Wild.contact(story.progress.actors, hero)
			if not contacted.is_empty():
				break
		_sync_actors()
	if not contacted.is_empty():
		_begin_encounter(contacted)


func _begin_encounter(contacted: Dictionary) -> void:
	if not _encounter.is_empty() or battle_view != null:
		return
	var table_error := Battle.drop_table_error()
	if not table_error.is_empty():
		note = table_error
		push_error(table_error)
		return
	var ready_party := false
	for index: int in MenuModel.native_party_order(story.progress):
		var details := MenuModel.native_member_details(story.progress, _assets.load_gameplay_catalog(), index)
		if details.hp != null and int(details.hp) > 0:
			ready_party = true
			break
	if not ready_party:
		note = "没有可行动的出战怪物；不能开始野怪战斗。"
		return
	var combat := Wild.battle_entry(story, contacted)
	if combat == null:
		note = "遭遇配置无效，不能开始野怪战斗。"
		return
	story.combat = combat
	# 遇敌转场（0.75 s）期间逐帧预读本场 6 只的 ANI：首次开战的同步加载不再落在 `start()` 里。
	_queue_battle_animations(story.combat.balls)
	_encounter = {"stage": "capture", "actor": int(contacted.id)}
	_clear_walk_input()
	# 撞怪可能发生在走位中途：丢掉那一步，否则战斗结束后它会接着滑完（角色已是待机动作）。
	_motions.erase(-1)
	_actor(0).action = FieldAction.Hero.IDLE
	_sync_actors()
	# 这里不停曲：原生此时是 `GAME_STATE_READY_BATTLE`(4)，`GameCanvas_mdaPlay` 只对状态 3
	# （战斗画布）选曲，野外曲一直放到战斗画布打开（见 `_create_battle_view`）。
	_refresh()
	call_deferred("_capture_battle_transition")


func _encounter_captured(image: Image) -> void:
	if _encounter.get("stage") != "capture":
		return
	UiWindows.set_background(image)
	if _encounter.has("actor"):
		var actor := _actor(int(_encounter.actor))
		if actor.is_empty() or not actor.has("wild") or not actor.wild.has("spawn_index"):
			push_error("野怪遇敌缺少出生槽：%d" % int(_encounter.actor))
			return
		_wild_respawns[int(actor.wild.spawn_index)] = Wild.RESPAWN_SECONDS
		story.progress.actors = story.progress.actors.filter(
			func(actor: Dictionary) -> bool: return int(actor.id) != int(_encounter.actor))
		_sync_actors()
	_encounter.stage = "transition"


func _create_encounter_view() -> void:
	encounter_view = EncounterScene.instantiate()
	encounter_view.z_index = 320
	add_child(encounter_view)
	encounter_view.completed.connect(_encounter_finished)
	encounter_view.battle_ready.connect(_encounter_ready)
	encounter_view.effect_requested.connect(func(id: int): effect_requested.emit(id))
	encounter_view.captured.connect(_encounter_captured)


## 「战斗准备」动画播完：战斗界面先开在转场层下面，再由 `Battle_Ready_mPaint`
## 那 5 帧黑幕淡出把它露出来，避免直接闪到战斗界面。
func _encounter_ready() -> void:
	if _encounter.get("stage") != "transition" or battle_view != null:
		return
	_encounter.stage = "battle"
	if encounter_view != null:
		move_child(encounter_view, get_child_count() - 1)
		encounter_view.z_index = 320
	_create_battle_view(int(_encounter.get("battle_id", -2)))


func _encounter_finished() -> void:
	if _encounter.get("stage") != "battle" or encounter_view == null:
		return
	remove_child(encounter_view)
	encounter_view.queue_free()
	encounter_view = null
	# 剧情战的转场层收掉就只剩战斗界面：清 `_encounter` 并把暂停交回 `_field_paused()`，
	# 否则战斗结束后的 `story.complete_battle()` 会被暂停挡住、后续剧情不再推进。
	if _battle_id != -2:
		_encounter.clear()
		_restore_field_pause()
	_refresh()


## 消费 Story 产出的场景效果（Evt_* 指令的结果），逐个落到视图上。
## 事件推进后的效果按顺序套用。
func _apply_map_effect(effect: Dictionary) -> bool:
	# 换图先取消移动；镜头保留旧位置，继续跟随新地图目标。
	if _camera_pan_id >= 0:
		push_error("换图中断了剧情镜头。")
		return false
	var switched: bool = _shown_map_id != int(effect.mapId)
	# BattleMap.setup 同时需要 info 与 terrain，因此传完整载荷。
	if not _map_view.render_map(effect.map, _assets):
		push_error("地图无法显示：%s" % _map_view.last_error)
		return false
	if not _map_view.set_move_rects(story.move_rects()):
		return false
	if not _actors.set_map_objects(effect.map.info, story.event_map_objects(),
			_map_object_state(int(effect.map.get("id", -1)))):
		push_error("地图物件绘制失败，请查看资源错误。")
		return false
	_suspend_story_camera()
	for id: int in _motions.keys():
		_cancel_field_motion(id, false)
	_shown_map_id = int(effect.mapId)
	if switched:
		_map_name_source = MapNameView.Source.WARP
	_minimap.set_map(effect.map)
	_followers.clear()
	# FieldCanvas_load 的 Map_summonLOAD/CREATE 在地图加载时重建被清除的跟随对象。
	_summons_removed = false
	_harvest = {}
	_walk_tile = Vector2i(-1, -1)
	_walk_warp_contact = NO_WARP_CONTACT
	_sync_actors()
	return true


func _apply_move_effect(effect: Dictionary) -> bool:
	if bool(effect.follow) and not _valid_actor_camera_mode(effect):
		push_error("演员跟随镜头模式缺失或无效。")
		return false
	if bool(effect.follow) and _camera_pan_id >= 0:
		push_error("角色跟随中断了剧情镜头。")
		return false
	var actor: Dictionary = _actor(int(effect.actor.id))
	if actor.is_empty():
		push_error("移动角色不存在。")
		return false
	var speed: Variant = effect.get("speed_pixels_per_second", 0.0)
	if not (speed is float or speed is int):
		push_error("剧情移动速度必须是数字。")
		return false
	# Object_objARRIVE 覆盖同一对象的旧目的地，先取消旧移动避免互相对拉。
	for motion_id: int in _motions.keys():
		if int(_motions[motion_id].actor.get("id", -1)) == int(actor.id):
			_cancel_field_motion(motion_id)
	var motion_id := int(effect.id)
	if not _actors.start_motion(int(actor.id), motion_id, _point(actor),
			_point(effect.destination), float(speed)):
		return false
	_motions[motion_id] = {"actor": actor, "kind": "story",
		"destination": effect.destination,
		"follow": effect.follow}
	if int(actor.id) == 0:
		_hero_motion_id = motion_id
	# p[2] > 0 锁定镜头目标，持续到下一次 Evt_camSET 或事件链结束。
	if bool(effect.follow):
		_follow_story_actor(effect)
	return true


func _cancel_field_motion(effect_id: int, commit_position: bool = true) -> void:
	var motion: Dictionary = _motions.get(effect_id, {})
	if motion.is_empty():
		return
	var actor: Dictionary = motion["actor"]
	if not _actors.cancel_motion(int(actor.id), effect_id, commit_position):
		push_error("演员移动取消失败：%d" % effect_id)


func _apply_mastery_effect(effect: Dictionary) -> bool:
	if not effect.get("stage") is int or int(effect.stage) not in [
			Story.MasteryStage.MASTERY, Story.MasteryStage.STARTER]:
		push_error("剧情流派选择缺少有效的阶段。")
		return false
	var stage: int = int(effect.stage)
	if stage == Story.MasteryStage.STARTER:
		if not effect.get("mastery") is int:
			push_error("初始精灵选择缺少有效的流派。")
			return false
		# GameCanvas_SetNext 切换到自己播放开窗动画的二级页。
		var catalog := _gameplay_catalog()
		if catalog == null or not _present_starter(effect, catalog):
			push_error("原初始精灵页无法显示：缺少原物种或游戏数值表。")
			return false
		_mastery_view.clear()
	elif not _mastery_view.present(_mastery_names(effect.species)):
		push_error("原流派选择无法显示：%s" % _mastery_view.last_error)
		return false
	mastery = effect
	_mastery_stage = stage
	return true


func _apply_map_filter(effect: Dictionary) -> void:
	if _world_filter == null:
		return
	_world_filter.set_shader_parameter("mode", int(effect.mode))
	if int(effect.mode) != 0:
		_world_view.material = _world_filter
	else:
		_world_view.material = null


func _drain_effects() -> bool:
	_sync_story_npc_prompt()
	for effect: Dictionary in story.take_effects():
		if false:
			break
		match effect.kind:
			"map":
				if not _apply_map_effect(effect):
					return false
			"map-collision":
				if not _map_view.set_move_rects(effect.rects):
					return false
			"map-name":
				_map_name_view.present(effect.text, _map_name_source)
				_map_name_source = MapNameView.Source.STORY
			"actors":
				_sync_actors()
			"summons-removed":
				# 原生 `Evt_stdPROC:292-293`（opcode 0xC）：`Map_summonREMOVE` + `Map_summonFREE`，
				# 跟随对象整个销毁，重建要等下一次 `Map_summonLOAD/CREATE`。
				_followers.clear()
				_summons_removed = true
				_sync_actors()
			"summons-rebuilt":
				# 原生 `Map_summonLOAD` + `Map_summonCREATE`（opcode 0xB 与地图加载）：按当前队伍
				# 重新建三个跟随对象并摆到主角坐标。
				_followers.clear()
				_wild_respawns.clear()
				_summons_removed = false
				_sync_actors()
			"focus":
				if _camera_pan_id >= 0:
					push_error("镜头切换中断了剧情镜头。")
					return false
				_stop_story_camera()
				_camera.set_focus(_point(effect.position))
				if effect.has("mode"):
					_apply_camera_focus(effect)
				else:
					_position_camera()
			"camera-pan":
				_stop_story_camera()
				if not _start_camera_pan(effect):
					return false
			"move":
				if not _apply_move_effect(effect):
					return false
			"move-cancel":
				_cancel_field_motion(int(effect.motion_id), false)
			"move-camera":
				if not _valid_actor_camera_mode(effect):
					push_error("演员跟随镜头模式缺失或无效。")
					return false
				if not _follow_story_actor(effect):
					return false
			"dialogue":
				dialogue = effect
				dialogue_index = 0
			"narration":
				if not _narration_view.present(effect.records, int(effect.placement)):
					return false
				narration = effect
			"mastery-select":
				if not _apply_mastery_effect(effect):
					return false
			"story-choice":
				story_choice = effect
				_clear_walk_input()
				_story_choice_view.present()
			"map-filter":
				_apply_map_filter(effect)
			"map-effect":
				if _map_effect.present(effect):
					_on_map_effect_settled(int(effect.id))
			"objects-paused":
				# 暂停位本身不画东西：冻结／恢复由 `advance` 每帧的 `objects_paused` 重算
				# （原生 `Object_procRUN:13` 是逐帧判定，不是一次性效果）。
				pass
			"portals-refresh":
				if not _actors.sync_portals(effect.info, effect.objects, effect.state):
					push_error("传送门刷新失败，请查看资源错误。")
					return false
			"save":
				_save_from_event(effect.progress)
			"fade":
				_set_fade_state(int(effect.color), float(effect.alpha))
			"timeline":
				# 战斗退出会在帧内继续剧情；启动片段前先交回推进权限，不能等下一帧再恢复。
				_story_performance_host.set_active(_story_timeline_should_advance())
				if not _story_performance_host.play_segment(
						StringName(effect.animation), int(effect.id), effect.get("data", {})):
					push_error("剧情时间轴无法播放。")
					return false
			"timeline-cancel":
				if not _story_performance_host.cancel_segment(int(effect.timeline_id)):
					push_error("剧情时间轴取消信号没有对应的活动片段。")
					return false
			"cover":
				_set_cover_state(int(effect.get("color", BLACK_RGB)), bool(effect.enabled))
			"shake":
				_shake = Vector2(effect.x, effect.y)
				_position_camera()
			"battle":
				_open_battle(int(effect.id))
			"game-over":
				# 原事件战败北（`Battle_Die_mRun` 子状态 2／6 → `Game_out()`）：回标题即终局，
				# 后续效果不再套用。
				_back_to_title()
				return false
			"music":
				music_requested.emit(int(effect.track))
			"changed":
				pass
			_:
				push_error("原场景效果尚未接通：%s" % effect.kind)
	_map_name_source = MapNameView.Source.STORY
	return true


## 分级地图特效播完 5 帧爬坡：放行原事件（原生这一步不占帧，见 `wiki\field\map-effects.md` 第 5 节）。
func _on_map_effect_settled(effect_id: int) -> void:
	if story != null:
		story.complete_effect(effect_id)


func _actor(id: int) -> Dictionary:
	for actor: Dictionary in story.progress.actors:
		if int(actor.id) == id:
			return actor
	return {}


func _sync_actors() -> void:
	_sync_story_npc_prompt()
	# Only explicit record-index bindings are accepted; resource IDs are not sprite IDs.
	Wild.bind(story.progress.actors, story.map.info.get("monster_spawns", []), _assets)
	_sync_quest_icons()
	var actors: Array = story.progress.actors.duplicate()
	# 跟随精灵的可见性只有两个依据：被 `Op.CLEAR_ACTORS` 清场（等下一次 `Map_summonLOAD/CREATE`
	# 才重建），以及事件里第一次整屏黑过（`Followers.visible` 的原生依据写在那一处）。
	_followers_visible = Followers.visible(_summons_removed, _event_covered)
	if _followers_visible:
		actors.append_array(Followers.sync(_followers, story.progress, _actor(0)))
	_actors.sync(actors, story.map.info.get("npc_bindings", []))


## 演出门与事件状态同帧同步；暂停、换图和剧情战交接不能恢复普通靠近提示。
func _sync_story_npc_prompt() -> void:
	if _actors != null:
		_actors.set_story_presentation_active(story != null and story.presentation_active())


## 跟随精灵可见性翻转时补一次 `_sync_actors()`：事件执行期间 `_advance_wild()` 整段跳过、
## 不每帧 sync，靠这一处把隐藏／恢复落在触发它的同一帧。
func _refresh_followers() -> void:
	if Followers.visible(_summons_removed, _event_covered) != _followers_visible:
		_sync_actors()


## 事件里第一次整屏黑（`Op.FADE` 的黑色到不透明、`Op.WAIT` 的整屏填充）：锁存到事件结束，
## 期间不再单独绘制跟随精灵。原生就是在这之后重建／销毁跟随对象（`Map_warpProc:21-22` 的地图
## 重载与 `Evt_stdPROC:292-293` 的清场都在黑屏记录之后），画面已经全黑，不该再单独露出来。
func _mark_event_screen_black() -> void:
	if _event_covered or story == null or not Followers.event_step_running(story.progress):
		return
	_event_covered = true
	_refresh_followers()


## `Qst_icoSET`：原生给每个 `object_kind == 3`（NPC）对象写 `Qst_icoGET` 的结果，
## 由 `Field_Emoticon_procDraw` 画头顶图标、`Map_miniDRAW` 画小地图色块。
## 本工程的 kind 3 就是「有 NPC 绑定」的那些 actor（主角与怪物没有这个字段）。原生在
## `Field_Basic_init`／事件推进／计数达标／对话结束／任务页确认时刷新；这里随角色同步与 HUD 刷新
## 重算，覆盖同样的时机。
func _sync_quest_icons() -> void:
	if story == null:
		return
	var info: Dictionary = story.map.get("info", {})
	# `Qst_icoGET:15-17` 先把「事件步」的状态读一次（原生 `EvtData.step_index/step_kind/
	# item_condition_parameter` 是全局快照），整张图共用同一份，不必每个 NPC 各取一遍事件资源。
	var step: Dictionary = story.event_step()
	for binding: Dictionary in info.get("npc_bindings", []):
		var npc_id := int(binding.get("record_index", -1))
		var actor := _actor(npc_id)
		if actor.is_empty():
			continue
		var code := _quest_icon_code(npc_id, step)
		if code < 0:
			continue
		actor["quest_status"] = code
	_actors.refresh_emotions()


## `Qst_icoGET` 的返回码（0 无／2 可接／3 进行中／4 达成／5 事件任务）；任务表或任务日志取不到时
## 返回 −1 表示「未知」，这时不覆盖对象上已有的任务码。任务表由注入的资源目录提供，
## 内容加载配置错误由资源目录报告。
func _quest_icon_code(npc_id: int, step: Dictionary) -> int:
	if story == null:
		return -1
	# `:15-16`：事件正在执行记录时**一律 0**，连任务表那套 2／3／4 都不画。
	if QuestMark.suppresses_marks(step):
		return QuestMark.Code.NONE
	# `:17`：停在首记录且这一步是「等与该交互号对象对话」时，只有被等的那一个对象拿 5。
	var event_code := QuestMark.event_step_code(step, npc_id)
	if event_code != QuestMark.Code.NONE:
		return event_code
	var log: QuestLog = story.quest_log()
	if log == null:
		return -1
	var table: QuestTable = _quest_table_resource()
	if table == null:
		return -1
	return log.status(table, npc_id, _quest_context(), story.progress)


static func _point(point: Dictionary) -> Vector2:
	return Vector2(float(point.x), float(point.y)) * TILE + Vector2(8, 8)


func _position_camera(delta: float = 0.0) -> void:
	var dimensions: Vector2 = Vector2(_map_view.map_size_tiles) * TILE
	var idle: bool = not story.running and int(story.progress.cursor) == 0 and \
		story._pending.is_empty() and story._motions.is_empty()
	var locked := {}
	if not idle and _camera.actor_id >= 0:
		locked = _actor(_camera.actor_id)
	if _camera_pan_id >= 0:
		_camera.center = _camera_pan_actor.position
	elif _story_camera_mode == Story.CameraMode.PAN_FAST and not locked.is_empty():
		_update_story_camera(dimensions, locked)
	else:
		_stop_story_camera()
		_camera.update(dimensions, idle, story.progress.camera, locked, _actor(0), delta)
	_apply_camera_transform()


func _apply_camera_focus(effect: Dictionary) -> void:
	var dimensions: Vector2 = Vector2(_map_view.map_size_tiles) * TILE
	if int(effect.mode) == Story.CameraMode.INSTANT:
		_camera.center = FieldCamera.clamp_target(_point(effect.position), dimensions)
		_camera.initialized = true
	elif not _camera.initialized:
		_camera.update(dimensions, true, null, {}, _actor(0), 0.0)
	_apply_camera_transform()


func _apply_camera_transform() -> void:
	# TileMap 与 shader 物件共用整数像素原点，避免小数位移使接边落在不同像素上。
	# 只对最终绘制位移取整（含震屏），保留镜头中心的精度用于跟随收敛与事件到位判定。
	var offset := (Vector2(200, 120) - _camera.center + _shake +
		_story_camera_offset()).round()
	_world_viewport.canvas_transform = Transform2D(0.0, offset)
	# 特效层在 World 里夹在 MapView 与 Actors 之间，要自己抵消镜头偏移才始终盖满视口
	# （原生 `Map_eftDRAW` 填的就是整个屏幕矩形）。
	_map_effect.position = -offset
	_actors.set_visible_world_rect(Rect2(-offset, Vector2(400, 240)))


func _valid_actor_camera_mode(effect: Dictionary) -> bool:
	return effect.get("camera_mode") is int and int(effect.camera_mode) in [
		Story.CameraMode.INSTANT, Story.CameraMode.PAN_FAST]


func _follow_story_actor(effect: Dictionary) -> bool:
	if _camera_pan_id >= 0:
		push_error("角色跟随中断了剧情镜头。")
		return false
	var mode: Story.CameraMode = int(effect.camera_mode) as Story.CameraMode
	if mode != Story.CameraMode.PAN_FAST:
		_stop_story_camera()
	_story_camera_mode = mode
	_camera.actor_id = int(effect.actor.id)
	return true


## Camera2D owns the follow clock; the non-rendering viewport keeps the existing
## integer-aligned world transform, shake and screen-space effects in one pipeline.
func _update_story_camera(dimensions: Vector2, actor: Dictionary) -> void:
	var target: Vector2 = FieldCamera.clamp_target(_point(actor), dimensions)
	if not _story_camera.enabled:
		_story_camera.limit_left = floori(minf(0.0, (dimensions.x - 400.0) / 2.0))
		_story_camera.limit_top = floori(minf(0.0, (dimensions.y - 240.0) / 2.0))
		_story_camera.limit_right = ceili(maxf(dimensions.x, (dimensions.x + 400.0) / 2.0))
		_story_camera.limit_bottom = ceili(maxf(dimensions.y, (dimensions.y + 240.0) / 2.0))
		if not _camera.initialized:
			_camera.center = target
			_camera.initialized = true
		_story_camera.position = _camera.center
		_story_camera.enabled = true
		_story_camera.reset_smoothing()
	_story_camera.position = target
	_camera.center = _story_camera.get_screen_center_position()


func _suspend_story_camera() -> void:
	if _story_camera != null and _story_camera.enabled:
		_camera.center = _story_camera.get_screen_center_position()
		_story_camera.enabled = false


func _stop_story_camera() -> void:
	_suspend_story_camera()
	_story_camera_mode = Story.CameraMode.FOLLOW


func _story_camera_offset() -> Vector2:
	if _story_performance_host == null:
		return Vector2.ZERO
	return _story_performance_host.camera_offset()


func _start_camera_pan(effect: Dictionary) -> bool:
	var id: int = int(effect.id)
	if int(effect.mode) not in [Story.CameraMode.PAN_FAST, Story.CameraMode.PAN_SLOW]:
		push_error("剧情镜头移动模式不受支持。")
		return false
	if _camera_pan_actor == null or _camera_pan_id >= 0:
		push_error("剧情镜头移动组件不可用或正在运行。")
		return false
	var target: Vector2 = FieldCamera.clamp_target(_point(effect.position),
		Vector2(_map_view.map_size_tiles) * TILE)
	var step: float = FieldCamera.FAST_STEP
	if int(effect.mode) == Story.CameraMode.PAN_SLOW:
		step = FieldCamera.SLOW_STEP
	if not _camera.initialized:
		_camera.center = target
		_camera.initialized = true
	_camera.set_focus(target)
	_camera_pan_actor.motion_position = _camera.center
	if _camera_pan_actor.start_motion(id, {}, _camera.center, target, step / CAMERA_FRAME_SECONDS):
		_camera_pan_id = id
		return true
	push_error("剧情镜头移动无法启动。")
	return false


func _on_story_camera_pan_arrived(id: int) -> void:
	if id != _camera_pan_id:
		push_error("剧情镜头到达信号没有对应的移动效果。")
		return
	_camera.center = _camera_pan_actor.position
	_camera_pan_id = -1
	_position_camera()
	_complete_camera_pan(id)


func _complete_camera_pan(id: int) -> void:
	if not story.complete_camera(id):
		push_error("镜头到位后未能完成剧情等待。")


func _on_actor_motion_arrived(actor_id: int, effect_id: int) -> void:
	var motion: Dictionary = _motions.get(effect_id, {})
	if motion.is_empty() or int(motion.actor.get("id", -1)) != actor_id:
		push_error("通用演员到达信号没有对应的移动效果。")
		return
	var kind := String(motion.get("kind", "story"))
	_motions.erase(effect_id)
	if kind == "story":
		_finish_story_actor_motion(effect_id)
		return
	if kind == "npc_idle":
		_finish_npc_idle_motion(actor_id, effect_id)


func _finish_story_actor_motion(effect_id: int) -> void:
	if _hero_motion_id == effect_id:
		_hero_motion_id = -1
	if not story.complete_effect(effect_id):
		push_error("通用演员到达信号未能完成剧情移动。")
		return
	call_deferred("_sync_actors")


func _finish_npc_idle_motion(actor_id: int, effect_id: int) -> void:
	var state: Dictionary = _npc_idle.get(actor_id, {})
	if state.is_empty() or int(state.get("motion_id", -1)) != effect_id:
		return
	state.erase("motion_id")
	state["target"] = null
	state["wait"] = 0.5 + randf() * 0.5
	_npc_idle[actor_id] = state
	var actor := _actor(actor_id)
	if actor.is_empty():
		return
	actor.action = FieldAction.Hero.IDLE
	_sync_actors()


func _on_actor_motion_position_changed(actor_id: int, effect_id: int,
		position: Vector2) -> void:
	var motion: Dictionary = _motions.get(effect_id, {})
	var actor: Dictionary = motion.get("actor", {})
	var live_actor := _actor(actor_id)
	if motion.is_empty() or actor.is_empty() or not is_same(live_actor, actor):
		push_error("通用演员位置更新引用了已替换的移动对象。")
		return
	if String(motion.get("kind", "story")) != "story":
		_update_local_actor_motion(actor_id, effect_id, motion, actor, position)
		return
	_update_story_actor_motion(actor_id, effect_id, motion, actor, position)


func _update_story_actor_motion(actor_id: int, effect_id: int, motion: Dictionary,
		actor: Dictionary, position: Vector2) -> void:
	var previous := Vector2(float(actor.x), float(actor.y))
	var current := (position - Vector2(TILE / 2.0, TILE / 2.0)) / TILE
	if not story.update_motion_position(effect_id, current):
		push_error("通用演员位置更新没有对应的剧情移动。")
		return
	if actor_id == 0:
		Followers.advance(_followers, previous, current,
			int(actor.action) == FieldAction.Hero.RUN,
			not Followers.event_step_running(story.progress))
	if bool(motion.get("follow", false)):
		_camera.focus = _point(actor)
		_position_camera()
	_actors.update_position(actor)


func _update_local_actor_motion(actor_id: int, effect_id: int, motion: Dictionary,
		actor: Dictionary, position: Vector2) -> void:
	var previous := Vector2(float(actor.x), float(actor.y))
	var current := (position - Vector2(TILE / 2.0, TILE / 2.0)) / TILE
	actor.x = current.x
	actor.y = current.y
	if actor_id == 0:
		Followers.advance(_followers, previous, current,
			int(actor.action) == FieldAction.Hero.RUN,
			not Followers.event_step_running(story.progress))
		if String(motion.get("kind", "")) == "manual":
			_actors.advance_hero_motion(previous.distance_to(current))
			_camera.focus = _point(actor)
			_follow_walk_tile(actor, effect_id)
	_actors.update_position(actor)
	if actor_id == 0:
		_position_camera()


func _on_actor_motion_cancelled(actor_id: int, effect_id: int) -> void:
	var motion: Dictionary = _motions.get(effect_id, {})
	if not motion.is_empty() and int(motion.actor.get("id", -1)) != actor_id:
		push_error("通用演员取消信号与移动演员不匹配。")
		return
	var kind := String(motion.get("kind", "story"))
	if kind == "story" and story != null and story._motions.has(effect_id):
		if not story.cancel_move(effect_id):
			return
	_motions.erase(effect_id)
	if _hero_motion_id == effect_id:
		_hero_motion_id = -1
	if _manual_motion_id == effect_id:
		_manual_motion_id = -1
	if kind == "npc_idle":
		_finish_npc_idle_motion(actor_id, effect_id)


func _on_actor_motion_blocked(actor_id: int, effect_id: int) -> void:
	var motion: Dictionary = _motions.get(effect_id, {})
	if motion.is_empty() or int(motion.actor.get("id", -1)) != actor_id:
		push_error("通用演员阻挡信号没有对应的移动效果。")
		return
	var kind := String(motion.get("kind", "story"))
	if kind == "story":
		push_error("剧情演员移动被公共移动策略阻挡：%d" % effect_id)
		return
	_motions.erase(effect_id)
	if kind == "manual":
		_manual_motion_id = -1
		_manual_motion_blocked = true
		_stop_actor_locomotion(actor_id)
	elif kind == "npc_idle":
		_finish_npc_idle_motion(actor_id, effect_id)


func _on_story_actor_visibility_changed(_effect_id: int, actor_id: int, visible: bool) -> void:
	if not _actors.set_actor_visible(actor_id, visible):
		push_error("剧情可见性轨道引用了不存在的演员：%d" % actor_id)


func _on_story_fade_changed(_effect_id: int, color: int, alpha: float) -> void:
	_set_fade_state(color, alpha)


func _on_story_screen_covered(_effect_id: int, color: int) -> void:
	_set_fade_state(color, 1.0)
	# Blackout-dependent actor hiding belongs to the actual covered frame, not completion.
	if color == BLACK_RGB:
		_mark_event_screen_black()


func _on_story_cover_changed(_effect_id: int, color: int, enabled: bool) -> void:
	_set_cover_state(color, enabled)


func _on_story_shake_changed(_effect_id: int, offset: Vector2) -> void:
	_shake = offset
	_position_camera()


func _set_cover_state(color: int, enabled: bool) -> void:
	_cover.color = Color(float((color >> 16) & 255) / 255.0,
		float((color >> 8) & 255) / 255.0, float(color & 255) / 255.0, 1.0)
	_cover.visible = enabled
	if enabled:
		_mark_event_screen_black()


func _set_fade_state(color: int, alpha: float) -> void:
	var opacity := clampf(alpha, 0.0, 1.0)
	_fade.color = Color(float((color >> 16) & 255) / 255.0,
		float((color >> 8) & 255) / 255.0, float(color & 255) / 255.0, opacity)
	_fade.visible = opacity > 0.0
	if color == BLACK_RGB and opacity >= OPAQUE_ALPHA:
		_mark_event_screen_black()


func _on_story_segment_finished(effect_id: int) -> void:
	if not story.complete_scene_segment(effect_id):
		push_error("剧情时间轴结束信号没有对应的挂起事件。")
		return
	if not _drain_effects():
		return
	_story_performance_host.release_completed_cover(effect_id)
	_refresh()


func confirm_dialogue() -> bool:
	if story == null or dialogue.is_empty() or menu_open or book_open or save_open or service_open() or \
			world_map_view != null or not focused:
		return false
	if not _chat_view.is_text_page_complete():
		_chat_view.reveal_text_page()
		return true
	if _chat_view.advance_text_page():
		return true
	if dialogue_index + 1 >= dialogue.records.size():
		var ordinary: bool = dialogue.get("ordinary", false)
		var id := int(dialogue.get("id", -1))
		var npc_id := int(dialogue.get("npc_id", -1))
		if not ordinary and not story.complete_effect(id):
			push_error("对话结束后未能完成剧情等待。")
			return false
		dialogue = {}
		dialogue_index = 0
		if ordinary:
			_dispatch_npc_service(npc_id)
		else:
			if not _drain_effects():
				return false
		_refresh()
		return true
	dialogue_index += 1
	_refresh()
	return true


## 待定传送在换图时清空，但落地动作仍须播完才能恢复野外输入。
func _warp_input_locked() -> bool:
	return not _pending_warp.is_empty() or (story != null and \
		int(_actor(0).get("action", FieldAction.Hero.IDLE)) == FieldAction.Hero.ARRIVE)


func _field_touch_style(allow_service: bool = false) -> int:
	if story == null or menu_open or book_open or save_open or battle_view != null or \
			(service_open() and not allow_service) or \
			world_map_view != null or _warp_input_locked() or \
			not _encounter.is_empty() or \
			not dialogue.is_empty() or not narration.is_empty() or not mastery.is_empty() or \
			_mastery_item_active or story.running or not story._pending.is_empty() or \
			story.presentation_active():
		return 0
	# 服务页（商店/任务等）的窗口操作是原版窗口态：十字 + OK + CLR，没有野外那套 MENU/SAVE
	# 页按钮。OK 确认、CLR 关闭，和 `Menu_win_Box_DrawKeyInfo` 的窗口态一致。
	if allow_service and service_open():
		if _service_direction_pad_enabled:
			return TouchView.Style.PAD_KEYS
		return TouchView.Mask.OK | TouchView.Mask.BACK
	return TouchView.field_style(int(story.map.info.map_group))


## 服务页的触控：面板按键由控件自己的 `gui_input` 报上来，这里只做「键码 → 语义键」。
## 页内的真实 Button（格子、页签、地图／接受键）自己吃点击，不走这里。
func _service_key_name(key: int) -> String:
	if key == TouchCode.Key.OK:
		return "Enter"
	if key == TouchCode.Key.BACK:
		return "Escape"
	if not TouchView.DIRECTIONS.has(key):
		return ""
	var direction: Vector2i = TouchView.DIRECTIONS[key]
	if direction.x < 0:
		return "ArrowLeft"
	if direction.x > 0:
		return "ArrowRight"
	if direction.y < 0:
		return "ArrowUp"
	return "ArrowDown"


## 面板按下：服务页把键交给页面的 `handle_key`，野外则走原有的按键分派（走路／开菜单等）。
func _on_touch_key_pressed(key: int) -> void:
	if not focused or BusyOverlay.is_active():
		return
	_touch_key = key
	if service_open():
		var action := _service_key_name(key)
		if action.is_empty():
			return
		var page: Control = _service_page_view(service_page)
		if page != null:
			page.call("handle_key", action)
		_touch_view.present(_field_touch_style(true), key)
		_refresh()
		return
	_touch_view.present(_field_touch_style(), key)
	_press_field_key(key)
	_refresh()


## 面板抬起：结束按住的方向（走路）。换向时面板会先报新键再报旧键（见 `touch_controls._hold`），
## 所以这里不能无条件把 `_touch_key` 清 0，否则刚按下的新方向就丢了。
func _on_touch_key_released(key: int) -> void:
	if TouchView.DIRECTIONS.has(key):
		_release_walk_direction(TouchView.DIRECTIONS[key])
	if _touch_key == key:
		_touch_key = 0
	_touch_view.present(_field_touch_style(true), 0)
	_refresh()


## 对话窗的贴图按钮被点到：OK 推进对话，退出键取消。
func _on_chat_key_touched(key: int) -> void:
	if dialogue.is_empty():
		return
	_touch_key = key
	_chat_view.set_touch_key(key)
	if key == TouchCode.Key.OK:
		confirm_dialogue()
	elif key == ChatView.TouchKey.EXIT:
		cancel_dialogue()
	_refresh()


## 字幕整屏被点到：推进一行（放完就结束整条指令）。
func _on_narration_tapped() -> void:
	if narration.is_empty():
		return
	_narration_view.finish()
	_advance_narration()
	_refresh()


## 野外服务页（原生 `FIELD_STATE` 4..16 的那批页面：飞艇两页／公会／商店／任务／旅店，以及
## `GAME_STATE_MONSTER_*` 三页）任一在用时为 true。页面本身、视图与按键都登记在 `SERVICE_PAGES`，
## 新增一页只加一行，不再往二十多处守卫链里逐条加布尔。
func service_open() -> bool:
	return service_page != ServicePage.NONE


## 服务页当前持有的视图：按 `SERVICE_PAGES` 登记的 `views` 顺序取第一个存在的。
## 顺序即优先级——原生换页后只有新页的 `run_callback_address` 在跑，所以子页排在父页前面。
func _service_page_view(page: ServicePage) -> Control:
	for member: String in SERVICE_PAGES[page].views:
		var view: Control = get(member)
		if view != null:
			return view
	return null


## 关掉当前服务页：走 `SERVICE_PAGES` 里登记的关页方法（原生 `SetNext` 里的
## `destroy_callback_address`）。没有服务页在用时什么也不做。
func close_service_page() -> void:
	if service_page == ServicePage.NONE:
		return
	call(str(SERVICE_PAGES[service_page].close))


## 「整份野外推进是否停住」的唯一判据：服务页／菜单／存档页／边界文本／遇敌转场任一在用就停住
## （`FieldCanvas_mRun` 只跑当前页的 `run_callback_address`，弹出框
## `Field_Box_mRun` 返回 1 时连那一页也不跑）。
func _field_paused() -> bool:
	return not focused or menu_open or book_open or save_open or WindowTransitionScript.any_open() or \
		not _encounter.is_empty()


func _motions_paused() -> bool:
	if story == null:
		return true
	return story.paused or story.objects_paused() or _field_paused() or \
		not narration.is_empty() or _mastery_item_active or not mastery.is_empty()


## 服务页关窗后把野外推进交回地图（原生关窗计数到 −4 → `SetNext(FIELD_STATE_BASIC)`）。
func _restore_field_pause() -> void:
	if story != null:
		story.paused = _field_paused()


func _press_field_key(key: int) -> void:
	if _warp_input_locked():
		return
	if TouchView.DIRECTIONS.has(key):
		_begin_walk(TouchView.DIRECTIONS[key])
		return
	match key:
		TouchCode.Key.OK:
			# 原生 `Field_Basic_mKeyPressed`：先看对话目标，再 `Object_objHIT` 找面前的可交互物件。
			if not interact_npc():
				interact_map_object()
		TouchCode.Key.BACK:
			_open_menu()
		TouchCode.Key.HELP:
			_open_save()
		FieldKey.MAP:
			_open_world_map()
		FieldKey.BOOK:
			_open_book()
		FieldKey.NETWORK:
			_open_warp_confirm()


func _begin_walk(direction: Vector2i) -> void:
	# A fresh digital direction must override the last analog vector.
	_walk_stick.clear()
	_start_manual_walk(direction)


## 开始／继续按住一个方向：压栈后以栈顶为准（多键同时按不会互相抢方向）。
func _start_manual_walk(direction: Vector2i) -> void:
	if _field_touch_style() == 0 or not _pending_warp.is_empty() or \
			absi(direction.x) + absi(direction.y) != 1:
		return
	var now := Time.get_ticks_msec()
	_running = _running or (_last_walk_direction == direction and
		_last_walk_time >= 0 and now - _last_walk_time <= DASH_WINDOW_MS)
	_last_walk_direction = direction
	_last_walk_time = now
	_push_walk_direction(direction)


func _push_walk_direction(direction: Vector2i) -> void:
	# 同一个方向再按一次（触控重复报同一键）只把它提到栈顶，不重复入栈。
	_walk_stack.erase(direction)
	_walk_stack.push_back(direction)
	_apply_walk_top()


## 松开一个方向：从栈里移除；栈空就停，栈非空则回到底下那个按着的方向。
## 触控换向不会把栈清空（面板先报新方向再报旧方向，见 `touch_controls._hold`），所以跑着换向
## 不会掉回走；真正抬手才会走到「栈空 → `_running` 归 false」。
func _release_walk_direction(direction: Vector2i) -> void:
	if not _walk_stack.has(direction):
		return
	_walk_stack.erase(direction)
	if _walk_stack.is_empty():
		_running = false
	_apply_walk_top()


func _manual_running() -> bool:
	if _walk_stick.direction != Vector2.ZERO:
		return _walk_stick.strength >= STICK_RUN_THRESHOLD or \
			is_equal_approx(_walk_stick.strength, STICK_RUN_THRESHOLD)
	return _running


## 把栈顶同步成当前的移动方向、朝向与走跑动作；栈空时回待机。
func _apply_walk_top() -> void:
	var hero := _actor(0)
	if hero.is_empty():
		return
	if _walk_stack.is_empty() and _walk_stick.direction == Vector2.ZERO:
		_walk_direction = Vector2i.ZERO
		_running = false
		_manual_motion_blocked = false
		_stop_manual_motion()
		return
	if _walk_stick.direction != Vector2.ZERO:
		var direction := _walk_stick.direction
		if absf(direction.x) >= absf(direction.y):
			_walk_direction = Vector2i(int(signf(direction.x)), 0)
		else:
			_walk_direction = Vector2i(0, int(signf(direction.y)))
	else:
		_walk_direction = _walk_stack.back()
	_manual_motion_blocked = false
	_ensure_manual_motion()


func _ensure_manual_motion() -> void:
	if _walk_direction == Vector2i.ZERO or _hero_motion_id >= 0 or \
			_manual_motion_blocked or _motions_paused() or not dialogue.is_empty():
		return
	# Analog magnitude still selects walk/run; movement shares the four-way direction used by keys.
	var direction := Vector2(_walk_direction)
	var speed := WALK_SPEED * TILE
	var action := FieldAction.Hero.WALK
	if _manual_running():
		speed = RUN_SPEED * TILE
		action = FieldAction.Hero.RUN
	if _manual_motion_id != -1:
		var active: Dictionary = _motions.get(_manual_motion_id, {})
		var active_direction: Vector2 = active.get("direction", Vector2.ZERO)
		var active_speed: float = active.get("speed_pixels_per_second", 0.0)
		if active_direction.is_equal_approx(direction) and is_equal_approx(active_speed, speed):
			return
		if not _actors.update_continuous_motion(0, _manual_motion_id, direction, speed, action):
			push_error("主角的公共移动无法更新。")
			return
		active["direction"] = direction
		active["speed_pixels_per_second"] = speed
		return
	var hero := _actor(0)
	if hero.is_empty():
		return
	var motion_id := _next_runtime_motion_id
	_next_runtime_motion_id -= 1
	var start := Vector2(float(hero.x) * TILE + TILE / 2.0,
		float(hero.y) * TILE + TILE / 2.0)
	_motions[motion_id] = {"actor": hero, "kind": "manual",
		"direction": direction, "speed_pixels_per_second": speed}
	_manual_motion_id = motion_id
	if not _actors.start_continuous_motion(0, motion_id, start, direction,
			speed, action):
		_motions.erase(motion_id)
		_manual_motion_id = -1
		push_error("主角的公共移动无法启动。")
		return
	_sync_actors()


func _stop_manual_motion() -> void:
	if _manual_motion_id != -1:
		_cancel_field_motion(_manual_motion_id)
	_manual_motion_blocked = false
	_stop_actor_locomotion(0)


func _stop_actor_locomotion(actor_id: int) -> void:
	var actor := _actor(actor_id)
	if actor.is_empty():
		return
	if int(actor.action) not in [FieldAction.Hero.WALK, FieldAction.Hero.RUN, 5]:
		return
	actor.action = FieldAction.Hero.IDLE
	_sync_actors()


## 原生 `Object_objNEAR(3, -1, -1, x, y, direction_code, 900)`：只找 kind 3（NPC），按
## `direction_code` 的半平面筛选（上：候选 y ≤ 主角 y；下：≥；左：x ≤；右：≥），
## 距离平方 < 900（30 px）取最近。`Field_Basic_mRun:24` 每帧调它。
func _facing_npc(hero: Dictionary, facing: int) -> Dictionary:
	var picked: Dictionary = {}
	var best := 900.0
	var nearby: Variant = _actors.nearby_actor_ids(0)
	for actor: Dictionary in story.progress.actors:
		if int(actor.id) == 0 or int(actor.id) >= 1000:
			continue
		if nearby != null and not nearby.has(int(actor.id)):
			continue
		var dx := (float(actor.x) - float(hero.x)) * TILE
		var dy := (float(actor.y) - float(hero.y)) * TILE
		if (facing == FieldAction.Facing.UP and dy > 0.0) or \
				(facing == FieldAction.Facing.DOWN and dy < 0.0) or \
				(facing == FieldAction.Facing.LEFT and dx > 0.0) or \
				(facing == FieldAction.Facing.RIGHT and dx < 0.0):
			continue
		var distance := dx * dx + dy * dy
		if distance >= best:
			continue
		picked = actor
		best = distance
	return picked


## 原生 `Object_objLOOK(hero, npc)` → `Object_objLookAt`：先调非主轴、再调主轴，
## 所以 `direction_code` 是主轴、`direction_flags` 保留另一轴。
func _look_at(hero: Dictionary, target: Dictionary) -> void:
	_face_pixel(hero, _point(target))
	_sync_actors()


## 原版交互只打开对话；特殊动作按原有末帧规则持续，不套用普通游走 NPC 的转向与待机。
func _prepare_npc_interaction(actor: Dictionary, hero: Dictionary) -> void:
	if int(actor.action) >= FieldAction.NPC_SCRIPTED_ACTION_BASE:
		return
	var state: Dictionary = _npc_idle.get(int(actor.id), {})
	if state.has("motion_id"):
		_cancel_field_motion(int(state.motion_id))
	actor.action = FieldActorState.Action.IDLE
	actor.erase("animationEndMode")
	_look_at(actor, hero)


## 朝向一个**像素**点：`Object_objLookAt`／`Object_objARRIVE` 的同一套主轴规则。
func _face_pixel(actor: Dictionary, pixel: Vector2) -> void:
	var center := Vector2(float(actor.x), float(actor.y)) * TILE + Vector2(8, 8)
	var dx := pixel.x - center.x
	var dy := pixel.y - center.y
	var horizontal := FieldAction.Facing.RIGHT
	if dx < 0.0:
		horizontal = FieldAction.Facing.LEFT
	var vertical := FieldAction.Facing.DOWN
	if dy < 0.0:
		vertical = FieldAction.Facing.UP
	var facings: Array[int] = []
	if absf(dx) < absf(dy):
		if dx != 0.0:
			facings.append(horizontal)
		if dy != 0.0:
			facings.append(vertical)
	else:
		if dy != 0.0:
			facings.append(vertical)
		if dx != 0.0:
			facings.append(horizontal)
	var flags := int(actor.get("direction", 0))
	var code := int(actor.get("lastDirection", FieldAction.Facing.DOWN))
	for facing: int in facings:
		var pair: Array[int] = FieldActorState.with_facing(flags, facing)
		flags = pair[0]
		code = pair[1]
	actor["direction"] = flags
	actor["lastDirection"] = code


## NPC 的出生点（原生 `&y+3/+4` 的 home）：地图 NPC 取 MIF 记录，事件 NPC 取 `extraNpcs`。
## 换图时清空；之后第一次见到的坐标就是它的 home。
func _sync_npc_home() -> void:
	var map_id := int(story.map.get("id", -1))
	if map_id == _npc_home_map:
		return
	_npc_home_map = map_id
	_npc_home.clear()
	_npc_idle.clear()
	if not story.map.get("info") is Dictionary:
		return
	for npc: Dictionary in story.map.info.get("npcs", []):
		_npc_home[int(npc.resource_id)] = Vector2(float(npc.tile_x), float(npc.tile_y))
	for row: Array in story.progress.extraNpcs:
		if row[0] == map_id:
			_npc_home[int(row[3])] = Vector2(float(row[1]), float(row[2]))


## NPC 记录第 20 字节（`NpcDefinition.idle_movement_gate`，`Field_Npc_procNext` 的
## `out_bytes[36]`）：0 表示不随机游走，只会在主角靠近时转身。
func _npc_movement_gate(npc_id: int) -> int:
	var binding: Dictionary = _npc_binding(npc_id)
	return int(binding.get("idle_movement_gate", 0))


## `Field_Npc_procNext`：无事件时，主角在 30 px 内就先 `Object_objLOOK` 转向主角；否则
## 50% 概率 `Field_procNext(npc, 40)` → 在 home ±40 px 内随机 `Object_objARRIVE(..., 5)`
## 走一段。每段结束回待机，等下一次判定。
func _advance_npc_idle(delta: float) -> void:
	if story == null or not focused or story.running or story.objects_paused() or \
			int(story.progress.cursor) != 0 or not story._pending.is_empty() or \
			not story._motions.is_empty() or _has_story_field_motion() or \
			menu_open or book_open or save_open or service_open() or \
			world_map_view != null or battle_view != null or \
			not _encounter.is_empty() or not narration.is_empty() or not mastery.is_empty():
		return
	_sync_npc_home()
	var talking := -1
	if dialogue.get("ordinary", false):
		talking = int(dialogue.get("npc_id", -1))
	var hero := _actor(0)
	var dimensions := Vector2(_map_view.map_size_tiles) * TILE
	for actor: Dictionary in story.progress.actors:
		var id := int(actor.id)
		if id == 0 or id >= 1000 or id == talking or bool(actor.get("party_follower", false)):
			continue
		if not _npc_home.has(id):
			_npc_home[id] = Vector2(float(actor.x), float(actor.y))
		var state: Dictionary = _npc_idle.get(id, {"wait": 0.3 + randf() * 0.9, "target": null})
		if state.get("target") is Vector2:
			if not state.has("motion_id"):
				_start_npc_idle_motion(actor, state)
			_npc_idle[id] = state
			continue
		if int(actor.action) not in [FieldAction.Hero.IDLE, FieldAction.Hero.WALK,
				FieldAction.Hero.RUN, 5, FieldAction.Hero.SCRIPT_WALK]:
			continue
		if int(actor.action) != FieldAction.Hero.IDLE:
			# 上一段剧情走位结束后可能停在 5／6；待机逻辑接手时先回 0。
			actor.action = FieldAction.Hero.IDLE
			_sync_actors()
		state["wait"] = float(state["wait"]) - delta
		if float(state["wait"]) > 0.0:
			_npc_idle[id] = state
			continue
		if not hero.is_empty():
			var dx := (float(actor.x) - float(hero.x)) * TILE
			var dy := (float(actor.y) - float(hero.y)) * TILE
			if dx * dx + dy * dy <= 899.0:
				_look_at(actor, hero)
				state["wait"] = 0.4 + randf() * 0.4
				_npc_idle[id] = state
				continue
		if _npc_movement_gate(id) != 0 and randf() > 0.5:
			var home: Vector2 = _npc_home.get(id, Vector2(float(actor.x), float(actor.y)))
			var chosen: Variant = _choose_npc_wander(home, dimensions)
			if chosen is Vector2:
				state["target"] = chosen
				_start_npc_idle_motion(actor, state)
				_sync_actors()
			else:
				state["wait"] = 0.5 + randf() * 0.5
		else:
			state["wait"] = 0.5 + randf() * 0.5
		_npc_idle[id] = state


func _start_npc_idle_motion(actor: Dictionary, state: Dictionary) -> void:
	var actor_id := int(actor.id)
	var target: Vector2 = state.get("target", Vector2.ZERO)
	var motion_id := _next_runtime_motion_id
	_next_runtime_motion_id -= 1
	var start := Vector2(float(actor.x) * TILE + TILE / 2.0,
		float(actor.y) * TILE + TILE / 2.0)
	state["motion_id"] = motion_id
	_npc_idle[actor_id] = state
	_motions[motion_id] = {"actor": actor, "kind": "npc_idle", "destination": target}
	if _actors.start_motion(actor_id, motion_id, start, target, NPC_IDLE_SPEED,
			5):
		return
	_motions.erase(motion_id)
	state.erase("motion_id")
	state["target"] = null
	state["wait"] = 0.5 + randf() * 0.5
	push_error("闲置 NPC 的公共移动无法启动。")


func _has_story_field_motion() -> bool:
	for motion: Dictionary in _motions.values():
		if String(motion.get("kind", "story")) == "story":
			return true
	return false


func _choose_npc_wander(home: Vector2, dimensions: Vector2) -> Variant:
	for attempt in range(8):
		var px := clampf(home.x * TILE + 8.0 +
			randf_range(-NPC_WANDER_RADIUS, NPC_WANDER_RADIUS), 8.0, maxf(8.0, dimensions.x - 8.0))
		var py := clampf(home.y * TILE + 8.0 +
			randf_range(-NPC_WANDER_RADIUS, NPC_WANDER_RADIUS), 8.0, maxf(8.0, dimensions.y - 8.0))
		var point := Vector2(px, py)
		if not story.tile_blocked(floori(px / TILE), floori(py / TILE)):
			return point
	return null


## 原生 Object_objDIRECT：新方向写入 direction_code，复合 direction_flags 保留
## 上一次的垂直／水平位（横向保留 0x30 并以 32 兜底，纵向保留 0x03 并以 1 兜底）。
func _face(direction: Vector2i) -> void:
	var hero := _actor(0)
	if hero.is_empty():
		return
	hero.lastDirection = FieldAction.Facing.DOWN
	if direction.x < 0:
		hero.lastDirection = FieldAction.Facing.LEFT
	elif direction.x > 0:
		hero.lastDirection = FieldAction.Facing.RIGHT
	elif direction.y < 0:
		hero.lastDirection = FieldAction.Facing.UP
	var mask := 3
	var default_direction := FieldAction.Facing.LEFT
	if direction.x != 0:
		mask = FieldAction.VERTICAL_MASK
		default_direction = FieldAction.Facing.DOWN
	var retained := int(hero.direction) & mask
	if retained == 0:
		retained = default_direction
	hero.direction = retained | int(hero.lastDirection)


func _clear_walk_input() -> void:
	_walk_stack.clear()
	_walk_stick.clear()
	_walk_direction = Vector2i.ZERO
	_running = false
	_last_walk_direction = Vector2i.ZERO
	_last_walk_time = -1
	_stop_manual_motion()


## 摇杆只控制野外移动，不转换成菜单按键；抬回死区恢复仍按住的方向键。
func handle_stick(event: InputEventJoypadMotion) -> bool:
	if not focused or _field_touch_style() == 0:
		return false
	var previous := _walk_stick.direction
	var was_running := _manual_running()
	if not _walk_stick.update(event):
		return false
	if previous != _walk_stick.direction or was_running != _manual_running():
		_apply_walk_top()
	return true


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if not connected and _walk_stick.device == device:
		_walk_stick.clear()
		_apply_walk_top()


## 设备无关的按键入口：键盘／手柄先经 InputMap 折成键码（`GameKeys`），再走与触控完全相同的一支。
func handle_key(event: InputEvent) -> bool:
	var key := GameKeys.keycode_of(event, UiWindows.footer_available(WindowTransitionScript.FooterSlot.MIDDLE))
	if key == 0:
		return false
	if DIRECTION_KEYS.has(key):
		if GameKeys.is_released(event):
			_release_walk_direction(DIRECTION_KEYS[key])
		elif GameKeys.is_pressed(event):
			if _field_touch_style() != 0 and focused:
				_begin_walk(DIRECTION_KEYS[key])
			else:
				press(key)
		return true
	if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE, KEY_BACKSPACE]:
		if GameKeys.is_pressed(event):
			press(key)
		return true
	# 同一物理键在战斗中对应 AUTO，在野外对应图鉴。
	if key == KEY_B:
		if GameKeys.is_pressed(event) and focused:
			if battle_view != null:
				battle_view.press("Book")
			elif _field_touch_style() != 0:
				show_book({})
		return true
	if key in [KEY_A, KEY_M, KEY_S, KEY_W, KEY_I, KEY_C]:
		if not GameKeys.is_pressed(event) or not focused:
			return true
		if battle_view != null:
			if key in [KEY_A, KEY_M, KEY_S, KEY_I, KEY_C]:
				battle_view.press({KEY_A: "Book", KEY_M: "Info", KEY_I: "Info",
					KEY_S: "Capture", KEY_C: "Capture"}[key])
		elif _field_touch_style() != 0:
			# 野外左右肩键与战斗／市场对应的左右功能相反，键盘快捷键不变。
			if event is InputEventJoypadButton and key == KEY_M:
				key = KEY_S
			elif event is InputEventJoypadButton and key == KEY_S:
				key = KEY_M
			match key:
				KEY_M: _press_field_key(FieldKey.MAP)
				KEY_S: _press_field_key(TouchCode.Key.HELP)
				KEY_W: _press_field_key(FieldKey.NETWORK)
		return true
	return false


func cancel_dialogue() -> bool:
	if story == null or dialogue.is_empty() or menu_open or book_open or save_open or service_open() or \
			not focused:
		return false
	var ordinary: bool = dialogue.get("ordinary", false)
	var id := int(dialogue.get("id", -1))
	var npc_id := int(dialogue.get("npc_id", -1))
	if not ordinary and not story.complete_effect(id):
		push_error("原生对话退出未能完成对应剧情门；未推进后续记录。")
		return false
	dialogue = {}
	dialogue_index = 0
	if ordinary:
		_dispatch_npc_service(npc_id)
	else:
		if not _drain_effects():
			return false
	_refresh()
	return true


func interact_npc() -> bool:
	if story == null or menu_open or book_open or save_open or service_open() or world_map_view != null or \
			not focused or _warp_input_locked() or \
			battle_view != null or \
			not dialogue.is_empty() or \
			not narration.is_empty() or not mastery.is_empty() or \
			story.running or not story._pending.is_empty() or story.presentation_active():
		return false
	var hero := _actor(0)
	if hero.is_empty():
		push_error("传送时主角不存在。")
		return false
	var facing_npc := _facing_npc(hero, int(hero.get("lastDirection",
		int(hero.get("direction", FieldAction.Facing.DOWN)))))
	if facing_npc.is_empty():
		note = ""
		_refresh()
		return false
	_look_at(hero, facing_npc)
	for actor: Dictionary in story.progress.actors:
		if int(actor.id) != int(facing_npc.id):
			continue
		_prepare_npc_interaction(actor, hero)
		if int(story.map.id) == AIRSHIP_MAP_ID and int(actor.id) == DEBUG_NPC_ID:
			return _open_debug_menu()
		# 原生 `Field_Basic_mRun` 每帧用 `Object_objNEAR(3, -1, -1, hero.x, hero.y, direction_code, 900)`
		# 选出「面前最近的 NPC」：朝向上的半平面 + 30 px 半径；`Field_Basic_mKeyPressed` 的 -5
		# 只对这一个成立，并先 `Object_objLOOK(hero, npc)` 把主角转向 NPC。
		# 原生 Evt_stdKEY：事件首记录是触发器 4 且定义号匹配时，
		# 确定键先满足剧情门，不再只播 NPC 的 CHT 组 0。
		if story.trigger_interaction(int(actor.id)):
			if not _drain_effects():
				return true
			_refresh()
			return true
		var bound := false
		for binding: Dictionary in story.map.info.get("npc_bindings", []):
			if int(binding.record_index) == int(actor.id):
				bound = true
				break
		if not bound:
			push_error("NPC %d 没有 NPC 绑定记录；未猜测对话编号。" % int(actor.id))
			_refresh()
			return false
		var npc_id := int(actor.id)
		var source := _npc_dialogue_source(npc_id)
		if source.is_empty():
			push_error("NPC %d 的地图节点没有声明 npc_dialogue；未猜测对话编号。" % npc_id)
			_refresh()
			return false
		# `Field_Basic_Chat:13-42`：`Qst_icoGET(npc_id)` 是 2／3／4 时**不读 NPC CHT**，
		# 改读 `qst/qst%04d.cht`（任务号来自 `Qst_stdQuest`），组号 0／1／2 对应
			# 可接／进行中／目标达成；读不到才回退到 NPC CHT 组 0。
		var group := 0
		var doc: Variant = null
		var icon := _quest_icon_code(npc_id, story.event_step())
		if icon in [2, 3, 4]:
			var quest_dialogue := _quest_dialogue(npc_id, icon)
			if not quest_dialogue.is_empty():
				doc = quest_dialogue.doc
				source = quest_dialogue.source
				group = quest_dialogue.group
		if doc == null:
			# 原版默认 NPC 对白可以不存在；加载不到时交互直接结束，不伪造对白或改动姿态。
			if source == "npc/npc%04d.cht" % npc_id and not _assets.has_text(source):
				_refresh()
				return true
			doc = _dialogue_doc(source)
			group = 0
		var records: Array = _dialogue_records(doc, group)
		if records.is_empty():
			push_error("NPC %d 的 CHT 组 %d 缺失或契约不兼容：%s" % [npc_id, group, source])
			_refresh()
			return false
		dialogue = {"ordinary": true, "source": source, "group": group,
			"npc_id": npc_id, "records": records.duplicate(true)}
		dialogue_index = 0
		note = ""
		_refresh()
		return true
	note = ""
	_refresh()
	return false


func _open_debug_menu() -> bool:
	if story == null or _assets == null or service_open():
		return false
	debug_menu_view = DebugMenuScene.instantiate()
	debug_menu_view.z_index = 250
	add_child(debug_menu_view)
	debug_menu_view.closed.connect(_close_debug_menu.call_deferred)
	debug_menu_view.changed.connect(_shop_completed)
	debug_menu_view.direction_pad_enabled_changed.connect(_set_service_direction_pad_enabled)
	service_page = ServicePage.DEBUG
	_clear_walk_input()
	debug_menu_view.present(story, _assets)
	_refresh()
	return true


func _close_debug_menu() -> void:
	if is_instance_valid(debug_menu_view):
		debug_menu_view.queue_free()
	debug_menu_view = null
	_service_direction_pad_enabled = true
	service_page = ServicePage.NONE
	_restore_field_pause()
	_refresh()


func _set_service_direction_pad_enabled(enabled: bool) -> void:
	if _service_direction_pad_enabled == enabled:
		return
	_service_direction_pad_enabled = enabled
	_touch_view.present(_field_touch_style(true), _touch_key)


## 原生 `Evt_chtDESTROY`：对话窗销毁时（确认播完或 CLR 退出都一样）调
## `Evt_chtMENU`，按 NPC 记录第 18 字节（`NpcDefinition.interaction_code`）决定目标页。
## 剧情门（`ordinary == false`）走事件记录，不进这里。
func _dispatch_npc_service(npc_id: int) -> void:
	var binding := _npc_binding(npc_id)
	if binding.is_empty():
		push_error("NPC %d 没有 NPC 绑定记录；无法读取交互码。" % npc_id)
		return
	var code := int(binding.interaction_code)
	# 原生 `Evt_chtMENU` 只有交互码 2／4／5 不问 `Qst_chtMENU`（任务图标状态门）；其余（含 0 与
	# 7 以上的 default 分支）都先问它，返回 1 表示已切到任务页、调用方不再开自己的服务页。
	if code not in SERVICE_QUEST_GATE_EXEMPT and _quest_gate(code, npc_id):
		return
	if not SERVICE_ROUTES.has(code):
		# 原生 default 分支只问 `Qst_chtMENU`（任务门）就返回，不开任何页面。
		return
	var route: Dictionary = SERVICE_ROUTES[code]
	var page: ServicePage = route.page
	var shop_mode := int(route.shop_mode)
	# 原生交互码 1 走到这里说明 `Qst_chtMENU(id, 1)` 没切页（状态 2 的「可接」在交互码 1 上
	# 不切详情，见 `Qst_chtMENU` 的 `a2 == 1` 分支），落点是 `FIELD_STATE_GUILD_LIST`(6)；
	# 公会页要先记住这只见习 NPC。
	var opened := false
	if page == ServicePage.GUILD:
		guild_npc_id = npc_id
		opened = _open_guild_menu(0)
	elif shop_mode != SHOP_MODE_NONE:
		# 交互码 3／6 都进商店列表页，靠 `shop_mode` 区分买卖（见 `SERVICE_ROUTES`）。
		opened = _open_shop(shop_mode)
	elif page == ServicePage.MONSTER_MENU:
		opened = _open_monster_menu()
	elif page == ServicePage.WARP_WORLD:
		opened = _open_warp_world()
	elif page == ServicePage.INN:
		opened = _open_inn()
	# 页面没打开（缺资源／数据、或前置条件不满足）时不能把野外留在 `_freeze_field()` 的冻结里：
	# 原生这一步等价于 `SetNext(FIELD_STATE_BASIC)`，这里补一次解冻＋重绘，否则角色不能动、
	# 底部操作界面也不会画出来。
	if not opened and not service_open():
		_restore_field_pause()
		_refresh()


## 原生交互码 3／6 → `FIELD_STATE_ITEM_LIST`(12)，差别只在 `ItemData.shop_mode_code`
## （3 写 1 = 买、6 写 0 = 卖），同一个列表页按它决定「买卖入口」的两行内容。
func _open_shop(shop_mode: int) -> bool:
	if story == null or service_open() or _assets == null:
		return false
	shop_view = ShopListScene.instantiate()
	shop_view.z_index = 250
	add_child(shop_view)
	shop_view.closed.connect(_close_shop)
	shop_view.completed.connect(_shop_completed)
	shop_view.food_requested.connect(_open_food_shop)
	shop_mode_code = shop_mode
	service_page = ServicePage.SHOP
	_clear_walk_input()
	shop_view.call("present", story, _assets, shop_mode)
	_refresh()
	return true


## 原生 CLR 走 `mRun` 的关窗计数到 −4 才 `SetNext(FIELD_STATE_BASIC)`。
func _close_shop() -> void:
	if food_view != null and is_instance_valid(food_view):
		remove_child(food_view)
		food_view.queue_free()
	food_view = null
	if shop_view != null and is_instance_valid(shop_view):
		remove_child(shop_view)
		shop_view.queue_free()
	shop_view = null
	service_page = ServicePage.NONE
	_restore_field_pause()
	_refresh()


## 原生 `Field_Item_List_mKeyPressed` 的第三行 → `SetNext(FIELD_STATE_ITEM_FOOD)`(15)。
## 原生一帧只有一扇窗口：商店列表页整页收起（连同它的窗口出栈），关掉食物制作后原样恢复。
func _open_food_shop() -> void:
	if story == null or _assets == null or food_view != null:
		return
	if shop_view != null and is_instance_valid(shop_view):
		shop_view.hide()
	food_view = FoodShopScene.instantiate()
	food_view.z_index = 250
	add_child(food_view)
	food_view.closed.connect(_close_food_shop)
	food_view.completed.connect(_shop_completed)
	food_view.call("present", story, _assets)
	_refresh()


## 原生 `Field_Item_Food_mRun`：关窗 −4 → `SetNext(ITEM_LIST, 2)`（光标回第三行）。
## 商店列表页整页恢复：光标放回第三行，窗口重新打开。
func _close_food_shop() -> void:
	if food_view != null and is_instance_valid(food_view):
		remove_child(food_view)
		food_view.queue_free()
	food_view = null
	if shop_view != null and is_instance_valid(shop_view):
		# 商店列表页收起来的整页恢复，光标放回第三行，窗口重新打开。
		shop_view.show()
		shop_view.call("restore_cursor", 2)
		shop_view.window.open_window()
	else:
		_close_shop()
		return
	_refresh()


## 成交过就把 HUD 的金钱重画一遍（`_refresh()` 会带 `_hero_summary`）。
func _shop_completed() -> void:
	if not _drain_effects():
		return
	_refresh()


## `Qst_chtMENU(id, 交互码)`：任务图标状态门（`Qst_icoGET` 的返回码），返回 true 表示
## 已经切到任务页、`Evt_chtMENU` 的调用方不再开自己的服务页。原生三档：
## - 码 4（`Qst_icoGET` 目标达成）→ `Qst_stdQuest` 取在册任务号 → `FieldCanvas_SetNext(FIELD_STATE_QUEST_COMPLETE, 任务号)`；
## - 码 2（可接）且交互码不是 1 → `Qst_stdQuest` 取任务号，`< 0` 返回 0，否则 → `FIELD_STATE_QUEST_DETAIL`(10)；
## - 码 3（进行中）只 `Qst_icoSET` 刷新图标后返回 0，其余码返回 0 让调用方继续。
func _quest_gate(code: int, npc_id: int) -> bool:
	var table := _quest_table_resource()
	if table == null or story == null:
		return false
	var log: QuestLog = story.quest_log()
	if log == null:
		return false
	var context := _quest_context()
	var state := log.status(table, npc_id, context, story.progress)
	if state == QuestMark.Code.GOAL_REACHED:
		var active := log.active_for(npc_id)
		if active >= 0:
			return _open_quest_complete(active)
		return false
	if state == QuestMark.Code.ACCEPTABLE and code != InteractionCode.GUILD:
		var offered: Array[int] = log.available(table, npc_id, context)
		if not offered.is_empty():
			return _open_quest_detail(offered[0], QuestLog.CONTEXT_NPC)
	return false


## `Qst_stdQuest` 的两个上下文量：`guild_code_bits` 与
## `current_event_resource_id % 1000`。公会码唯一读点是 `Story.guild_code()`（缺键取原生初值 99），
## 与状态页 RANK、公会任务判定读同一个值。
func _quest_context() -> Dictionary:
	return {"guild_code": Story.guild_code(story.progress),
		"event_id": int(story.progress["eventId"])}


func _quest_table_resource() -> QuestTable:
	if _quests == null:
		if _assets == null or not _assets.has_method("load_quest_table"):
			push_error("资源目录未提供任务表加载能力；无法判定任务状态。")
			return null
		var table: Variant = _assets.call("load_quest_table")
		if not table is QuestTable:
			if table != null:
				push_error("资源目录返回了无效任务表；无法判定任务状态。")
			return null
		_quests = table
	return _quests


## 原生 `Field_Quest_Detail_init`（场景 `SetNext(8)` 或 `SetNext(10)`，同一张详情页）。
## `context` = `Qst_chtINIT(context, quest_id)` 写进 `QstData.context_parameter_bits` 的值，
## 它同时决定标题（513 公会任务／514 支线任务）与写哪个槽区间。
func _open_quest_detail(quest_id: int, context: int) -> bool:
	var table := _quest_table_resource()
	if table == null or story == null or service_open() or _assets == null:
		return false
	quest_view = QuestDetailScene.instantiate()
	_quest_container = quest_view
	quest_view.z_index = 250
	add_child(quest_view)
	quest_view.closed.connect(_close_quest)
	quest_view.accepted.connect(_quest_accepted)
	service_page = ServicePage.QUEST
	_clear_walk_input()
	var shown: bool = quest_view.call("present", _assets, table, story.quest_log(), quest_id, context,
		{}, story.progress)
	if not shown:
		_close_quest()
		return false
	_refresh()
	return true


## 原生状态 11：整页复用 `Battle_Win_*`（228×240），`Field_Quest_Complete_SetResult` 算奖。
func _open_quest_complete(quest_id: int) -> bool:
	var table := _quest_table_resource()
	if table == null or story == null or service_open() or _assets == null:
		return false
	_quest_container = QuestCompleteScene.instantiate()
	_quest_container.z_index = 250
	add_child(_quest_container)
	quest_view = _quest_container.view
	quest_view.rewarded.connect(_quest_rewarded)
	quest_view.finished.connect(_close_quest)
	service_page = ServicePage.QUEST
	_clear_walk_input()
	var shown: bool = quest_view.call("present_quest", _assets, table, story.quest_log(),
		quest_id, story.progress)
	if not shown:
		_close_quest()
		return false
	_refresh()
	return true


func _quest_accepted(quest_id: int, _slot: int) -> void:
	# 原生 `Qst_stdSET@0x93B34:27-43` 先推「(接受)」，再由 `Qst_chtKeyPress@0x943A0:72-80`
	# 按任务自己的 goal 现场清点一次（已有数量以 `[N/M]` 提示出来）。
	_present_quest_set(quest_id)
	if story != null:
		story.refresh_quest_goal(quest_id)
		if not _drain_effects():
			return
	_close_quest()


## 任务／事件提示记录的第一页（标题）：原生 `JC_fxtPAGE(resource, 0)`，页分隔是制表符
## （`JC_fntCHANGE(resource, 9, 10)` 把它换成换行，见 `Qst_stdSET@0x93B34:34`）。
func _quest_title(quest_id: int, source := QuestSet.QUEST_SOURCE) -> String:
	if _assets == null:
		return ""
	var payload: String = _assets.text_message(source, quest_id)
	if payload.contains("\t"):
		return payload.split("\t")[0].strip_edges()
	return payload.strip_edges()


## 入账：金钱／经验／属性进度由 `QuestReward.apply()` 写，道具走 `Story` 的背包规则。
func _quest_rewarded(quest_id: int, model: RefCounted) -> void:
	if story == null or model == null:
		return
	var report: Dictionary = story.grant_quest_reward(model)
	if not report.get("full", []).is_empty():
		push_error("任务奖励道具 %s 背包已满，未能入包。" % str(report.full))
	# 原生先推奖励入手提示，再推任务完成提示；奖励入口已即时推送。
	if not _drain_effects():
		return
	_present_quest_set(quest_id, QuestSet.QUEST_SOURCE, Msg.Id.QUEST_DONE)
	_refresh()


func _close_quest() -> void:
	if _quest_container != null and is_instance_valid(_quest_container):
		remove_child(_quest_container)
		_quest_container.queue_free()
	_quest_container = null
	quest_view = null
	service_page = ServicePage.NONE
	_restore_field_pause()
	_refresh()


## 原生交互码 5 → `FIELD_STATE_INN`(16)：`Field_Inn_mPaint` 画的是
## `Menu_win_Box2_DrawSelect(160, null, fxt 90, …)` 的两选一确认（160×70 @ (120,85)）。
func _open_inn() -> bool:
	if story == null or service_open() or _assets == null:
		return false
	inn_view = InnScene.instantiate()
	inn_view.z_index = 250
	add_child(inn_view)
	inn_view.closed.connect(_close_inn)
	service_page = ServicePage.INN
	_clear_walk_input()
	inn_view.call("present", _assets, story)
	_refresh()
	return true


## 原生 `Field_Inn_mRun` 的关窗计数到 −4 才 `SetNext(FIELD_STATE_BASIC)`。
func _close_inn() -> void:
	if inn_view != null and is_instance_valid(inn_view):
		remove_child(inn_view)
		inn_view.queue_free()
	inn_view = null
	service_page = ServicePage.NONE
	_restore_field_pause()
	_refresh()


## 野生触控键 48 → 原生 `Field_Basic_mKeyPressed` 的 key==48 分支 → `FIELD_STATE_WARP1`(4)。
## 只有 `(1 << map_group) & 0x2B` 的分组开页；`& 0x14` 的分组提示「暂时不可传送」，其余静默返回。
func _open_warp_confirm() -> bool:
	if story == null or warp_confirm_view != null or _assets == null or \
			not _pending_warp.is_empty() or menu_open or book_open or save_open or \
			service_open() or battle_view != null or world_map_view != null or \
			not _encounter.is_empty() or not dialogue.is_empty() or not focused:
		return false
	# 原生 `Field_Basic_mKeyPressed:88-103` 的 key 48 只按 game mode 与 `map_file_number` 分组判定，
	# 没有剧情门；37「暂时不可传送」只属于分组 `& 0x14` 那一支。
	var group := int(story.map.info.get("map_group", -1))
	if group in WARP_BLOCKED_GROUPS:
		MessageStack.say_record(Msg.Id.WARP_UNAVAILABLE)
		return false
	if not group in WARP_BOARD_GROUPS:
		return false
	warp_confirm_view = WarpConfirmScene.instantiate()
	warp_confirm_view.z_index = 250
	add_child(warp_confirm_view)
	warp_confirm_view.closed.connect(_close_warp_confirm)
	warp_confirm_view.board_requested.connect(_board_airship)
	service_page = ServicePage.WARP_CONFIRM
	_clear_walk_input()
	warp_confirm_view.call("open", _assets)
	_refresh()
	return true


## 原生 `Field_Warp1_mRun`：关窗计数到 −4 才回 `FIELD_STATE_BASIC`。
func _close_warp_confirm() -> void:
	if warp_confirm_view != null and is_instance_valid(warp_confirm_view):
		remove_child(warp_confirm_view)
		warp_confirm_view.queue_free()
	warp_confirm_view = null
	service_page = ServicePage.NONE
	_restore_field_pause()
	_refresh()


## `Field_Warp1_mKeyPressed` 的 −5 且光标 0（是）：先把上船位置记进
## `ParamData.warp_saved_*`，再把待定目的地写成飞艇内部地图 148 / tile (7,12)。
func _board_airship() -> void:
	if story == null or not _pending_warp.is_empty():
		return
	var parameter: Dictionary = story.progress["parameter"]
	var player: Dictionary = story.progress["player"]
	parameter["warp_saved_map_id"] = story.map["id"]
	parameter["warp_saved_tile_x"] = player["x"]
	parameter["warp_saved_tile_y"] = player["y"]
	_begin_pending_warp(AIRSHIP_MAP_ID, AIRSHIP_TILE.x, AIRSHIP_TILE.y)


## 原生把目的地写进 `MapData.warp_target_map_id/tile_x/tile_y` 后播英雄 ANI 10；
## 换图由 `Field_Hero_procNext` 的 ANI 10 分支在动画结束时调 `Map_warpProc` 完成。
func _begin_pending_warp(map_id: int, tile_x: int, tile_y: int) -> void:
	var hero := _actor(0)
	if hero.is_empty():
		return
	_pending_warp = {"map_id": map_id, "tile_x": tile_x, "tile_y": tile_y}
	_warp_ready = false
	_clear_walk_input()
	# 待定传送会作废脚下的脚本移动；模型里那份也要取消，否则 `stable_state()` 永远为空，
	# 换图动画播完后仍不出触控界面。
	if story != null:
		for motion_id: int in _motions.keys():
			_cancel_field_motion(motion_id)
	hero.action = FieldAction.Hero.WARP
	hero["animationEndMode"] = ONE_SHOT_ANIMATION_END_MODE
	_sync_actors()
	_refresh()


## 原生 `Map_warpProc`。目标地图有效才换图（`Map_warpIsAble`）；`n3 >= 0` 让
## `Map_warpIsEnable` 的检查短路，所以飞艇目的地不看 `warpEnabled`。`EvtData.step_index <= 0`
## 时把目标图记为已通过（`Map_warpSetPASS`），随后英雄落到目标格中心、跟随者贴齐。
## `Field_Hero_procNext` 的 ANI 10 分支之后还会播 ANI 11（落地动作）。
func _apply_pending_warp() -> void:
	_warp_ready = false
	var target := int(_pending_warp.get("map_id", -1))
	var tile_x := int(_pending_warp.get("tile_x", 0))
	var tile_y := int(_pending_warp.get("tile_y", 0))
	if story == null:
		return
	var loaded: Variant = null
	if _resources.has_method("load_map"):
		loaded = _resources.call("load_map", target)
	if loaded is Resource:
		loaded = loaded.get_meta("payload", null)
	if loaded is Dictionary:
		loaded = Story._native_numbers(loaded)
	if not loaded is Dictionary or loaded.get("id") != target or \
			not loaded.get("terrain") is Dictionary or \
			not loaded.get("info") is Dictionary or \
			not loaded.get("sheets") is Array or \
			not Story._uint(loaded.terrain.get("width_tiles")) or \
			not Story._uint(loaded.terrain.get("height_tiles")) or \
			tile_x >= loaded.terrain.width_tiles or tile_y >= loaded.terrain.height_tiles:
		push_error("传送目标缺失或落点越界：m%d；未替换地图。" % target)
		return
	var mark_warp_passed: bool = int(story.progress["cursor"]) <= 0
	if not story.after_move(loaded, {"x": tile_x, "y": tile_y}, true, true, mark_warp_passed):
		return
	_pending_warp = {}
	# 换图成功：原生 `Map_warpProc:54` 无条件 `Game_msgInit(1, …)`，目标图就是当前图也弹。
	_map_name_source = MapNameView.Source.WARP
	var hero := _actor(0)
	if not hero.is_empty():
		hero.action = FieldAction.Hero.ARRIVE
		hero["animationEndMode"] = ONE_SHOT_ANIMATION_END_MODE
		_sync_actors()
	if not _drain_effects():
		return
	_refresh()


## 英雄的非循环动作播完（`field_actors.animation_finished`）：ANI 10 落地换图，其余一次性动作回待机。
func _on_actor_animation_finished(actor_id: int) -> void:
	if actor_id != 0 or story == null:
		return
	var hero := _actor(0)
	var action := int(hero.get("action", 0))
	if action == FieldAction.Hero.WARP and not _pending_warp.is_empty():
		# 不在这里换图：当前正处在 `field_actors.advance` 的 body 动画回调里，
		# 换图会重建/释放 actor；下一帧 `advance` 开头再执行。
		_warp_ready = true
	elif action in [FieldAction.Hero.MINE_ORE, FieldAction.Hero.SHAKE_TREE]:
		# 采集是「一遍一播 + 显式重播」：每遍末帧算一次，第二遍结束才收回待机并结算。
		if not _harvest.is_empty() and int(_harvest["action"]) == action:
			_next_map_harvest_play()
		else:
			_clear_hero_gesture(hero)
	elif action == FieldAction.Hero.ARRIVE:
		_clear_hero_gesture(hero)


func _clear_hero_gesture(hero: Dictionary) -> void:
	hero.action = FieldAction.Hero.IDLE
	hero.erase("animationEndMode")
	_sync_actors()


## 原生 `Object_objRemove`：NPC 专用末帧回调（`Field_Npc06_procNext` 的 115 等）把对象移出对象池。
func _on_actor_removed(actor_id: int) -> void:
	if story == null:
		return
	story.remove_actor(actor_id)
	_sync_actors()


## 原生交互码 4 → `FIELD_STATE_WARP2`(5)。`Field_Warp2_init` 只载 `common/ui_world.fbm`
## 并把选中项放到「当前」；候选下标 3 来自 `ParamData.warp_saved_*`（上船位置），
## 其余四项是静态表 `world_warp_candidates`（.rodata 0x98A9C）。
func _open_warp_world() -> bool:
	if story == null or warp_world_view != null or _assets == null or \
			not _pending_warp.is_empty() or battle_view != null or \
			not _encounter.is_empty():
		return false
	var data: Variant = null
	if _assets.has_method("load_world_map"):
		data = _assets.call("load_world_map")
	if data == null:
		push_error("世界地图节点表缺失；未打开飞艇世界地图。")
		_refresh()
		return false
	var parameter: Dictionary = story.progress["parameter"]
	warp_world_view = WarpWorldScene.instantiate()
	warp_world_view.z_index = 250
	add_child(warp_world_view)
	warp_world_view.closed.connect(_free_warp_world)
	warp_world_view.close_requested.connect(_close_warp_world)
	warp_world_view.move_requested.connect(_begin_pending_warp)
	if not warp_world_view.call("open", _assets, data,
			int(parameter.get("warp_saved_map_id", Story.WARP_SAVED_MAP_INITIAL)),
			int(parameter.get("warp_saved_tile_x", Story.WARP_SAVED_TILE_INITIAL)),
			int(parameter.get("warp_saved_tile_y", Story.WARP_SAVED_TILE_INITIAL)),
			story.progress.warpEnabled, story.progress.warpPassed):
		remove_child(warp_world_view)
		warp_world_view.queue_free()
		warp_world_view = null
		return false
	service_page = ServicePage.WARP_WORLD
	_clear_walk_input()
	_refresh()
	return true


func _close_warp_world() -> void:
	if warp_world_view == null or warp_world_view.closing():
		return
	warp_world_view.closed.connect(_free_warp_world, CONNECT_ONE_SHOT)
	warp_world_view.call("close")


func _free_warp_world() -> void:
	if warp_world_view != null and is_instance_valid(warp_world_view):
		remove_child(warp_world_view)
		warp_world_view.queue_free()
	warp_world_view = null
	service_page = ServicePage.NONE
	_restore_field_pause()
	_refresh()


## 原生交互码 2 → `GameCanvas_SetNext(GAME_STATE_MONSTER_LIST=21, 0)`（`Evt_chtMENU`
## 的 `0x7DA14`–`0x7DA1C`，先 `Field_Basic_Capture()`）。这一页不在 `FieldCanvas` 的 13 页里，
## 但它是交互码分派的一部分；两行分别进合成（22，`_open_monster_mix`）与强化（23，`_open_monster_enchant`）。
## `position` 是 `GameCanvas_SetNext` 的 transition：两页关窗时回本页并给 0／1
## （`Game_Monster_Mix_mRun` 给 0、`Game_Monster_Enchant_mRun` 给 1）。
func _open_monster_menu(position: int = 0) -> bool:
	if story == null or monster_menu_view != null or monster_mix_view != null or \
			monster_enchant_view != null or _assets == null or not _pending_warp.is_empty() or \
			battle_view != null or not _encounter.is_empty():
		return false
	monster_menu_view = MonsterMenuScene.instantiate()
	monster_menu_view.z_index = 250
	add_child(monster_menu_view)
	monster_menu_view.closed.connect(_close_monster_menu)
	monster_menu_view.selected.connect(_monster_menu_selected)
	monster_menu_view.call("present", _assets, position)
	service_page = ServicePage.MONSTER_MENU
	_clear_walk_input()
	_refresh()
	return true


## `Game_Monster_List_mRun` 是空壳、CLR 直接 `SetNext(GAME_STATE_FIELD, 1)`：
## 关页瞬时，野外由 `Field_Basic_init` 重新初始化（本移植等价于一次 `_refresh()`）。
func _close_monster_menu() -> void:
	if monster_menu_view != null and is_instance_valid(monster_menu_view):
		remove_child(monster_menu_view)
		monster_menu_view.queue_free()
	monster_menu_view = null
	service_page = ServicePage.NONE
	_restore_field_pause()
	_refresh()


## `Game_Monster_List_mKeyPressed` 的 −5：游标 0 → `GAME_STATE_MONSTER_MIX`(22)、
## 游标 1 → `GAME_STATE_MONSTER_ENCHANT`(23)，两页都已落地（取证见 `wiki\growth\game-monster-list.md`）。
func _monster_menu_selected(action: String) -> void:
	_close_monster_menu()
	if action == "mix":
		if _open_monster_mix():
			return
		push_error("精灵合成页打不开：当前流程不稳定或页面已在用。")
		_refresh()
		return
	if action == "enchant":
		if _open_monster_enchant():
			return
		push_error("精灵强化页打不开：当前流程不稳定或页面已在用。")
		_refresh()
		return
	push_error("精灵管理所的未知条目 %s。" % action)
	_refresh()


## `GAME_STATE_MONSTER_MIX`(22)：`Game_Monster_Mix_init` 建的显示表**排除**出战三只
## （`Game_Monster_SetList(0)`），页面自己管六个子状态。
func _open_monster_mix() -> bool:
	if story == null or monster_mix_view != null or _assets == null or \
			not _pending_warp.is_empty() or battle_view != null or \
			not _encounter.is_empty():
		return false
	monster_mix_view = MonsterMixScene.instantiate()
	monster_mix_view.z_index = 250
	add_child(monster_mix_view)
	monster_mix_view.closed.connect(_close_monster_mix)
	monster_mix_view.completed.connect(_monster_mix_completed)
	monster_mix_view.call("present", story, _assets)
	service_page = ServicePage.MONSTER_MIX
	_clear_walk_input()
	_refresh()
	return true


## `Game_Monster_Mix_mRun` 的相位 −4 → `GameCanvas_SetNext(GAME_STATE_MONSTER_LIST, 0)`：
## 回精灵管理所并把游标停在「精灵合成」那一行。落点是 `GAME_STATE_MONSTER_LIST` 而不是野外
## （它的 `mRun` 是空壳），所以这一帧野外仍按 `_restore_field_pause()` 判据冻结；
## 只有管理所自己 CLR（`Game_Monster_List_mKeyPressed` 的 −16 → `SetNext(FIELD_STATE_BASIC)`）
## 才把推进交回地图。
func _close_monster_mix() -> void:
	if monster_mix_view != null and is_instance_valid(monster_mix_view):
		remove_child(monster_mix_view)
		monster_mix_view.queue_free()
	monster_mix_view = null
	service_page = ServicePage.NONE
	_restore_field_pause()
	# 管理所重建失败（如边界文本未清）时野外仍冻结，这一帧要自己把面板刷成边界面。
	if not _open_monster_menu(0):
		_refresh()


## `Game_Monster_Mix_Proc` 末尾的 `Game_saveSAVE()`：写当前槽，不弹存盘提示。
func _monster_mix_completed() -> void:
	_save_monster_change()
	_refresh()


## `GAME_STATE_MONSTER_ENCHANT`(23)：`Game_Monster_Enchant_init` 建的是一整包精灵表
## （`Game_Monster_SetList(1)` 含出战精灵），页面自己管六个子状态。
func _open_monster_enchant() -> bool:
	if story == null or monster_enchant_view != null or _assets == null or \
			not _pending_warp.is_empty() or battle_view != null or \
			not _encounter.is_empty():
		return false
	monster_enchant_view = MonsterEnchantScene.instantiate()
	monster_enchant_view.z_index = 250
	add_child(monster_enchant_view)
	monster_enchant_view.closed.connect(_close_monster_enchant)
	monster_enchant_view.completed.connect(_monster_enchant_completed)
	monster_enchant_view.effect_requested.connect(effect_requested.emit)
	monster_enchant_view.call("present", story, _assets)
	service_page = ServicePage.MONSTER_ENCHANT
	_clear_walk_input()
	_refresh()
	return true


## `Game_Monster_Enchant_mRun` 的相位 −4 → `GameCanvas_SetNext(GAME_STATE_MONSTER_LIST, 1)`：
## 回精灵管理所并把游标停在「精灵强化」那一行，不直接回野外（同合成页，野外此时仍冻结）。
func _close_monster_enchant() -> void:
	if monster_enchant_view != null and is_instance_valid(monster_enchant_view):
		remove_child(monster_enchant_view)
		monster_enchant_view.queue_free()
	monster_enchant_view = null
	service_page = ServicePage.NONE
	_restore_field_pause()
	if not _open_monster_menu(1):
		_refresh()


## `Game_Monster_Enchant_Proc` 末尾的 `Game_saveSAVE()`：写当前槽，不弹存盘提示。
func _monster_enchant_completed() -> void:
	_save_monster_change()
	_refresh()


func _save_monster_change() -> void:
	var error := _commit_save()
	if error == ERR_BUSY:
		note = "当前流程不允许自动存档，本次变更尚未保存。"
	elif error != OK:
		note = "自动存档失败：%s；本次变更尚未保存。" % error_string(error)


## 原生交互码 1 → `FIELD_STATE_GUILD_LIST`(6)。`Field_Guild_List_mPaint` 画的是
## `Game_Menu_List_Draw` 的三行固定菜单（排名挑战／公会任务／会长的建议，`msg` 51/52/53），
## 没有名录、没有成员列表——这三行和一行提示就是公会的全部入口。
func _open_guild_menu(position: int = 0) -> bool:
	if story == null or service_open() or _assets == null:
		return false
	guild_menu_view = GuildMenuScene.instantiate()
	guild_menu_view.z_index = 250
	add_child(guild_menu_view)
	guild_menu_view.selected.connect(_guild_menu_selected)
	guild_menu_view.closed.connect(_close_guild)
	service_page = ServicePage.GUILD
	_clear_walk_input()
	guild_menu_view.call("present", _assets, position)
	_refresh()
	return true


## 公会子页的 CLR 在原生是 `SetNext(FIELD_STATE_GUILD_LIST, 0/1/2)`——一次状态切换，中间没有
## 「没有服务页」的一帧。本工程靠 `service_page` 登记当前页，重开菜单前必须先把它清掉，
## 否则 `_open_guild_menu` 的 `service_open()` 守卫会挡住这次重开，页面全被释放而登记还留着，
## 野外就再无任何页面可交互（表现为永久冻结）。
func _reopen_guild_menu(position: int) -> void:
	_free_guild_pages()
	service_page = ServicePage.NONE
	_open_guild_menu(position)


## 原生状态 6 先按 `Qst_stdNPC` 的任务门槛或最高名次拒绝挑战，提示时保留列表；
## 通过才 `SetNext(7 / 8 / 9)`，不播关窗（新页自己重播开窗动画）。
func _guild_menu_selected(action: String) -> void:
	match action:
		"info":
			_free_guild_pages()
			_open_guild_info(0)
		"challenge":
			var table := _quest_table_resource()
			if table == null:
				return
			var code := Story.guild_code(story.progress)
			var pending := story.quest_log().npc_pending_record(table, guild_npc_id)
			var notice_id := -1
			if not pending.is_empty():
				if int(pending["guild_rank"]) >= code:
					notice_id = Msg.Id.GUILD_CHALLENGE_QUEST
			elif code <= 1:
				notice_id = Msg.Id.GUILD_CHALLENGE_TOP
			if notice_id >= 0:
				MessageStack.say(_assets.text_message(Msg.SOURCE, notice_id))
				return
			_free_guild_pages()
			_open_guild_challenge()
		_:
			_free_guild_pages()
			_open_guild_quest()


## 原生状态 8：`Field_Guild_List_mKeyPressed` 的 case 1 先 `Qst_stdQuest(npc)`，取到才
## `Qst_chtINIT(2, quest_id)` + `SetNext(8)`；状态 8 自己不画窗，整页由 `Qst_chtDRAW` 出，
## 所以直接复用 `quest_detail`（公会上下文 = 槽 0、标题 513）。
func _open_guild_quest() -> bool:
	var table := _quest_table_resource()
	if table == null or story == null or _assets == null or guild_quest_view != null:
		return false
	_guild_quest_container = GuildQuestScene.instantiate()
	_guild_quest_container.z_index = 250
	add_child(_guild_quest_container)
	guild_quest_view = _guild_quest_container.view
	guild_quest_view.closed.connect(_close_guild_quest)
	guild_quest_view.accepted.connect(_quest_accepted)
	var shown: bool = guild_quest_view.call("present_for_npc", _assets, table,
		story.quest_log(), guild_npc_id, _quest_context(), {}, story.progress)
	if not shown:
		# 原生这时不建窗口，改用 `Game_infoInit` 弹一行野外信息（47 可接受排名／48 没有任务／49 已最高），
		# 所以走提示栈而不是 `_stop`——「今天没任务」不是代码缺陷。
		var notice := str(guild_quest_view.get("notice"))
		if not notice.is_empty():
			MessageStack.say(notice)
		_reopen_guild_menu(1)
		return true
	return true


## 原生 CLR 回状态 6 且 `FieldData+0x14` 带 1（光标停在第二行「公会任务」）。
func _close_guild_quest() -> void:
	_reopen_guild_menu(1)


## 原生状态 7：`Field_Guild_Challenge_*/0x40044/0x3EF00/0x3E968`，窗口 180×136 +
## `Menu_win_Box2_DrawSelect(160, …, msg 59)` 的确认框。确认后 `Game_Guild_Battle_init` 开战。
func _open_guild_challenge() -> bool:
	if story == null or _assets == null or guild_challenge_view != null:
		return false
	var catalog: Variant = null
	if _resources != null and _resources.has_method("load_gameplay"):
		catalog = _resources.call("load_gameplay")
	if catalog == null:
		push_error("游戏数值表缺失；无法读取公会战对手。")
		return false
	guild_challenge_view = GuildChallengeScene.instantiate()
	guild_challenge_view.z_index = 250
	add_child(guild_challenge_view)
	guild_challenge_view.closed.connect(_close_guild_challenge)
	guild_challenge_view.started.connect(_start_guild_challenge)
	guild_challenge_view.call("present", _assets, catalog,
		Story.guild_code(story.progress))
	_queue_guild_challenge_animations(catalog)
	return true


## 挑战页一打开就把对手 3 只排进预读：确认后 `_open_battle` 只剩结算，冷缓存读盘
## 摊在页面停留的帧里（原生 ANI 常驻 `MemorySlot`，没有首次加载这一档）。
func _queue_guild_challenge_animations(catalog: Variant) -> void:
	var resolved: Dictionary = GuildBattle.enemy_constructors(catalog, Story.guild_code(story.progress))
	if resolved.is_empty():
		return
	if not bool(resolved.get("ok", false)):
		push_error("公会战没有下一名对手。")
		return
	for constructor: Variant in resolved.constructors:
		_queue_battle_identity(MonsterAnimation.battle_identity_for(int(constructor[0]), int(constructor[5]) == 1))


## 原生挑战页 CLR 回状态 6 且 `FieldData+0x14` 带 0（光标回第一行）。
func _close_guild_challenge() -> void:
	_reopen_guild_menu(0)


## `Game_Guild_Battle_init`：`battle.kind = 3`（名次挑战），敌方三只来自
## `Item_datBasic` 类型 28 的组 `99 − code%1000`。战斗沿用野外战那条回收分支（`_battle_id == -2`
## 会写回队员数值并落结算），胜利时额外调 `GuildBattle.apply_win()` 把名次推进一格。
func _start_guild_challenge(constructors: Array) -> void:
	if story == null or _assets == null or not _encounter.is_empty() or battle_view != null:
		return
	var catalog: Variant = null
	if _resources != null and _resources.has_method("load_gameplay"):
		catalog = _resources.call("load_gameplay")
	if catalog == null:
		push_error("游戏数值表缺失；无法组建公会战。")
		return
	var built := GuildBattle.create_battle(catalog, story.progress, constructors, story._roll)
	if built.is_empty():
		return
	if not bool(built.get("ok", false)):
		push_error("公会战无法开始：%s" % built.error)
		return
	close_service_page()
	story.combat = built.battle
	guild_battle_kind = GuildBattle.KIND_CHALLENGE
	_begin_battle_transition(-2)


## 原生交互码 1 → 6 → 9：`Field_Guild_Info_Detail_*/0x3FFFC/0x3B61C/0x3E9B0`，
## 窗口 228×208、侧白边 12，正文是 `common/guild.fxt` 的 3 页 ×（标签 + 9 行）。
func _open_guild_info(page: int = 0) -> bool:
	if story == null or _assets == null or guild_info_view != null:
		return false
	guild_info_view = GuildInfoScene.instantiate()
	guild_info_view.z_index = 250
	add_child(guild_info_view)
	guild_info_view.closed.connect(_close_guild_info)
	guild_info_view.call("present", _assets, page)
	return true


## 原生资料页 CLR 回状态 6，且 `FieldData+0x14` 带 2（光标停在第三行）。
func _close_guild_info() -> void:
	_reopen_guild_menu(2)


## 原生 CLR 走 `mRun` 的关窗计数到 −4 才 `SetNext(FIELD_STATE_BASIC)`：关窗动画播完才放行。
func _close_guild() -> void:
	_free_guild_pages()
	service_page = ServicePage.NONE
	_restore_field_pause()
	_refresh()


func _free_guild_pages() -> void:
	for view: Control in [guild_menu_view, guild_info_view, guild_challenge_view, _guild_quest_container]:
		if view != null and is_instance_valid(view):
			remove_child(view)
			view.queue_free()
	guild_menu_view = null
	guild_info_view = null
	guild_challenge_view = null
	guild_quest_view = null
	_guild_quest_container = null


## 原生 `Field_Basic_Chat` 按 NPC 记录的 `resource_id` 播 `npc/npcNNNN.cht` 组 0。
## 静态 NPC 优先使用地图节点声明的对白源，否则使用 NPC 定义中明确声明的来源；
## 事件 `Op.NPC_RECORDS` 生成的 NPC 没有场景节点，按记录号使用原生默认来源。
func _npc_dialogue_source(npc_id: int) -> String:
	var npcs: Variant = []
	if story != null and story.map.get("info") is Dictionary:
		npcs = story.map.info.get("npcs", [])
	if not npcs is Array:
		npcs = []
	for npc: Variant in npcs:
		if not npc is Dictionary or int(npc.get("resource_id", -1)) != npc_id:
			continue
		var declared: Variant = npc.get("npc_dialogue", "")
		if not declared is String:
			return ""
		if not declared.is_empty():
			return declared
		if _assets != null and _assets.has_method("npc_declared_dialogue_source"):
			var source: Variant = _assets.npc_declared_dialogue_source(npc_id)
			if source is String:
				return source
		return ""
	if _assets == null or not _assets.has_method("npc_declared_dialogue_source"):
		push_error("NPC 默认对白来源未配置")
		return ""
	var source: Variant = _assets.npc_declared_dialogue_source(npc_id)
	if source == null:
		return ""
	if not source.is_empty():
		return source
	return "npc/npc%04d.cht" % npc_id


func _quest_dialogue(npc_id: int, icon: int) -> Dictionary:
	var log: QuestLog = story.quest_log()
	var table: QuestTable = _quest_table_resource()
	var quest_id := -1
	if log != null and table != null:
		quest_id = log.offered(table, npc_id, _quest_context())
	if quest_id < 0:
		return {}
	var source := "qst/qst%04d.cht" % quest_id
	var group := icon - 2
	var doc: Variant = _dialogue_doc(source)
	if _dialogue_records(doc, group).is_empty():
		return {}
	return {"doc": doc, "source": source, "group": group}


## `Field_Basic_Chat:32-42` 的 CHT 装载：`Evt_chtINIT(RES, n3, 0)` 里 `n3` 选组，
## 找不到资源时原生回退到 `npc/npc%04d.cht` 组 0（由调用方处理）。
func _dialogue_doc(source: String) -> Variant:
	if _resources == null or not _resources.has_method("load_dialogue"):
		return null
	var doc: Variant = _resources.call("load_dialogue", source)
	if doc is Resource:
		doc = doc.get_meta("payload", null)
	if not doc is Dictionary or not doc.get("groups") is Array:
		return null
	return doc


## 组内每条记录必须带 `text`（可空但 `text_status == "unmapped"`），否则整组不采用。
func _dialogue_records(doc: Variant, group: int) -> Array:
	if not doc is Dictionary or not doc.get("groups") is Array:
		return []
	var groups: Array = doc.groups
	if group < 0 or group >= groups.size() or not groups[group] is Dictionary:
		return []
	var records: Variant = groups[group].get("records")
	if not records is Array or records.is_empty():
		return []
	for record: Variant in records:
		if not record is Dictionary or not record.has("text") or \
				not (record.text is String or \
				(record.text == null and record.get("text_status") == "unmapped")):
			return []
	return records


func _npc_binding(npc_id: int) -> Dictionary:
	if story == null or not story.map.get("info") is Dictionary:
		return {}
	var bindings: Variant = story.map.info.get("npc_bindings", [])
	if not bindings is Array:
		return {}
	for binding: Variant in bindings:
		if binding is Dictionary and int(binding.get("record_index", -1)) == npc_id:
			return binding
	return {}


## 地图物件的存档态：传送门帧（164／165）看 `warpEnabled`，宝箱帧（176／177）看已开记录。
## `map_id` 必须显式传：`Map_objCREATE` 的宝箱状态是按 `MapData.map_id` 记的，而 `info` 里没有这个号。
func _map_object_state(map_id: int) -> Dictionary:
	return {"map_id": map_id, "warps": story.progress.get("warpEnabled", {}),
		"boxes": story.progress.get("openedBoxes", [])}


## 原生 `Field_Basic_mKeyPressed` 在对话分支之后调
## `Object_objHIT(hero.x, hero.y, direction_code, 1200)`：面前 32 像素内 kind 8 的物件里
## 只有帧 0／5／10（第 0 组）、152、166、176 会被命中，按帧分派见 `MapItemInteraction`。
## 宝箱保留原生三步：`Object_objANI(obj, 177)` → `Field_Box_Set()`（`Map_boxSetExist` +
## `Battle_Drop_BOX`）→ `Game_saveSAVE()`。
func interact_map_object() -> bool:
	if story == null or menu_open or book_open or save_open or service_open() or world_map_view != null or \
			not focused or _warp_input_locked() or \
			battle_view != null or not _encounter.is_empty() or \
			not dialogue.is_empty() or \
			not narration.is_empty() or not mastery.is_empty() or \
			story.running or not story._pending.is_empty() or story.presentation_active():
		return false
	var hero := _actor(0)
	if hero.is_empty():
		return false
	var facing: Vector2i = FACING_TILES.get(int(hero.get("lastDirection", FieldAction.Facing.DOWN)), Vector2i.ZERO)
	if facing == Vector2i.ZERO:
		return false
	# 主角位移是像素级的（actor 的 x/y 是格单位浮点），命中判定也走像素：
	# 原生 `Object_objHIT(hero.x, hero.y, direction_code, 1200)`。
	var hero_pixel := Vector2(float(hero.x) * TILE + 8.0, float(hero.y) * TILE + 8.0)
	var target: Dictionary = _actors.object_at(hero_pixel, int(hero.lastDirection))
	if target.is_empty():
		return false
	var action := int(target.action)
	var record: Dictionary = target.record
	var tile := Vector2i(int(record.tile_x), int(record.tile_y))
	match MapItemInteraction.kind_of(action, int(story.map.info.map_group) == MAP_OBJECT_GROUP_0):
		MapItemInteraction.Kind.ORE:
			return _mine_map_object(hero, tile, facing, action)
		MapItemInteraction.Kind.TREE:
			return _shake_map_object(hero, tile, facing, action)
		MapItemInteraction.Kind.GLOW:
			return _extinguish_map_object(tile)
		MapItemInteraction.Kind.CHEST:
			return _open_map_chest(tile)
	return false


## 帧 152（水晶矿）：原生 `Object_objANI(hero, 3)`；本工程按原版节奏播两遍英雄动作，
## 每遍第 6 帧让矿石反应一次，第二遍命中帧发道具（见 `_tick_map_harvest`）。
func _mine_map_object(hero: Dictionary, tile: Vector2i, facing: Vector2i, action: int) -> bool:
	return _start_map_harvest(hero, tile, facing, MapItemInteraction.Kind.ORE, action)


## 帧 0／5／10（第 0 组地图的树）：原生 `Object_objANI(hero, 4)`，受击时切换原生摇摆帧。
func _shake_map_object(hero: Dictionary, tile: Vector2i, facing: Vector2i, action: int) -> bool:
	return _start_map_harvest(hero, tile, facing, MapItemInteraction.Kind.TREE, action)


## 帧 166 → 167：原生只换帧（`Object_objANI(obj, 167)`），没有存档与掉落。
func _extinguish_map_object(tile: Vector2i) -> bool:
	if not _actors.switch_object_at(tile, MapItemInteraction.GLOW_FRAME_FROM,
			MapItemInteraction.GLOW_FRAME_TO):
		push_error("物件 %d → %d 的换帧失败；未猜测替代绘制。" % [MapItemInteraction.GLOW_FRAME_FROM,
			MapItemInteraction.GLOW_FRAME_TO])
		_refresh()
		return true
	note = ""
	_refresh()
	return true


## 开始一次采集（对齐原生 `Field_Hero_procCurr`）：英雄动作 3／4 播两遍，
## 每次命中帧（第 6 帧）让物件反应一次；第二遍命中帧才发道具并递减 active_state。
## 第一遍的 `same_animation_request_count == 0` 只播反应不发奖，结束回调重播后计数变 1。
func _start_map_harvest(hero: Dictionary, tile: Vector2i, facing: Vector2i, kind: int, from_action: int) -> bool:
	if not _harvest.is_empty():
		return true
	var action := FieldAction.Hero.SHAKE_TREE
	if kind == MapItemInteraction.Kind.ORE:
		action = FieldAction.Hero.MINE_ORE
	_harvest = {"kind": kind, "tile": tile, "facing": facing, "action": action,
		"from_action": from_action, "play": 0, "hit": false}
	hero.action = action
	hero["animationEndMode"] = ONE_SHOT_ANIMATION_END_MODE
	_sync_actors()
	note = ""
	_refresh()
	return true


## 每帧看主角当前帧：到达命中帧就只触发一次反应（原生 `Field_Hero_procCurr` 的 case 3／4）。
func _tick_map_harvest() -> void:
	if _harvest.is_empty():
		return
	var hero_action := int(_actor(0).get("action", 0))
	if not MapItemInteraction.harvest_continues(_harvest, hero_action):
		# 采集动作被顶替（方向键 → 走／跑，见 `MapItemInteraction.harvest_continues`）：
		# 状态跟着作废，否则 `_start_map_harvest` 会一直拒绝下一次采集
		# （表现为按 OK 没反应，只有换图才恢复）。
		_harvest = {}
		return
	if bool(_harvest["hit"]):
		return
	var hit_frame := MapItemInteraction.SHAKE_HIT_FRAME
	if int(_harvest.kind) == MapItemInteraction.Kind.ORE:
		hit_frame = MapItemInteraction.MINE_HIT_FRAME
	if _actors.hero_frame() < hit_frame:
		return
	_harvest["hit"] = true
	_map_harvest_hit(int(_harvest["play"]) > 0)


## 一次命中：物件反应；第二遍命中才结算道具与 active_state。
func _map_harvest_hit(second: bool) -> void:
	var tile: Vector2i = _harvest["tile"]
	var facing: Vector2i = _harvest["facing"]
	var kind := int(_harvest["kind"])
	var sound := MapItemInteraction.HarvestSound.TREE
	if kind == MapItemInteraction.Kind.ORE:
		sound = MapItemInteraction.HarvestSound.MINE
	effect_requested.emit(sound)
	if kind == MapItemInteraction.Kind.ORE:
		_actors.react_at(tile, MapItemInteraction.ORE_FRAME,
			MapItemInteraction.reaction_action(facing))
	else:
		var from_action := int(_harvest["from_action"])
		var reaction := MapItemInteraction.tree_reaction_action(from_action, facing)
		if reaction > 0:
			_actors.react_at(tile, from_action, reaction)
	if not second:
		_refresh()
		return
	if _actors.can_harvest_at(tile, kind):
		if _gather_map_item(kind):
			_actors.consume_harvest_at(tile, kind)
	else:
		# 原生 `Field_Hero_procCurr` 的 fxt 412：树次数用尽但还能摇。
		note = _assets.text_message(Msg.SOURCE, 412)
	_refresh()


## 一遍采集动作播完：第一遍结束重播，第二遍结束回待机（奖励已在命中帧结算）。
func _next_map_harvest_play() -> void:
	var hero := _actor(0)
	if hero.is_empty():
		_harvest = {}
		return
	# 低帧率把命中帧整帧跳掉时补一次，避免漏发反应与道具。
	if not bool(_harvest["hit"]):
		_harvest["hit"] = true
		_map_harvest_hit(int(_harvest["play"]) > 0)
	var play := int(_harvest["play"]) + 1
	if play < MapItemInteraction.HARVEST_SWINGS:
		_harvest["play"] = play
		_harvest["hit"] = false
		_actors.restart_hero_action()
		return
	_harvest = {}
	_clear_hero_gesture(hero)
	_refresh()


## 宝箱：帧 176 命中后 `Field_Box_Set` 的相位 4（记已开）与相位 6（抽一件入包）一次跑完。
func _open_map_chest(tile: Vector2i) -> bool:
	if not _actors.has_unopened_box(tile):
		return false
	var map_id := int(story.map.get("id", -1))
	var catalog: Node = get_node_or_null("/root/AssetCatalog")
	var world: Variant = null
	if catalog != null and catalog.has_method("load_world_map"):
		world = catalog.call("load_world_map")
	# 掉落表按 `Map_worldGET` 的列号选：> 99 是室内层。
	var interior: bool = world != null and WorldMapRules.interior(world, map_id)
	if StoryRuntime.is_island_map(map_id):
		island_box_requested.emit(map_id, tile, interior)
		return true
	var result: Dictionary = story.open_box(map_id, interior)
	if not result.get("ok", false):
		push_error(str(result.get("error", "宝箱流程未接通")))
		_refresh()
		return true
	if not _actors.open_box_at(tile):
		push_error("宝箱物件帧切换失败；未猜测替代绘制。")
		_refresh()
		return true
	note = ""
	if not result.get("added", false):
		note = _assets.text_message(Msg.SOURCE, Msg.Id.BOX_EMPTY)
	_save_from_event()
	_refresh()
	return true


## 预演使用独立 Story；岛上现场的变化保留，但持久化位置来自原槽。
func prepare_island_box(saved: Dictionary, map_id: int, tile: Vector2i,
		interior: bool) -> Dictionary:
	var live: Dictionary = story.stable_state()
	if live.is_empty() or int(live.get("mapId", -1)) != map_id or \
			not _actors.has_unopened_box(tile):
		return {"ok": false, "error": "当前野外状态不能安全保存。"}
	var drop: Dictionary = story.draw_box_drop(interior)
	if not drop.get("ok", false):
		return drop
	var preview := Story.new(_resources, live, StoryBattle)
	preview.notice_sink = Callable(preview, "_emit")
	var result: Dictionary = preview.apply_box_drop(map_id, drop.item)
	var rewarded: Dictionary = preview.progress.duplicate(true)
	preview.dispose()
	if not result.get("ok", false):
		return result
	var base := Story.with_saved_location(live, saved)
	rewarded = Story.with_saved_location(rewarded, saved)
	return {"ok": true, "base": base, "rewarded": rewarded,
		"item": drop.item, "added": result.added}


func finish_island_box(map_id: int, tile: Vector2i, item: Dictionary, added: bool) -> bool:
	if story == null or int(story.map.get("id", -1)) != map_id or \
			not _actors.has_unopened_box(tile):
		push_error("宝箱回执已落盘，但野外宝箱状态不匹配。")
		return false
	var result: Dictionary = story.apply_box_drop(map_id, item)
	if not result.get("ok", false) or result.get("added") != added or not _actors.open_box_at(tile):
		push_error("宝箱回执已落盘，但野外结算与预演不一致。")
		return false
	note = ""
	if not added:
		note = _assets.text_message(Msg.SOURCE, Msg.Id.BOX_EMPTY)
	_refresh()
	return true


## 采集与区域调查事件独立；原版不在此处调用 Game_saveSAVE。
func _gather_map_item(kind: int) -> bool:
	var drop: MapItemInteraction.GatherDrop = MapItemInteraction.gather_drop(
		kind, Callable(story, "_roll"))
	if drop.status == MapItemInteraction.GatherDrop.Status.TECHNICAL_ERROR:
		return false
	if drop.status == MapItemInteraction.GatherDrop.Status.EMPTY:
		MessageStack.say(_assets.text_message(Msg.SOURCE, 411))
		return true
	var result: int = story.gather_item(drop.id, drop.count)
	if result == RewardGrant.ItemStatus.ERROR:
		return false
	return true


## 跨格时同步剧情坐标；进入最近传送格时延迟检查，受阻传送不打断移动。
func _follow_walk_tile(hero: Dictionary, effect_id: int) -> void:
	var tile := Vector2i(floori(float(hero.x)), floori(float(hero.y)))
	if tile != _walk_tile:
		_walk_tile = tile
		if not story.after_walk_step({"x": tile.x, "y": tile.y}):
			return
	var hero_position := Vector2(float(hero.x), float(hero.y)) * TILE
	var hero_rect := Rect2(hero_position, Vector2(TILE, TILE))
	var nearest: Dictionary = {}
	var nearest_distance := INF
	for warp: Dictionary in story.map.info.get("warps", []):
		var warp_position := Vector2(float(warp.tile_x), float(warp.tile_y)) * TILE
		if not hero_rect.intersects(Rect2(warp_position, Vector2(TILE, TILE))):
			continue
		var distance := hero_position.distance_squared_to(warp_position)
		if distance < nearest_distance:
			nearest = warp
			nearest_distance = distance
	if nearest.is_empty():
		_walk_warp_contact = NO_WARP_CONTACT
		return
	var contact: Vector3i = Vector3i(int(story.map.id), int(nearest.tile_x), int(nearest.tile_y))
	if _walk_warp_contact == contact:
		return
	_walk_warp_contact = contact
	call_deferred("_complete_walk_warp", nearest.duplicate(true), effect_id, contact.x)


func _complete_walk_warp(warp: Dictionary, effect_id: int, source_map: int) -> void:
	if story == null or int(story.map.id) != source_map:
		return
	var motion: Dictionary = _motions.get(effect_id, {})
	if motion.is_empty() or motion.get("kind") != "manual" or \
			not is_same(motion.get("actor"), _actor(0)):
		return
	if _enter_warp(warp):
		_cancel_field_motion(effect_id)



## MIF 传送点：目标缺失或落点越界时明确报错，不猜目的地、不改地图。
func _enter_warp(warp: Dictionary) -> bool:
	var hero := _actor(0)
	if hero.is_empty():
		return false
	if not Story._uint(warp.get("destination_map_id")) or \
			not Story._uint(warp.get("destination_tile_x"), 255) or \
			not Story._uint(warp.get("destination_tile_y"), 255):
		push_error("MIF 传送点目标契约不兼容；未猜测目的地。")
		return false
	var target := int(warp.destination_map_id)
	# 原生 `Map_warpProc:17` 通过、`:59-60` 走 `Game_msgInit(0, fxt404)`：404 落在 index 0 消息条，
	# 不换图，也不进 `Game_infoInit` 的 8 槽提示栈。
	if not bool(story.progress.warpEnabled.get(str(target), false)):
		_warp_blocked_bar.present(_assets.text_message(Msg.SOURCE, Msg.Id.MAP_BLOCKED),
			MapNameView.Source.WARP)
		return false
	var loaded: Variant = null
	if _resources.has_method("load_map"):
		loaded = _resources.call("load_map", target)
	if loaded is Resource:
		loaded = loaded.get_meta("payload", null)
	if loaded is Dictionary:
		loaded = Story._native_numbers(loaded)
	if not loaded is Dictionary or loaded.get("id") != target or \
			not loaded.get("terrain") is Dictionary or \
			not loaded.get("info") is Dictionary or \
			not loaded.get("sheets") is Array or \
			not Story._uint(loaded.terrain.get("width_tiles")) or \
			not Story._uint(loaded.terrain.get("height_tiles")) or \
			warp.destination_tile_x >= loaded.terrain.width_tiles or \
			warp.destination_tile_y >= loaded.terrain.height_tiles:
		push_error("MIF 传送目标缺失或落点越界：m%d；未替换地图或猜测落点。" % target)
		return false
	# 原生在脚点矩形刚与传送格相交时就换图，不等走完这一格：
	# 记通行标志、把角色放到目标格中心并回到站立动作，跟随者随位置同步。
	if not story.after_move(loaded, {"x": int(warp.destination_tile_x),
			"y": int(warp.destination_tile_y)}, true, true, true, true):
		return false
	# 换图成功：原生 `Map_warpProc:54` 无条件 `Game_msgInit(1, …)`，目标图就是当前图也弹。
	_map_name_source = MapNameView.Source.WARP
	note = ""
	if not _drain_effects():
		return false
	_walk_tile = Vector2i(int(warp.destination_tile_x), int(warp.destination_tile_y))
	_clear_walk_input()
	_refresh()
	return true


## 野外存档的唯一准入门；未知岛也可保存，但落盘位置由 `_persist_state()` 保留原槽。
## - 教程门：原生在 `ParamData.current_event_resource_id <= 2`（剧情还没推进到 3 号事件之后）时
##   拒绝存档——`Field_Basic_mKeyPressed:62` 的 else 分支回 `common/msg.fxt` 38「现在无法存档」、
##   `Menu_Option_mKeyPressed:37-40` 回 198。事件号存在全局进度里，由
##   `StoryRuntime.save_admitted()` 判（存档里有 `eventId`，读档后仍然成立）。
## - 稳定快照门：事件脚本、对话、战斗期间 `story.stable_state()` 为空。
func save_blocked() -> bool:
	return story == null or not story.save_admitted() or \
		story.stable_state().is_empty()


## 成功提示复用保存页的 msg 41「已存档」确认框，不是提示栈消息。原生还要求
## `current_event_resource_id > 2` 才允许存档（`Field_Basic_mKeyPressed` 的 FIELD_STATE_SAVE 分支与
## `Menu_Option_mKeyPressed` 存档项），这道门连同「稳定快照」一起收在 `save_blocked()` 里，
## 拒绝时回原生记录 198／38。
func save_game() -> int:
	if story == null:
		note = "当前流程不稳定，无法保存。"
		return ERR_BUSY
	if save_blocked():
		# 原生 `Menu_Option_mKeyPressed:37-40`：层号不置 1、弹窗不开，只给一条提示栈消息 198。
		note = _assets.text_message(Msg.SOURCE, Msg.Id.OPTION_SAVE_UNAVAILABLE)
		return ERR_BUSY
	if battle_view != null or \
			not _encounter.is_empty() or not narration.is_empty() or not mastery.is_empty() or \
			not _motions.is_empty() or not dialogue.is_empty():
		note = "当前流程不稳定，无法保存。"
		return ERR_BUSY
	var error := _commit_save()
	if error == ERR_BUSY:
		note = "仅在原触发条件等待的稳定场景保存；对话/脚本/战斗期间不可保存。"
	elif error == OK:
		_open_save_result(Msg.Id.FIELD_SAVE_DONE)
	else:
		note = "保存失败：%s；原存档保留。" % error_string(error)
	_refresh()
	return error


## 写当前稳定快照到它自己的槽（原生 `Game_saveSAVE` 也是写当前槽，不选槽）。
## 不产生提示，由调用方决定怎么报结果。
func _commit_save() -> int:
	if _store == null or story == null:
		return ERR_UNAVAILABLE
	# 手动存档的两处入口与自动存盘（合成／强化等）都归这一个出口，门与入口同一套：
	# 教程没走完或没有稳定快照时不写盘。
	if save_blocked():
		return ERR_BUSY
	var state: Dictionary = story.stable_state()
	return _persist_state(state, not Story.is_island_location(int(state["mapId"])))


## `save_location=false` 只更新角色数据，地点及配套现场沿用原槽；是否保存位置由调用方决定。
## 空槽沿用 SaveStore 的新档初始地点；旧档已在岛上也不拒绝保存角色数据。
## 只有实际的读写错误才报保存失败，不因保留地点而拒绝保存。
func _persist_state(state: Dictionary, save_location: bool = true) -> int:
	var slot := int(state["slot"])
	if not save_location:
		var saved: Dictionary = _store.load_slot(slot)
		if saved.status == "error":
			return int(saved.error)
		state = Story.with_saved_location(state, saved.progress)
	return _store.save(slot, state)


## 原生 `Field_Basic_mKeyPressed`：HELP 键（-10）先过
## `ParamData.current_event_resource_id > 2` 才 `FieldCanvas_SetNext(FIELD_STATE_SAVE)`，
## 否则 `Game_infoInit(-1, 38)`「现在无法存档」。这道门连同「稳定快照」一起收在
## `save_blocked()` 里，拒绝时不进页、只推那条 38。
func _open_save() -> void:
	if save_open or service_open() or story == null or not focused or menu_open or book_open or \
			battle_view != null or world_map_view != null or not _encounter.is_empty() or \
			not dialogue.is_empty() or not narration.is_empty() or \
			not mastery.is_empty():
		return
	if save_blocked():
		MessageStack.say_record(Msg.Id.FIELD_SAVE_UNAVAILABLE)
		return
	save_open = true
	_clear_walk_input()
	_save_view.open(_assets.text_messages(Msg.SOURCE))
	_refresh()


func _save_page_requested() -> void:
	_save_view.finish_save(_commit_save())


## 菜单外的存档入口（脚本／调试直接调 `save_game()`）的成功收尾：原生
## `Field_Save_mPaint:19-21` 的第三段就是 `Menu_win_Box2_DrawOk`，所以开的也是野外存档页那一张
## 确认框，而不是往提示栈推一条「存档完毕」。
func _open_save_result(message_id: int) -> void:
	if save_open or story == null:
		return
	save_open = true
	_clear_walk_input()
	_save_view.open(_assets.text_messages(Msg.SOURCE), message_id, false)
	_refresh()


func _close_save() -> void:
	save_open = false
	_restore_field_pause()
	_refresh()


func _open_world_map() -> void:
	if world_map_view != null:
		_close_world_map()
		return
	# 野外任务详情页（`ServicePage.QUEST`）不走这里：它的世界地图是 `Qst_chtKeyPress` 的层 1，
	# 由 `field/quest_detail` 自己那扇 `menu/world_map` 窗承担（`service_open()` 会挡住本入口）。
	if story == null or menu_open or save_open or service_open() or battle_view != null or not _encounter.is_empty() or \
			not dialogue.is_empty() or not focused:
		return
	var catalog: Node = get_node_or_null("/root/AssetCatalog")
	var data: Variant = null
	if catalog != null and catalog.has_method("load_world_map"):
		data = catalog.call("load_world_map")
	if data == null:
		note = "世界地图节点表缺失；未打开世界地图。"
		_refresh()
		return
	world_map_view = WorldMapScene.instantiate()
	world_map_view.z_index = 250
	add_child(world_map_view)
	world_map_view.close_requested.connect(_close_world_map)
	if not world_map_view.open(catalog, data, int(story.map.get("id", -1)),
			story.progress.warpEnabled, story.progress.warpPassed):
		remove_child(world_map_view)
		world_map_view.queue_free()
		world_map_view = null
		return
	_clear_walk_input()
	_refresh()


func _close_world_map() -> void:
	if world_map_view == null or world_map_view.closing():
		return
	# 关窗动画播完（`closed`）再释放，期间保持暂停，避免地图继续走。
	world_map_view.closed.connect(_free_world_map, CONNECT_ONE_SHOT)
	world_map_view.close()


func _free_world_map() -> void:
	if world_map_view == null:
		return
	remove_child(world_map_view)
	world_map_view.queue_free()
	world_map_view = null
	_restore_field_pause()
	_refresh()


## BOOK 入口（触控键 42，原生 `Game 18 图鉴`）：停在原地看图鉴，关窗后回到地图。
## `knowledge` 留空就显示存档里的获得记录；传自定义表可以只看指定范围
## 指定收录范围（调试、剧情演出用），存档本身不变。
func show_book(knowledge: Dictionary = {}) -> bool:
	return _open_book(knowledge)


func _open_book(knowledge: Dictionary = {}) -> bool:
	if book_view != null:
		return false
	if story == null or menu_open or book_open or save_open or service_open() or battle_view != null or \
			world_map_view != null or \
			not _encounter.is_empty() or not dialogue.is_empty() or not focused:
		return false
	var catalog: GameplayData = null
	if _resources != null:
		catalog = _resources.call("load_gameplay")
	if catalog == null:
		note = "玩法数值目录缺失；未打开图鉴。"
		_refresh()
		return false
	book_view = BookScene.instantiate()
	book_view.z_index = 250
	add_child(book_view)
	book_view.closed.connect(_close_book)
	if not book_view.open(_assets, catalog, story.progress, knowledge):
		remove_child(book_view)
		book_view.queue_free()
		book_view = null
		note = "图鉴打不开：玩法数值目录缺失。"
		_refresh()
		return false
	book_open = true
	_clear_walk_input()
	_refresh()
	return true


func _close_book() -> void:
	if book_view == null:
		return
	remove_child(book_view)
	book_view.queue_free()
	book_view = null
	book_open = false
	_restore_field_pause()
	_refresh()


func _open_menu() -> void:
	if menu_view != null or not _encounter.is_empty() or book_view != null:
		return
	var catalog: GameplayData = null
	if _resources != null:
		catalog = _resources.call("load_gameplay")
	var quest: Variant = null
	if story != null and _resources != null and _resources.has_method("quest_label"):
		quest = _resources.call("quest_label", story.progress.quest)
	if not quest is String:
		quest = "【事件提示资源缺失或尚未接通；未替换任务文本】"
	if _cached_menu_view != null:
		menu_view = _cached_menu_view
		_cached_menu_view = null
		menu_view.process_mode = Node.PROCESS_MODE_INHERIT
		menu_view.prepare_reopen()
	else:
		menu_view = MenuScene.instantiate()
		menu_view.z_index = 250
		add_child(menu_view)
		menu_view.close_requested.connect(_close_menu)
		menu_view.title_requested.connect(_menu_title_requested)
		menu_view.shared_page_requested.connect(_menu_shared_page_requested)
		menu_view.save_requested.connect(_menu_save_requested)
		menu_view.progress_changed.connect(_menu_progress_changed)
		menu_view.touch_key_pressed.connect(_menu_touch_key_pressed)
		menu_view.mastery_change_requested.connect(_menu_mastery_change_requested)
	menu_view.option_save_blocked = save_blocked()
	var progress := {}
	var quest_count := 0
	if story != null:
		progress = story.progress.duplicate(true)
		quest_count = story.main_quest_count()
	menu_view.bind(progress, catalog, quest, quest_count)
	menu_view.show()
	menu_open = true
	menu_view.set_touch_key(_touch_key)
	if catalog == null:
		_menu_notice("游戏数值目录缺失；菜单没有生成替代数值。")
	else:
		_menu_notice("")
	_refresh()


func _menu_title_requested() -> void:
	if focused and menu_open:
		title_requested.emit()


func _menu_shared_page_requested(page: int) -> void:
	if focused and menu_open:
		shared_page_requested.emit(page)


func _menu_touch_key_pressed(key: int) -> void:
	_touch_key = key


## 第 7 组 16 的页面：原生 `Ball_stdUse` 扣道具后 `SetNext(CHARACTER_SELECT_17)`，
## 选完回 FIELD；本工程复用初始流派页，只把结果写进 `preferredMastery`。
func _menu_mastery_change_requested() -> void:
	if not menu_open or menu_view == null or story == null:
		return
	_close_menu()
	_mastery_stage = Story.MasteryStage.MASTERY
	var parameter: Variant = story.progress.get("parameter")
	var choice := 0
	if parameter is Dictionary:
		choice = int(parameter.get("preferredMastery", 0))
	if not _mastery_view.present(_mastery_names(Story.mastery_species_choices()), choice):
		_mastery_item_active = false
		push_error("原流派选择无法显示：%s" % _mastery_view.last_error)
		return
	_mastery_item_active = true
	_refresh()


func _close_menu() -> void:
	if menu_view != null:
		if menu_view.can_reuse_after_close():
			menu_view.process_mode = Node.PROCESS_MODE_DISABLED
			_cached_menu_view = menu_view
		else:
			remove_child(menu_view)
			menu_view.queue_free()
		menu_view = null
	menu_open = false
	_restore_field_pause()
	_sync_actors()
	_refresh()


func _menu_notice(message: String) -> void:
	note = message
	if menu_view != null:
		menu_view.notice = message
		menu_view._render_content()
	_refresh()


func _menu_save_requested(_progress: Dictionary) -> void:
	if not focused or not menu_open or battle_view != null or not _encounter.is_empty() or \
			not narration.is_empty() or not mastery.is_empty() or not _motions.is_empty() or \
			not dialogue.is_empty():
		menu_view.finish_save(ERR_BUSY)
		return
	# Never write the view's snapshot wholesale; the host owns the live checkpoint.
	# 两处手动保存均把实际写盘结果交回共享 save_view，不借 note／notice 传递状态。
	menu_view.finish_save(_commit_save())
	_refresh()


## 菜单副本经独立模块对照活进度后，宿主仍负责稳定性检查与提交。
func _menu_progress_changed(progress: Dictionary) -> void:
	if not menu_open or menu_view == null or story == null:
		return
	var operation: Dictionary = menu_view.take_progress_operation()
	var change := MenuProgressChange.new(story.progress, menu_view.gameplay_catalog)
	var candidate: Dictionary = {}
	var evaluation: Error = change.evaluate(progress, operation, candidate)
	if evaluation == ERR_BUG:
		menu_view.reject_progress_change()
		return
	if evaluation != OK or not focused or not dialogue.is_empty() or \
			not _motions.is_empty() or battle_view != null or story.stable_state().is_empty() or \
			not Story.validate_progress(candidate, int(story.progress.slot)):
		_reject_menu_progress()
		return
	# NET 购买必须走 Story 入手入口，保留入手效果及任务检查。
	if not operation.is_empty() and str(operation.get("kind", "")) == "network-buy":
		var bought: int = story.network_buy_item(int(operation.get("item_id", -1)),
			int(operation.get("count", 1)))
		if bought == RewardGrant.ItemStatus.ERROR:
			menu_view.reject_progress_change()
			return
		if bought == RewardGrant.ItemStatus.FULL:
			_reject_menu_progress()
			return
		if not _drain_effects():
			return
		return
	if str(operation.get("kind", "")) == "use":
		var member_index := int(operation.get("member", -1))
		if member_index >= 0 and member_index < story.progress.monsters.size() and \
				not Battle.record_awakened(story.progress.monsters[member_index]) and \
				Battle.record_awakened(candidate.monsters[member_index]):
			var member: Dictionary = candidate.monsters[member_index]
			story.progress = candidate.duplicate(true)
			RewardGrant.present_effects(change.gain_effects)
			_record_evolution(int(member.nativeArguments[0]), int(member.get("nickname", 0)))
			return
	story.progress = candidate.duplicate(true)
	RewardGrant.present_effects(change.gain_effects)


func _reject_menu_progress() -> void:
	menu_view.bind(story.progress.duplicate(true), menu_view.gameplay_catalog,
		menu_view.text_resource, story.main_quest_count())
	menu_view.reject_progress_change()
	_menu_notice("当前流程不稳定或菜单变更无效；没有改变原流程记录。")


## 原生 `GameCanvas_Link` 的野外、公会和剧情战共用 `Game_Ready_Battle_mRun/mPaint`：
## 战斗准备 15 帧后进入战斗，再由 `Battle_Ready` 淡出。野外战的 `-2` 在转场回调中建画面。
func _open_battle(id: int) -> void:
	if _encounter.is_empty():
		_begin_battle_transition(id)


## 公会战和剧情战先保留现场；抓帧与动画由共用战斗转场组件负责。
func _begin_battle_transition(id: int) -> void:
	_battle_id = id
	_encounter = {"stage": "capture", "battle_id": id}
	_clear_walk_input()
	_sync_actors()
	_refresh()
	call_deferred("_capture_battle_transition")


func _capture_battle_transition() -> void:
	if _encounter.get("stage") != "capture":
		return
	_create_encounter_view()
	encounter_view.capture(_world_viewport.canvas_transform.origin + _point(_actor(0)))


func _create_battle_view(id: int) -> void:
	_battle_id = id
	# 战斗画布一开就换战斗曲（`GameCanvas_mdaPlay:84-92`）：普通战 108、公会战 109。
	music_requested.emit(story.battle_music_id(guild_battle_kind != 0))
	# 敌方 3 只在开战前补进预读队列并一次读完；队内 3 只已由 `start_slot` 排过。
	# `battle_view.start()` 的 `_load_action` 对没读过的物种要同步 `load()` ANI 场景
	# （冷缓存 12～15 ms／只，见 `wiki\battle\battle-performance-notes.md`）。
	if story != null and story.combat != null:
		story.combat.evolution_requested.connect(_record_evolution)
		_queue_battle_animations(story.combat.balls)
		_flush_battle_warmup()
	battle_view = BattleScene.instantiate()
	battle_view.z_index = 300
	battle_view.continue_after_defeat = story._pending.get("kind") == "battle" and \
		story._battle._post_battle_trigger() == Story.Trigger.BATTLE_RETURNED_ALT
	# 原生 `Evt_stdSET(3, 物种)`：事件等待触发器 3 时，击杀对应物种会掉它的条件物品。
	battle_view.event_drop = story.event_drop_for
	add_child(battle_view)
	BigScenes.enter_battle(battle_view)
	# `BigScenes` 收野外画布时会把同级的转场层一起藏掉；转场层还要播 `Battle_Ready`
	# 那 5 帧黑幕淡出，所以在它上面重新打开（z 320 仍高于战斗界面）。
	if encounter_view != null:
		encounter_view.visible = true
	battle_view.completed.connect(_battle_completed)
	battle_view.abandoned.connect(_battle_abandoned)
	battle_view.title_requested.connect(_battle_title_requested)
	battle_view.settlement_ready.connect(_battle_settlement_ready)
	battle_view.effect_requested.connect(effect_requested.emit)
	battle_view.exclusive_effect_requested.connect(exclusive_effect_requested.emit)
	battle_view.audio_stop_requested.connect(audio_stop_requested.emit)
	battle_view.battle_music_requested.connect(_resume_battle_music)
	# 只接当前战斗子树的共享组件，避免把野外组件重复连接。
	var battle_indicator: BagFullIndicator
	for node: Node in get_tree().get_nodes_in_group(BagFullIndicator.GROUP):
		if not battle_view.is_ancestor_of(node):
			continue
		if battle_indicator != null:
			push_error("战斗场景包含多个满袋警示组件")
			return
		battle_indicator = node as BagFullIndicator
	if battle_indicator == null:
		push_error("战斗场景缺少满袋警示组件")
		return
	story.item_inventory().full_changed.connect(battle_indicator.present)
	battle_indicator.present(story.item_inventory().is_full())
	# 原生战斗态一套 `height − 51`（`0x788B` 掩码外的状态）；在 `start()` 之前切，战斗内第一条提示就落在基线。
	battle_view.start(story.combat, _resources, _assets, story.progress, story.consume_item,
		_battle_capture_monster)


## GameCanvas_mdaPlay 在 CAPTURE_ACTION 切回 POSITION 后重新选择本场战斗曲。
func _resume_battle_music() -> void:
	music_requested.emit(story.battle_music_id(guild_battle_kind != 0))


func _battle_capture_monster(record: Dictionary) -> MonsterAcquisition.Outcome:
	var outcome: MonsterAcquisition.Outcome = story.capture_monster(record)
	if outcome == MonsterAcquisition.Outcome.OBTAINED:
		_drain_effects()
	return outcome


func _battle_completed(outcome: Dictionary) -> void:
	if story.combat == null or story.combat.result == null:
		push_error("战斗尚未产生真实终局；未释放原战斗门。")
		return
	if _battle_id == -2:
		var rank_notice := ""
		var island_victory: bool = story.combat.result == "won" and guild_battle_kind == 0 and \
			story.on_island_map()
		var island_map := int(story.progress["mapId"])
		var settled: Variant = outcome.get("settlement")
		if story.combat.result == "lost":
			# 原生状态 28 DIE → `Battle_Die_mRun` 的确认段调用 Game_out()，
			# 非联网战斗走 `EFC_mainSetNEXT(CANVAS_PRIME, 10)`：直接回标题，不回到地图。
			# 复活道具已经在使用时扣除。
			_back_to_title()
			return
		if settled == null or not settled.applied:
			story.combat.commit_party_vitals(guild_battle_kind != 0)
			_apply_settlement(outcome)
		# 原生 `Battle_Win_mRun` 只对 `kind == 3` 结算名次（`guild_code > 1` 时自减）。
		if guild_battle_kind != 0:
			var previous_rank := Story.guild_code(story.progress)
			var ranked := GuildBattle.apply_win(story.progress, guild_battle_kind)
			if ranked.is_empty():
				return
			if ranked.changed:
				rank_notice = _guild_rank_notice(previous_rank, int(ranked.code))
		guild_battle_kind = 0
		_return_from_wild_battle()
		if not rank_notice.is_empty():
			note = rank_notice
		if island_victory:
			island_progress_requested.emit(island_map)
		return
	_close_battle()
	# 剧情战收尾兜底：转场层若还在先拆掉，再清 `_encounter`、交回暂停，
	# `story.complete_battle()` 里的 `pump()` 才能继续战后事件。
	if encounter_view != null:
		remove_child(encounter_view)
		encounter_view.queue_free()
		encounter_view = null
	_encounter.clear()
	_restore_field_pause()
	if _pending_evolutions > 0:
		_deferred_battle_outcome = outcome
		return
	_finish_story_battle(outcome)


## 原版公会挑战胜利时，跨档显示新称号，否则显示排名上升。
func _guild_rank_notice(previous_rank: int, current_rank: int) -> String:
	if MenuModel.guild_grade(previous_rank) == MenuModel.guild_grade(current_rank):
		return _assets.text_message(Msg.SOURCE, Msg.Id.GUILD_RANK_UP)
	return _assets.text_message(Msg.SOURCE, Msg.Id.GUILD_GRADE_UP_PREFIX) + \
		_assets.text_message(Msg.SOURCE, Msg.Id.GUILD_TITLE_FIRST + \
			MenuModel.guild_grade(current_rank)) + \
		_assets.text_message(Msg.SOURCE, Msg.Id.GUILD_GRADE_UP_SUFFIX)


func _finish_story_battle(outcome: Dictionary) -> void:
	var island_victory: bool = story.combat != null and story.combat.result == "won" and \
		story.on_island_map()
	var island_map := int(story.progress["mapId"])
	if not story.complete_battle(_battle_id, outcome.get("settlement")):
		push_error("剧情战结算未能完成，进度未能继续。")
		return
	if not _drain_effects():
		return
	# `game-over`（原事件战败北：`Game_out()`）已经把 `story.combat` 置空并回了标题，没有场景可刷。
	if story.combat != null:
		# 回野外画布（原生 GameCanvas 状态 1）：战斗曲换回事件曲或本图默认曲。
		music_requested.emit(story.current_music_id())
		_refresh()
	if island_victory:
		island_progress_requested.emit(island_map)


func _record_evolution(species: int, nickname: int) -> void:
	_pending_evolutions += 1
	evolution_requested.emit(species, nickname)


func evolution_finished() -> void:
	_pending_evolutions -= 1


func resume_after_evolutions() -> void:
	if _pending_evolutions != 0 or _deferred_battle_outcome.is_empty():
		return
	var outcome := _deferred_battle_outcome
	_deferred_battle_outcome = {}
	_finish_story_battle(outcome)


## 原生 `Game_out()`：非联网战斗的两条路（败北、系统菜单主菜单「是」）都回标题
## （`EFC_mainSetNEXT(CANVAS_PRIME, PRIME_STATE_TITLE)`），不返回地图、不结算、不发奖励；
## 存档文件没有被写过，读档即可回到战前。
func _back_to_title() -> void:
	_close_battle()
	story.combat = null
	_encounter.clear()
	_battle_id = -1
	_clear_walk_input()
	title_requested.emit()


## 结算窗口打开后一次性写回进度；离场路径仅处理没有视图的结算。
func _apply_settlement(outcome: Dictionary) -> void:
	var settlement: Variant = outcome.get("settlement")
	if settlement == null or story == null or story.progress.is_empty():
		return
	if not settlement.evolution_requested.is_connected(_record_evolution):
		settlement.evolution_requested.connect(_record_evolution)
	# 掉落走故事层唯一的背包规则（原生 `Item_stdAddEx`），入包提示与任务进度在本结算内进栈。
	var report: Dictionary = story.apply_battle_settlement(settlement)
	if not _drain_effects():
		return
	var full: Array = report.get("full", [])
	if not full.is_empty():
		note = "背包已满：%d 件道具未入包" % full.size()


## 窗口完成打开时发奖；数字展示和确认离场不再发放。
func _battle_settlement_ready(settlement: RefCounted) -> void:
	if settlement == null or settlement.applied or story == null or story.progress.is_empty():
		return
	story.combat.commit_party_vitals(guild_battle_kind != 0)
	_apply_settlement({"settlement": settlement})


## 逃跑／放弃／逃生战边界：道具和捕获个体已在战斗内写入内存存档。
func _battle_abandoned(_outcome: Dictionary) -> void:
	if _battle_id == -2:
		story.combat.commit_party_vitals()
		_return_from_wild_battle()
		return
	push_error("原战斗视图到达未迁移边界；未跳过战斗或发放奖励。")
	_close_battle()
	_refresh()


## 系统菜单主菜单的「是」：原生 `Battle_MainMenu_mRun` 返回码 1 → `Game_out()` →
## `EFC_mainSetNEXT(CANVAS_PRIME, PRIME_STATE_TITLE)`。与「逃跑／放弃」（`_battle_abandoned` 回地图）
## 不同，这条不回地图、不结算、不写存档，直接交给启动层回标题（`wiki\battle\battle-exit.md`）。
## 捕获个体和道具已在战斗内写入内存存档。
func _battle_title_requested(_outcome: Dictionary) -> void:
	_back_to_title()


func _return_from_wild_battle() -> void:
	_close_battle()
	# 战斗阵亡写回的是 0 HP；回野外画布（原生 `FieldCanvas_load`）时恢复成 1 HP。
	story.restore_downed_monsters()
	story.combat = null
	_encounter.clear()
	_battle_id = -1
	_restore_field_pause()
	_clear_walk_input()
	# 回图时的曲目：事件曲还在播就恢复它，否则回本图默认曲（`GameCanvas_mdaPlay:110`）。
	music_requested.emit(story.current_music_id())
	_refresh()


func _close_battle() -> void:
	if battle_view != null:
		remove_child(battle_view)
		battle_view.queue_free()
		battle_view = null
	BigScenes.enter_field(self)



## 宝箱事务期间连经验加成计时也冻结，保证活现场与已保存的预演快照一致。
func set_island_box_pending(value: bool) -> void:
	_island_box_transaction_pending = value
	set_focused(not value)


func island_progress_snapshot(saved: Dictionary) -> Dictionary:
	# 原生战后联网回执会调用 Game_saveSAVE，即使脚本战斗的事件仍在继续；
	# 与 opcode 34 的自动保存一样，复制现场进度，不套手动存档的稳定状态门。
	var live: Dictionary = story.progress.duplicate(true)
	for actor: Dictionary in live.actors:
		actor.erase("wild")
	return Story.with_saved_location(live, saved)


func finish_island_progress(points: int) -> void:
	story.progress["parameter"]["standardProgressPoints"] = points


## 野外输入层开关；经验加成计时仍按原有规则推进。
func set_focused(value: bool) -> void:
	focused = value
	_actors.set_monster_running(value and not menu_open and not book_open and not save_open and not service_open() and
		battle_view == null and _encounter.is_empty())
	if not value:
		release_input()
	if story != null:
		story.paused = _field_paused()
	var view_process_mode := Node.PROCESS_MODE_DISABLED
	if value:
		view_process_mode = Node.PROCESS_MODE_INHERIT
	if _story_camera != null:
		_story_camera.process_mode = view_process_mode
	if _camera_pan_actor != null:
		_camera_pan_actor.set_motion_paused(not value)
	if encounter_view != null:
		encounter_view.process_mode = view_process_mode
	if battle_view != null:
		battle_view.process_mode = view_process_mode
	if menu_view != null:
		menu_view.process_mode = view_process_mode
	if book_view != null:
		book_view.process_mode = view_process_mode


## 失焦时按键／手指的抬起事件不会再来：松开正在走的格与触摸，别让英雄从失焦那刻一直走。
## 这不是暂停：野外继续推进，只是不再有「按住」的输入。
func release_input() -> void:
	_clear_walk_input()


## 把物理按键分派给当前持有输入的视图：战斗 → 菜单 → 对话 → 地图。
## 切页不等于松开，按键释放由 Main 统一处理。
func press(key: int) -> void:
	if BusyOverlay.is_active():
		return
	if not focused or (not _encounter.is_empty() and _encounter.stage != "battle"):
		return
	if not story_choice.is_empty():
		_story_choice_view.handle_key(key)
		return
	if service_page != ServicePage.NONE:
		# `FieldCanvas_mKeyPressed` 只把按键交给当前页的 `key_pressed_callback_address`：
		# 按 `SERVICE_PAGES` 取该页的按键映射与当前视图（子页优先），该页不认的键直接丢弃。
		# 各页原生出处：公会 `Field_Guild_List_mKeyPressed`／
		# `Field_Guild_Info_Detail_mKeyPressed`、商店 `Field_Item_List_mKeyPressed`／
		# `Field_Item_Buy_mKeyPressed`／`Field_Item_Sell_mKeyPressed`、任务 `Qst_chtKeyPress`／
		# `Battle_Win_mKeyPressed`、旅店 `Field_Inn_mKeyPressed`、飞艇
		# `Field_Warp1_mKeyPressed`／`Field_Warp2_mKeyPressed`、精灵
		# `Game_Monster_List_mKeyPressed`／`Game_Monster_Mix_mKeyPressed`／
		# `Game_Monster_Enchant_mKeyPressed`。
		var route: Dictionary = SERVICE_PAGES[service_page]
		var key_name := str(route.key_map.get(key, ""))
		var page: Control = _service_page_view(service_page)
		if page != null and not key_name.is_empty():
			page.call("handle_key", key_name)
		return
	if save_open:
		# 原生 `Field_Save_mKeyPressed`：只有确认（-5）与返回（-16）在第三段生效。
		var save_keys := {KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter", KEY_SPACE: "Space",
			KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Escape"}
		if save_keys.has(key):
			_save_view.press(save_keys[key])
		return
	if not narration.is_empty():
		# 原生 `Evt_stdKEY:51-55`：字幕步骤只接受键码 35（确定），其它键一律吞掉、不推进；
		# 确定键直接置 `+10` = 1，下一帧 `Evt_stdPROC:168-171` 调 `Evt_scrFINAL` 清场并结束整条指令。
		if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			_narration_view.finish()
			_advance_narration()
			_refresh()
		return
	if _mastery_item_active or not mastery.is_empty():
		if _starter_active():
			# 状态 16 是图鉴页实例：四方向、OK 与 CLR 都在页内按 `Game_Book_Monster_mKeyPressed`
			# 分派（含确认框的翻项与关框）。
			var starter_keys := {KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter", KEY_SPACE: "Space",
				KEY_UP: "ArrowUp", KEY_DOWN: "ArrowDown", KEY_LEFT: "ArrowLeft",
				KEY_RIGHT: "ArrowRight", KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Escape"}
			if starter_keys.has(key):
				_starter_view.handle_key(starter_keys[key])
		else:
			if _mastery_view.handle_key(key):
				_refresh()
				return
			match key:
				KEY_LEFT:
					_mastery_view.move(-1)
				KEY_RIGHT:
					_mastery_view.move(1)
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					submit_mastery()
		_refresh()
		return
	if world_map_view != null:
		# 原生 Field_MiniMap_mKeyPressed 把按键交给 Map_worldKEY，-16／35 退出；方向键平移。
		var map_keys := {KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter", KEY_SPACE: "Space",
			KEY_LEFT: "ArrowLeft", KEY_RIGHT: "ArrowRight", KEY_UP: "ArrowUp",
			KEY_DOWN: "ArrowDown", KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Escape"}
		if map_keys.has(key):
			world_map_view.handle_key(map_keys[key])
		return
	if battle_view != null:
		var keys := {KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter", KEY_SPACE: "Space",
			KEY_LEFT: "ArrowLeft", KEY_RIGHT: "ArrowRight", KEY_UP: "ArrowUp",
			KEY_DOWN: "ArrowDown", KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Escape"}
		if keys.has(key):
			battle_view.press(keys[key])
		return
	if book_view != null:
		var book_keys := {KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter", KEY_SPACE: "Space",
			KEY_LEFT: "ArrowLeft", KEY_RIGHT: "ArrowRight", KEY_UP: "ArrowUp",
			KEY_DOWN: "ArrowDown", KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Escape"}
		if book_keys.has(key):
			book_view.press(book_keys[key])
		return
	if menu_open:
		var keys := {KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter", KEY_SPACE: "Space",
			KEY_LEFT: "ArrowLeft", KEY_RIGHT: "ArrowRight", KEY_UP: "ArrowUp",
			KEY_DOWN: "ArrowDown", KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Escape"}
		if keys.has(key):
			menu_view.press(keys[key])
	elif not dialogue.is_empty():
		if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			confirm_dialogue()
		elif key in [KEY_ESCAPE, KEY_BACKSPACE]:
			cancel_dialogue()
	elif _warp_input_locked():
		return
	elif key == KEY_ESCAPE:
		_open_menu()
	elif false:
		return
	elif key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		# 原生 `Field_Basic_mKeyPressed`：先看对话目标，再 `Object_objHIT` 找面前的可交互物件。
		# 键盘的 OK 与触控 OK 走同一条：NPC 没命中就试地图物件（宝箱／矿石／树／发光石）。
		if not interact_npc():
			interact_map_object()
	else:
		if DIRECTION_KEYS.has(key):
			_begin_walk(DIRECTION_KEYS[key])
	_refresh()


## 把模型状态同步到视图；只在真正需要时重建，不改动编辑器里的固定布局。
func _refresh() -> void:
	_sync_story_npc_prompt()
	if _chat_view == null:
		return
	# 头顶与小地图的任务图标都读 actor 上的 `quest_status`（原生 `Qst_icoSET` 在任务页确认、
	# 事件推进、计数达标时刷新），所以每次刷新界面状态都重算一次。
	_sync_quest_icons()
	var style := _field_touch_style()
	_touch_view.present(_field_touch_style(true), _touch_key)
	_hero_summary.visible = style != 0
	_bag_full_hud.visible = style != 0
	_sync_exp_bonus_hud(style)
	_minimap.visible = style != 0 and world_map_view == null
	if style != 0:
		_hero_summary.present(story.progress.parameter)
		_minimap.present(story.progress.actors, story.progress.warpEnabled,
			_world_viewport.canvas_transform.origin + _point(_actor(0)))
	if style == 0:
		_clear_walk_input()
	_chat_view.visible = not menu_open and not book_open and not save_open and not service_open() and \
		not dialogue.is_empty()
	if false:
		_actors.set_dialogue_speaker(-1)
	elif not dialogue.is_empty():
		var record: Dictionary = dialogue.records[dialogue_index]
		_actors.set_dialogue_speaker(int(record.get("portrait_id", 999)))
		_chat_view.present_record(record, _speaker_name(int(record.get("portrait_id", 999))),
			dialogue_index)
	else:
		_actors.set_dialogue_speaker(-1)
		_chat_view.clear_dialogue()


## 字幕结束（`Evt_scrFINAL`）后事件才继续下一条记录：自然放完与确定键两条路都先把视图置 `finished()`，
## `Evt_stdPROC:168-171` 只在 `+10 = 1` 时才调 `Evt_scrFINAL` 清场。
func _advance_narration() -> void:
	if narration.is_empty() or not _narration_view.finished():
		return
	var id := int(narration.get("id", -1))
	if not story.complete_effect(id):
		push_error("原叙事字幕结束未能完成对应剧情门。")
		return
	narration = {}
	_narration_view.clear()
	if not _drain_effects():
		return
	_refresh()


## 流派／初始精灵选择的提交入口：宿主的键盘确定（`press()` 的 OK 分支）与两个确认框的触控「是」
## （`mastery_view._choose`／`book_monster._choose`，原生 `Menu_win_Box2_DrawSelect:90` 的 −5）
## 都走这里，视图不再直调私有实现。一级确认框收拢期间（已选「否」）不提交。
func submit_mastery() -> void:
	if _mastery_item_active:
		_submit_mastery_item()
		return
	if not _starter_active() and _mastery_view != null and _mastery_view.confirm_closing():
		return
	_complete_mastery()


## 第 7 组 16 的确认：页面已由 `_menu_mastery_change_requested` 打开，道具在菜单侧已扣。
## 原生 `Game_Character_Select_mKeyPressed:64-65` 选完回 FIELD；这里只落 `preferredMastery`。
func _submit_mastery_item() -> void:
	var index: int = _mastery_view.selected()
	var parameter: Variant = null
	if story != null:
		parameter = story.progress.get("parameter")
	if index < 0 or index >= Story.mastery_species_choices().size() or not parameter is Dictionary:
		push_error("流派选择结果无法写回存档参数")
		return
	parameter["preferredMastery"] = index
	_mastery_item_active = false
	_mastery_view.clear()
	_restore_field_pause()
	_refresh()


## 选择确认：一级把流派写进 `progress.parameter.preferredMastery` 后换发二级页的同一条事件门
## （原生 `GameCanvas_SetNext(GAME_STATE_BOOK_MONSTER_16, 流派)`，窗由新页自己开）；
## 二级把选中的那只连同两只同伴入队后放行事件。
func _complete_mastery() -> void:
	if mastery.is_empty():
		return
	var id := int(mastery.get("id", -1))
	# 二极页的光标是 24 格里的一格，`complete_mastery` 要的是五只候选里的序号。
	var index: int
	if _starter_active():
		index = _starter_view.starter_choice()
	else:
		index = _mastery_view.selected()
	if index < 0:
		return
	if not story.complete_mastery(id, index):
		push_error("原流派选择结果未能写回事件门。")
		return
	mastery = {}
	if not _drain_effects():
		return
	if mastery.is_empty():
		_clear_mastery_pages()
	_refresh()


## 状态 16 的 CLR（`Game_Book_Monster_mKeyPressed:128-132`）：回 `CHARACTER_SELECT_15`，
## 光标停在 `preferred_mastery_index`。原生是新状态自己开窗，所以一级页重播开窗动画。
func _return_starter() -> void:
	if mastery.is_empty():
		return
	if not story.return_mastery():
		push_error("初始精灵页未能返回对应剧情门。")
		return
	if not _mastery_view.present(_mastery_names(Story.mastery_species_choices()),
			int(story.progress["parameter"].get("preferredMastery", 0))):
		push_error("原流派选择无法显示：%s" % _mastery_view.last_error)
		return
	_starter_view.clear()
	_mastery_stage = Story.MasteryStage.MASTERY
	_refresh()


func _starter_active() -> bool:
	return not mastery.is_empty() and _mastery_stage == Story.MasteryStage.STARTER


## 状态 16：图鉴页的初始精灵形态（`Game_Book_Monster_init:12-35`）。候选物种在数值表里查不到时
## 返回 false——原生这时也画不出格内精灵。
func _present_starter(effect: Dictionary, catalog: GameplayData) -> bool:
	for entry: Variant in effect.species:
		if catalog.monster(int(entry)) == null:
			return false
	_starter_view.present_starter(_assets, catalog, int(effect.mastery), effect.species)
	return true


## 事件门结束后换回 FIELD，两级窗口都不再画。
func _clear_mastery_pages() -> void:
	_mastery_item_active = false
	_mastery_view.clear()
	_starter_view.clear()


## 图鉴页要的数值表：与其它页同一条 `resources.load_gameplay()`。
func _gameplay_catalog() -> GameplayData:
	if _resources == null or not _resources.has_method("load_gameplay"):
		return null
	var catalog: Variant = _resources.call("load_gameplay")
	if catalog is GameplayData:
		return catalog
	return null


## 流派候选名称由物种定义提供。
func _mastery_names(species: Array) -> Array[String]:
	var catalog := _gameplay_catalog()
	var names: Array[String] = []
	for id: Variant in species:
		var definition: MonsterDefinition = catalog.monster(int(id))
		names.append(definition.name_text(_assets))
	return names


## 原生 opcode 34：Evt_stdINIT 之后同一帧 Game_saveSAVE()。
func _on_story_choice_chosen(index: int) -> void:
	var effect_id: int = int(story_choice.get("id", -1))
	story_choice = {}
	if not story.complete_story_choice(effect_id, index):
		push_error("剧情选择未能完成对应等待。")
		return
	if _drain_effects():
		_refresh()


func _save_from_event(snapshot: Dictionary = {}) -> void:
	if _store == null:
		push_error("剧情自动存档没有可用存档槽；未写入替代存档。")
		return
	var state: Dictionary
	if not snapshot.is_empty():
		state = snapshot
	else:
		state = story.stable_state()
	if state.is_empty():
		push_error("剧情自动存档没有稳定快照；未写入存档。")
		return
	var error: int = _persist_state(state, not Story.is_island_location(int(state["mapId"])))
	if error != OK:
		push_error("剧情自动存档失败：%s；原存档保留。" % error_string(error))


func _speaker_name(portrait: int) -> String:
	if portrait < 0 or story == null or not story.map.get("info") is Dictionary:
		return "???"
	var bindings: Variant = story.map.info.get("npc_bindings", [])
	if not bindings is Array or portrait >= bindings.size():
		return "???"
	var binding: Variant = bindings[portrait]
	if not binding is Dictionary:
		return "???"
	var name: Variant = binding.get("name_text")
	if name is String and not name.is_empty():
		return name
	return "???"


func _exit_tree() -> void:
	Input.joy_connection_changed.disconnect(_on_joy_connection_changed)
	if story != null:
		if story._pending.get("kind") == "timeline":
			_story_performance_host.cancel_segment(int(story._pending.get("id", -1)))
		story.dispose()
