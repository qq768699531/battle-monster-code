# 目录结构

目标按三个职责块划分：`engine/` 保存可复用的引擎机制，`game/` 保存本作的游戏逻辑但不承载引擎逻辑，
`content/` 只保存游戏数据与内容设计。游戏逻辑通过引擎接口消费内容数据；引擎不反向依赖游戏逻辑或具体内容。
当前仍在逐步拆分；下表描述物理目录现状，不代表职责边界已经完成。
现存混放包括 `engine/data/story/` 中的本作剧情规则，以及
`content/quests/quest_set/` 的加载脚本和 `content/audio/` 的播放管理器；后续按实际职责归入游戏逻辑或引擎块。

```text
engine/          引擎块：跨游戏复用的通用机制与能力
  ui/            通用控件：窗框、数字、标签、触控、消息栈、主题…
  data/          装载与索引、存档、剧情运行时、事件表结构、地图及效果规则、任务规则、图鉴记录、经验与属性成长、道具分类
  anim/          ANI 播放器：monster_animation、ani_action、ani_back_buffer

game/            游戏逻辑块：本作规则与流程（每个模块内部按子域分组）
  battle/        combat（逻辑与数据）／presentation（画面与表现）／field（战场场景）
  field/         runtime／map／quests／guild／shops／dialogue／encounters／monsters／actors／network
  menu/          screen／book／item／party／status／quest／world_map／options／network
  prime/         entry／startup／title／network／settings／slots／pages／ui／data
  growth/        怪物养成规则：属性、成长、合成、合成表

content/         游戏数据块：游戏数据与内容设计，不承载运行逻辑
  actors/        hero／npc／portrait（每个对象一个目录：场景 + 图集）
  monsters/      mon1／mon2（怪物 ANI 场景与定义）／b_effect／b_icon／b_icon2
  audio/         audio_manager 与 ogg 音频
  quests/        任务定义、任务文本、事件任务文本与内容加载器
  events/        具体事件脚本
  sprites/       精灵帧索引与原点数据
  gameplay_tables/  具体道具、被动、遭遇、脚本战斗、战斗物种动作、掉落与合成表
  maps/          地图、地形和图层资源（每个地图一个目录）
  text_tables/   文本结构、来源索引与翻译正文
  world_map/     世界地图节点数据
  resource_catalog/  资源目录的内容组装场景

tests/           GUT 用例与测试脚本
tools/           自有工具（资源轮廓、本地服务），带 .gdignore 不被引擎扫描
docs/            文档：结构、资源约定、wiki、对账记录
addons/          GUT 9.7.1（vendored，MIT）
```

任务拆分的当前边界：`engine/data/quests/` 包含任务表结构、任务槽与完成类型规则，
`engine/data/item_kind/` 定义共享道具分类；`content/quests/quest_set/` 存放各任务的
具体条件、奖励、文本和事件旁白。野外运行时经资源目录调用内容侧加载器组装任务表，不直接依赖内容脚本；
资源目录的任务表与文本提供者、文本来源清单与翻译、文本结构表、精灵帧索引与原点、NPC 默认对白来源、玩法表路径、地图／音频／平台图像目录、世界地图表、默认事件表和动画场景路径提供者由
`content/resource_catalog/` 注入。
NPC 绑定记录由资源目录从内容侧演员目录单独加载，不属于 `GameplayData` 玩法表。
启动预载的扫描与分档规则位于 `engine/data/startup_preload/`，具体目录和扩展名由
`game/prime/entry/startup_preload_config.gd` 组装；地图目录仍由资源目录配置。
图鉴获得记录与物种编号规则位于 `engine/data/book_records/`，图鉴页面保留导航和战斗个体投影。
主角与流派的经验升级规则位于 `engine/data/experience_progress/`。
怪物记录的性格与 BRAIN 基础规则位于 `engine/data/monster_traits/`。
怪物记录的饱食度与心情上限位于 `engine/data/monster_state/`，战斗道具沿用同一处定义。
地图演员的通用朝向与基础动作状态位于 `engine/data/field_actor_state/`；
采矿、摇树等具体动作仍在游戏层。
地图地形和事件矩形的通行判定位于 `engine/data/map_collision/`，剧情和地图视图共用。
ANI 播放器只识别通用精灵镜像方向，战斗双方方向在游戏层映射。
地图与战斗的音乐资源号由内容音乐规则提供，剧情侧只根据地图组和战斗类型选曲。
未知岛地图范围、日界、货架和宝箱例外由 `content/gameplay_tables/island-rules.tres` 提供，
`StoryRules` 保留算法并读取资源目录注入的规则。
流派选择页的候选物种编号由 `content/resource_catalog/resource_catalog.tscn` 配置，
剧情层按列表顺序映射流派与图鉴类别。
属性球图标帧也由资源目录配置，消息栈和菜单模型共用同一映射。
默认强化剂的属性组定义号由资源目录提供，`MonsterGrowth` 保留通用选择与消耗规则。
任务与战斗共用的结果行和发奖节奏位于 `engine/data/reward_progress/`，各自负责奖励来源与写回。
剧情战斗适配器位于 `game/field/runtime/story_battle/`，由野外运行时注入剧情宿主；
剧情队伍恢复所需的建球能力也通过适配器提供。
战斗物种动作数据由资源目录配置路径，战斗系统按需加载；内容表保持生成物，
未进入生成表的物种技能特例也由内容目录配置。
合成判定数据及合成石编号／倍率由内容目录提供，生成表不再放在动画组件目录中。
战斗掉落索引表由内容目录提供；结算读取结构校验后的表并保留本场快照。
动态地图遭遇的权重数据由内容表提供，遭遇记录、权重校验、等级分档及抽取规则位于引擎数据层。
野怪携带的技能索引也由内容表提供，与战斗胜利掉落表分开维护。
室内和室外宝箱奖励由内容表提供，剧情通过世界资源接口读取并在抽取前校验。
任务页面及剧情交互仍在各自原位置，
其他系统及资源目录的其他内容依赖尚未完成拆分。

## 全局单例（autoload）

| 名字 | 资源 | 作用 |
| --- | --- | --- |
| AssetCatalog | content/resource_catalog/resource_catalog.tscn | 贴图/音频/数据/文本的唯一入口，组装引擎目录与内容提供者 |
| AudioManager | content/audio/audio_manager/audio_manager.tscn | 音频播放与总线 |
| NativeTouchFeedback | game/field/runtime/native_touch_feedback/native_touch_feedback.tscn | 触控反馈 |
| Messages | ngine/ui/message_stack/message_stack.tscn | 原生 Game_infoDraw 提示栈：全局浮层，任何脚本用 MessageStack.say* 静态入口推送，不再从主场景下发节点 |
| BigScenes | engine/ui/big_scene_manager/big_scene_manager.gd | 大型场景（菜单／野外／战斗）同一时刻只让一个渲染 |
| UiWindows | engine/ui/window_manager/ui_window_manager.gd | 窗口／确认框栈与背景层：同一宿主同一类只留一扇可见，半透明 + 模糊层挂在栈底窗层下面，见 [ui-windows.md](ui-windows.md) |

## 三条约定

1. **分层看依赖方向**：目标是内容依赖基础系统；基础系统通过接口接收内容，不直接依赖具体内容。
   这是目标而非已完全实现的保证：例如 `engine/data/story/` 和资源目录仍有跨层依赖；
   剧情宿主已通过注入连接游戏层战斗适配器，其他跨层引用仍需检查；
   修改前应检查实际引用，不要仅凭目录推断影响范围。
2. **模块内部再分一层子域**：一个子域放同一功能的若干对象目录（例如 `game/field/quests/` 下的
   `quest_complete`、`quest_detail`），不再把 40 多个目录平铺在一层。
3. **对象目录不拆**：`<对象>/` 里放它自己的 `.tscn`、`.gd`、`.tres`、`.webp`，方便整目录移动。
   子域名与对象名相同时不再套一层（如 `menu/party/party/` 收成 `menu/party/`），对象文件直接与同级对象目录并列。

## 与原版无关的内容不进这个仓库

原版解包材料、IDA 快照、格式解析器与取证 wiki 在独立的 decompile 仓库，见
[port-audit.md](port-audit.md)。
