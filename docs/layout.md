# 目录结构

目标按三个职责块划分：`engine/` 保存技术机制与运行基础设施，`game/` 保存本作规则、状态与流程，
`content/` 只保存游戏数据与内容设计。是否能跨游戏复用不是分层标准；本作特有的战斗、剧情、任务、
养成与遭遇规则仍属于游戏逻辑。游戏逻辑通过引擎接口消费内容数据；引擎不反向依赖游戏逻辑或具体内容。
当前仍在逐步拆分；下表描述物理目录现状，不代表职责边界已经完成。
边界判断：引擎提供抽象契约与技术机制，游戏逻辑在契约上实现本作规则，内容只提供声明式数据，
允许用 GDScript 声明数据、索引和资源路径映射。精灵定义脚本仅用 `_init()` 填写数据，
不添加玩法方法或运行时回调。具体接入规则见 [内容开发手册](content-development.md#新增精灵)。
物品编号与类别契约位于 `engine/data/item_kind/`；本作背包归属和堆叠规则位于 `game/inventory/item_inventory_rules/`。
`game/rewards/reward_grant/` 按物品编号和数量生成获得提示，并解析技能合成、精灵、金币与经验的提示样式。
`game/field/quests/quest_notice/` 组织任务接取、完成和进度提示；`engine/ui/message_stack/` 只负责通用文本解析、排槽和显示生命周期。

```text
engine/          引擎块：输入、界面、动画、资源访问、存档等技术机制与运行基础设施
  ui/            通用控件：窗框、数字、标签、触控、消息栈、主题…
  data/          装载与索引、存档等基础设施（现存游戏规则待迁入 game/）
  audio/         常驻音频播放与总线管理
  anim/          ANI 播放器：monster_animation、ani_action、ani_back_buffer

game/            游戏逻辑块：本作规则与流程（每个模块内部按子域分组）
  battle/        combat（逻辑与数据）／presentation（画面与表现）／field（战场场景）
  field/         runtime／map／quests／guild／shops／dialogue／encounters／monsters／actors／network
  menu/          screen／book／item／party／status／quest／world_map／options／network
  collection/    跨菜单与剧情共用的图鉴记录规则
  inventory/     本作背包归属与堆叠规则
  prime/         entry／startup／title／network／settings／slots／pages／ui／data
  growth/        怪物养成规则：属性、成长、合成、合成表
  monsters/      战斗、剧情与养成共用的怪物规则
  rewards/       战斗与任务共用的奖励进度规则
  save/          本作存档状态与容量规则

content/         游戏数据块：游戏数据与内容设计，不承载运行逻辑
  actors/        hero／npc／portrait（每个对象一个目录：场景 + 图集）
  monsters/      mon1／mon2（怪物 ANI 场景与定义）／b_effect／b_icon／b_icon2
  audio/         ogg 音频
  quests/        任务定义、任务文本与事件任务文本
  events/        具体事件脚本
  sprites/       精灵帧索引与原点数据
  gameplay_tables/  具体道具、被动、遭遇、脚本战斗、战斗物种动作、掉落、食谱、货架与合成表
  maps/          地图、地形和图层资源（每个地图一个目录）
  text_tables/   文本结构、来源索引与翻译正文
  world_map/     世界地图节点数据
  resource_catalog/  资源目录的内容组装场景

tests/           GUT 用例与测试脚本
tools/           自有工具（资源轮廓、兼容服务），带 .gdignore 不被引擎扫描
docs/            文档：结构、资源约定、wiki、对账记录
addons/          GUT 9.7.1（vendored，MIT）
```

剧情事件宿主与本作规则现位于 `game/field/runtime/story_runtime/`。
`engine/data/save_store/` 只负责槽位文件与原子写入，存档默认值、合法性和摘要由游戏层注入；
本作存档的物品、怪物和队伍状态访问及容量规则位于 `game/save/save_data/`。

任务模型、任务槽、完成类型与加载流程现位于 `game/field/quests/quest_rules/` 和
`game/field/quests/quest_set/`；`content/quests/quest_set/` 只保留具体条件、奖励数据、文本和事件旁白。
任务正文来源由任务数据组装定义，通用文本表只保存文本结构。
引擎资源目录通过通用 `Resource` 接口接收任务表，不依赖任务模型类；文本来源清单与翻译、文本结构表、
精灵帧索引与原点、NPC 默认对白来源、玩法表路径、地图／音频／平台图像目录、世界地图表、默认事件表和动画场景路径提供者由
`content/resource_catalog/` 注入。
NPC 绑定记录由资源目录从内容侧演员目录单独加载，不属于 `GameplayData` 玩法表。
启动预载的扫描与分档规则位于 `engine/data/startup_preload/`，具体目录和扩展名由
`game/prime/entry/startup_preload_config.gd` 组装；地图目录仍由资源目录配置。
图鉴记录与物种编号规则现位于 `game/collection/book_records/`；怪物状态常量现位于
`game/monsters/monster_state/`。
怪物性格与 BRAIN 规则现位于 `game/monsters/monster_traits/`。
怪物属性与成长阈值位于 `game/monsters/monster_attribute/`，资源目录通过注入校验器检查属性配置。
图鉴、战斗结算和市场共用的怪物图标锚点规则位于 `game/monsters/monster_icon_anchor/`。
捕获球编号位于 `game/inventory/capture_ball/`，战斗和背包规则共用；超级大理石的编号归道具效果规则。
网络商店的商品列表和购买规则位于 `game/menu/network/network_offers.gd`；菜单模型保留重放及兼容入口。
技能书合成的配方、费用和材料扣除位于 `game/menu/item/skill_book_mix/`；菜单模型保留重放及兼容入口。
伪道具分类位于 `game/inventory/item_inventory_rules/`，编号编码仍由引擎数据契约负责。
经验升级规则现位于 `game/growth/experience_progress/`，战斗与任务共用的奖励进度规则现位于
`game/rewards/reward_progress/`。
地图演员的朝向与基础动作状态现位于 `game/field/actors/field_actor_state/`；`engine/anim/` 只负责通用动画播放机制。
采矿、摇树等具体动作仍在游戏层。
地图地形和事件矩形的通行判定属于本作地图规则，位于 `game/field/map/map_collision/`；地图特效档位、
事件参数与动画映射位于 `game/field/map/map_effect_catalog/`。
地图场景元数据到世界数据的适配位于 `game/field/map/map_scene_reader/`，资源目录提供寻址与错误记录。
世界数据的地图、NPC、事件与对白契约校验位于 `game/field/world_resources/`。
原生文本结构的正文替换位于 `game/field/text/native_text_adapter/`，翻译与缓存仍由资源目录负责。
世界地图层划分、节点去重与显示范围位于 `game/field/map/world_map_rules/`。
ANI 播放器只识别通用精灵镜像方向，战斗双方方向在游戏层映射。
地图与战斗的音乐资源号由内容数据提供，选曲由 `game/field/runtime/story_runtime/story_music.gd` 实现，
配置资源及字段校验位于 `game/field/runtime/story_runtime/music_rules/`。
未知岛地图范围、日界、货架和宝箱例外由 `content/gameplay_tables/island-rules.tres` 提供，
规则资源与字段校验位于 `game/field/runtime/story_runtime/island_rules/`，剧情逻辑读取资源目录注入的数据执行。
线上岛编号的格式和校验位于 `game/prime/network/island_id/`。
流派选择页的候选物种编号由 `content/resource_catalog/resource_catalog.tscn` 配置，
游戏逻辑按列表顺序映射流派与图鉴类别。
属性球图标帧也由资源目录配置，奖励提示和菜单模型共用同一映射。
默认强化剂的属性组定义号由资源目录提供，`MonsterGrowth` 保留本作的选择与消耗规则。
剧情战斗适配器位于 `game/field/runtime/story_battle/`，由野外运行时注入剧情宿主；
剧情队伍恢复所需的建球能力也通过适配器提供。
战斗物种动作数据由资源目录配置路径，战斗系统按需加载；内容表保持生成物，
技能目标选择与冷却配置并入战斗物种表，由解包仓库的战斗物种导出器生成。
合成判定数据及合成石编号／倍率由内容目录提供；合成石配置与校验属于游戏层，生成判定表保持独立。
战斗掉落索引表由内容目录提供；结算读取结构校验后的表并保留本场快照。
动态地图遭遇的权重数据由内容表提供；遭遇记录结构仍作为引擎数据契约，
本作特有的权重校验、等级分档及动态抽取规则位于 `game/field/encounters/`。
野怪携带的技能索引也由内容表提供，与战斗胜利掉落表分开维护。
室内和室外宝箱奖励由内容表提供，校验位于 `game/field/treasure/box_drop_tables/`；
剧情通过世界资源接口读取并在抽取前校验。
任务页面及剧情交互仍在各自原位置，
其他系统及资源目录的其他内容依赖尚未完成拆分。

## 全局单例（autoload）

| 名字 | 资源 | 作用 |
| --- | --- | --- |
| AssetCatalog | content/resource_catalog/resource_catalog.tscn | 贴图/音频/数据/文本的唯一入口，组装引擎目录与内容提供者 |
| AudioManager | engine/audio/audio_manager/audio_manager.tscn | 音频播放与总线 |
| GamepadHints | engine/ui/gamepad_hints/gamepad_hints.tscn | 全局手柄操作提示；各页面提供动作文案，VIEW/BACK 切换显示，键鼠或触屏输入收起 |
| NativeTouchFeedback | game/field/runtime/native_touch_feedback/native_touch_feedback.tscn | 触控反馈 |
| Messages | ngine/ui/message_stack/message_stack.tscn | 原生 Game_infoDraw 提示栈：全局浮层，任何脚本用 MessageStack.say* 静态入口推送，不再从主场景下发节点 |
| BigScenes | engine/ui/big_scene_manager/big_scene_manager.gd | 大型场景（菜单／野外／战斗）同一时刻只让一个渲染 |
| UiWindows | engine/ui/window_manager/ui_window_manager.gd | 窗口／确认框栈与背景层：同一宿主同一类只留一扇可见，半透明 + 模糊层挂在栈底窗层下面，见 [ui-windows.md](ui-windows.md) |

## 三条约定

1. **分层看依赖方向**：目标是内容依赖基础系统；基础系统通过接口接收内容，不直接依赖具体内容。
   这是目标而非已完全实现的保证：资源目录仍有跨层依赖；
   剧情宿主已位于游戏层并通过注入连接战斗适配器，其他跨层引用仍需检查；
   修改前应检查实际引用，不要仅凭目录推断影响范围。
2. **模块内部再分一层子域**：一个子域放同一功能的若干对象目录（例如 `game/field/quests/` 下的
   `quest_complete`、`quest_detail`），不再把 40 多个目录平铺在一层。
3. **对象目录不拆**：`<对象>/` 里放它自己的 `.tscn`、`.gd`、`.tres`、`.webp`，方便整目录移动。
   子域名与对象名相同时不再套一层（如 `menu/party/party/` 收成 `menu/party/`），对象文件直接与同级对象目录并列。

## 渲染与流程

- 渲染只负责界面呈现，禁止在渲染过程中执行启动音乐等流程操作或其他危险操作，包括音频播放、网络请求、
  存档写入和场景切换。此类操作必须由状态转换、用户输入或动画事件等流程触发，不能由逐帧渲染触发。

## 场景组合与导出

- 全项目禁止场景继承：`.tscn` 不以其他场景实例作为根节点派生新场景。复用布局和功能时，
  使用普通根节点组合独立子场景；共享内容应由组件提供，不复制布局。
- 不在场景实例内部新增节点或覆盖内部节点属性，也不通过可编辑子节点绕过。页面差异通过组件根节点的
  导出属性、信号或公开方法配置；组件负责自己的内部节点。
- 组合场景中，`Control` 子场景的实例根节点锚点在二进制导出后可能归零，即使没有使用场景继承；
  不要依赖这些锚点确定实例尺寸。固定尺寸的组件应在场景中用偏移定义尺寸；需要自适应时，由容器布局
  或组件自身的接口负责尺寸，不在各页面重复补布局。导出包内须检查实例的实际位置和尺寸。
- 原因是二进制导出时，继承场景或实例内部的改动可能丢失，导致编辑器与导出版表现不同。
  保持文本资源转二进制的导出设置；涉及场景组合的改动应在导出资源包内实例化并验证。
- 此规则针对场景结构，不禁止 GDScript 脚本的 `extends` 继承。

## 动画与时钟

以下是所有开发贡献共用的规则，也适用于 AGENT 产生的改动：

- 演出时钟必须由场景中的 `AnimationPlayer`／`AnimationTree` 持有。禁止脚本独占演出时钟，也禁止同一演出使用第二套时钟。
- 固定关键帧、时长、帧序列、循环和演出事件声明在 `.tscn` 或场景引用的动画资源中；脚本只选择片段、绑定动态数据、消费轨道进度、方法轨和结束信号。
- 直接使用实际演出节点的播放器，不创建专用时钟组件，也不逐窗绑定替代播放器。播放器自行推进；逻辑层的状态读取不是另一套计时。
- 不得用 `delta` 累计、自增帧、`Timer`、`create_timer()` 或独立 `Tween` 复刻演出进度、寿命、相位或结束条件，不得累计时间后逐帧 `seek()`。动态端点和速度可以配置，指数衰减等曲线可以由轨道进度无状态计算。
- `MANUAL` 播放器可以由统一宿主转发 `delta`，但宿主不再累计另一份演出时间。整数步骤游标只能消费轨道已经跨过的步骤，不能自行推进时间。
- 暂停、恢复、重播和快进都操作同一个播放器；完成状态由真实方法轨或 `animation_finished` 驱动，不在脚本中模拟动画结束。
- 此规则不是要求整个游戏只有一个播放器。网络超时、输入重复、存档节流和纯游戏规则计时不属于演出时钟，可以保留独立定时。

## 与原版无关的内容不进这个仓库

原版解包材料、IDA 快照、格式解析器与取证 wiki 在独立的 decompile 仓库，见
[port-audit.md](port-audit.md)。
