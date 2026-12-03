# 目录与资源约定

> 2026-11-24 目录已按分层重构，整体结构见 [layout.md](layout.md)。本页下文若出现旧路径
>（`core/`、`actors/`、`battle/battle_view/` 这类），按“对象名不变、只换了上层目录”理解。

先按职责分为引擎、游戏逻辑和游戏数据三块，再按用途组织资源。脚本归 `engine/` 或 `game/`；
`content/` 只保存数据与内容设计。同一对象的数据资源可聚合在内容目录，但不因此把运行逻辑搬进内容目录：

```text
content/monsters/mon1/m_f_000/
  m_f_000.tscn      场景
  m_f_000.webp      该对象整张精灵图（无损 WebP）
game/field/shops/food_shop/
  food_shop.tscn    场景
  food_shop.gd      该场景的脚本
content/maps/m0/
  m0.tscn           地图场景（挂 `game/field/map/map.gd` 的 BattleMap 基类）
  t0_0.tscn         地形层
  m0_0.tres         TileSet（普通 Texture2D 引用，不能用 AtlasTexture）
  m0_0.webp         地图图层
engine/ui/number/
  number_default.tscn / number_top.tscn / number_small.tscn / number_compact.tscn
  ui_number.webp    数字图集，由预设场景自身持有
engine/ui/theme/
  ui_theme.tres     全局主题（字号、字体槽位）
  boutique-*.ttf    原版字体
```

## 顶层目录

| 目录 | 用途 |
| --- | --- |
| `engine/ui/` | 通用界面组件（窗框、数字、标签、消息栈、触控、主题等），每个目录内场景+脚本+图集同层 |
| `engine/data/` | 资源访问、索引、存档与数据契约（包括物品编号与类别契约） |
| `engine/anim/` | ANI 播放器：`monster_animation`、`ani_action`、`ani_back_buffer` |
| `engine/audio/` | 常驻音频播放管理与总线控制 |
| `game/{battle,field,menu,prime}/` | 玩法模块，模块内再按子域分组（`combat`、`map`、`quests`、`book`、`title`…） |
| `game/growth/` | 怪物养成规则：属性、成长、合成、合成表 |
| `game/monsters/` | 跨战斗、剧情与养成使用的怪物规则 |
| `game/rewards/` | 战斗与任务共用的奖励进度规则 |
| `game/collection/` | 图鉴获得记录及候选物种编号规则 |
| `game/inventory/` | 本作背包归属与堆叠规则 |
| `content/actors/` `content/monsters/` | 按对象/怪物组存放的角色、怪物 |
| `content/audio/` | 音频数据（本地 `ogg/`） |

`engine/` 与 `game/` 按职责区分，不以是否能跨游戏复用为标准：Godot/平台接入、输入、界面、动画播放、
资源访问和存档等技术机制归引擎；战斗、剧情、任务、养成等本作规则归游戏逻辑，即使多个玩法系统共用也不因此变成引擎能力。
保持抽象与实现分离：引擎定义契约和技术机制，游戏逻辑实现本作行为，内容只提供声明式数据，不承载脚本逻辑。

音频目录在 `content/resource_catalog/resource_catalog.tscn` 配置；资源目录首次读取后缓存音频编号和流。

脚本与场景同级：剧情运行时也按功能模块同目录组织（`game/field/runtime/story_runtime/story.gd`）。

## 入库范围

| 路径 | 入库 | 说明 |
| --- | --- | --- |
| `**/*.tscn` `**/*.gd` `**/*.tres` `**/*.gdshader` | 是 | 场景、脚本、数据表、着色器 |
| `**/*.webp` `**/*.ogg` `**/*.ttf` | 是 | 图集、音频与原版字体，随仓库提供 |
| `**/*.import` `**/*.uid` | 是 | 导入参数与资源 UID；官方要求入库，缓存是 `.godot/` |
| `**/*.png` `**/*.jpg` | 否 | 美术资源统一为无损 WebP，不再收 png/jpg |

## 精灵图约定

- **一个对象一张图集**：该对象的动画帧合并成 `<对象名>.webp`，网格排布、无损编码。
  （有损 WebP 重编码会让像素画掉色，最坏单通道差 218/255，必须 `lossless=True`。）
- 场景用 `AtlasTexture` 引用帧：`atlas` 指向图集，`region` 是该帧矩形；动画轨道
  `values` 从 `ExtResource` 换成 `SubResource`。
- **地图图层例外**：每层本来就是单帧整图，直接 `<对象名>.webp`，TileSet 用普通
  `Texture2D`——`AtlasTexture` 会让 Godot 拒绝创建任何 tile。
- 运行时按 id 取帧走组装场景配置的 `content/sprites/sprite_index.gd`：`对象/frame-NNN` → `[图集路径, 帧矩形]`，
  共 6,038 帧；`ResourceCatalog.load_sprite()` 据此切 `AtlasTexture`。
- 通用组件自带图集（如 `core/number/number_*.tscn`），其余场景实例化组件，而不是各自引用贴图。
- 动画 identity 到具体场景的映射由 `content/resource_catalog/animation_scene_paths.gd` 提供，
  在资源目录组装场景中注入；映射和动画数据会缓存，修改后需重启项目。

## 资源随仓库提供

贴图、音频与字体都已入库，克隆后导入一次即可运行，不需要另行准备资源：

```powershell
godot --headless --path . --import
```

字体的导入参数决定点阵字形，`engine/ui/theme/*.ttf.import` 的 `[params]` 必须随仓库走，
否则字会渲染成抗锯齿轮廓。参数见文末。

## 文本表

正文按来源前缀懒加载。`qst`/`evt` 由 `content/quests/quest_set/` 的切片合并，其余单文件与默认表在资源目录组装场景中登记；
启动只加载来源清单 `content/text_tables/text_sources.gd`（149 个 id，不含正文）：

| 来源前缀 | 文件 | 体量 |
| --- | --- | --- |
| `qst/` | `content/quests/quest_set/qN/text.tres`（55 条 `qstlist.fxt`）+ `qN/dialogue.tres`（17 条 `qstNNNN.cht`） | 55 + 17 条 |
| `evt/` | `content/quests/quest_set/eN/text.tres`（62 条 `evtlist.fxt`）+ `content/quests/quest_set/event_text.tres`（82 条 `evtNNNN.cht`） | 62 + 82 条 |
| `npc/` | `content/text_tables/npc.tres` | 27 条 / 14 KB |
| `common/` | `content/text_tables/common.tres` | 11 条 / 262 KB |
| `skt/` `ktf/` `lgt/` … | `content/text_tables/creature_names.tres` | 10 条 / 39 KB |

`QuestSet.build_text(prefix)` 在首次取用某前缀时把切片合并回一份 `TextTables`，
`ResourceCatalog.text_message(source, id)` 接口不变；翻译键仍是
`qst/qstlist.fxt:<任务号>`、`evt/evtlist.fxt:<事件任务号>`、`qst/qstNNNN.cht:组/记录`。
正文继续在 `content/text_tables/zh_CN.tres`，拆表时 149 条逐条比对 sha1 一致。

## quest_set：任务数据目录化

任务定义与任务文本按任务号拆到 `content/quests/quest_set/`，与 `map_set` 同构：

```text
content/quests/quest_set/
  event_text.tres         事件旁白
  qN/                     QuestTable 任务（N = 0–54）
    quest.tres            单条任务定义（QuestTable.entries 一条）
    text.tres             qst/qstlist.fxt 的第 N 条记录
    dialogue.tres         仅 N = 38–54：qst/qstNNNN.cht 对话结构
  eN/                     事件任务（N = 0–61，evt/evtlist.fxt 第 N 条）
    text.tres             evt/evtlist.fxt 的第 N 条记录
```

合并加载器 `game/field/quests/quest_set/quest_set.gd` 属于游戏逻辑，不放在内容目录。
`field_runtime` 不直接依赖 `QuestSet`，而是经资源目录调用
`QuestSet.load_table()` 合并 `qN/quest.tres`；`ResourceCatalog` 对 `qst`/`evt`
前缀调用同一提供者的 `QuestSet.build_text()`。
`event_text.tres` 只保留 82 条 `evtNNNN.cht` 事件旁白；`qst.tres`、`quests.tres` 已删除。

## 窗框图集的拆分

`ui_window.webp` 原本是 12 个控件区域混在一张图里，19 个场景各自用 AtlasTexture 裁不同区域。
现在按实际使用的区域拆开：

| 区域 | 去处 | 说明 |
| --- | --- | --- |
| 被多个场景使用 | `core/ui_parts/<name>/` | `gold_icon`、`plus_minus`、`tab_cell`、`stat_icon`、`party_heading`、`mix_marker`，每个目录内 `.webp` + `.tscn` + `.gd` |
| 只被一个场景使用 | 该场景同目录 | `status_header`、`empty_book`、`lock`、`quest_row`、`list_button`、`rarity_bar` |
| 窗框本体 | `core/window_frame/box4.webp`、`box2.webp` | 由 `window_frame.tscn` 持有 |

整张 `ui_window.webp` 已删除，不再有脚本从图集取帧：

- 运行时仍需要的 13 个原生帧裁成独立图片，放在 `core/window_frame/frames/window-NNN.webp`；
- 脚本改用 `ResourceCatalog.load_window_frame(N)` 取图，不再经过精灵 id；
- `core/sprite_index` 里 22 条 `common/ui_window/frame-NNN` 记录一并删除；
- `core/window_frame/slot/` 的四个 30×30 格底样式改为直接引用 `frames/window-016.webp`。

## 玩法数据表

`core/gameplay.tres`（322 KB，6 张表塞在一起）已按功能拆开，各自放到使用它的目录：

| 表 | 文件 | 记录数 | 体量 |
| --- | --- | --- | --- |
| `items` | `content/gameplay_tables/items.tres` | 367 | 125 KB |
| `monsters` | `content/monsters/` 对象资源 | 132 | 50 KB |
| `passives` | `content/gameplay_tables/passives.tres` | 168 | 26 KB |
| `encounters` | `content/gameplay_tables/encounters.tres` | 149 | 73 KB |
| `script_battles` | `content/gameplay_tables/script_battles.tres` | 98 | 32 KB |
| `npcs` | `content/actors/` 对象资源 | 52 | 8 KB |

战斗掉落索引表单独配置在 `content/gameplay_tables/battle-drop-tables.tres`，
由资源目录注入战斗结算，不属于 `GameplayData` 门面。
未知岛的地图范围、日界、货架分类与容量、强制缺失宝箱列表配置在
`content/gameplay_tables/island-rules.tres`，由 `ResourceCatalog` 校验后供剧情规则读取。

这些位置配置在 `content/resource_catalog/resource_catalog.tscn` 中；
`ResourceCatalog.load_gameplay_catalog()` 在首次访问时按配置拼回一个 `GameplayData` 门面对象并缓存，
所以 `catalog.monster(id)`、`catalog.item(id)` 等调用点与传入 `GameplayData` 的 40 多处签名都不用改。

## 数据表归属

内容数据集中在 `content/`，规则与读取机制分别由 `game/` 和 `engine/` 提供：

| 数据表 | 现在的位置 |
| --- | --- |
| 任务定义 / 任务文本 | `content/quests/quest_set/`（每任务一个 `qN/`） |
| 事件任务文本 / 事件旁白 | `content/quests/quest_set/eN/`、`content/quests/quest_set/event_text.tres` |
| NPC 文本 | `content/text_tables/npc.tres` |
| 通用文本 / 翻译 | `content/text_tables/common.tres`、`content/text_tables/zh_CN.tres` |
| 主题 | `engine/ui/native_label/ui_theme.tres` |
| 事件脚本表 | `content/events/event_scripts.tres` |
| 物品 / 被动 / 剧情战 / 遭遇 | `content/gameplay_tables/items.tres`、`passives.tres`、`script_battles.tres`、`encounters.tres` |
| 怪物定义 / 合成表 / 精灵原点 / 名称表 | `content/monsters/`、`content/gameplay_tables/monster-mix.tres`、`content/sprites/sprite-origins.tres`、`content/text_tables/creature_names.tres` |
| NPC 定义 | `content/actors/` |
| 食谱 / 商店 / 世界地图 | `content/gameplay_tables/food-recipes.tres`、`shops.tres`、`content/world_map/world-map.tres` |
| 音频总线布局 | `default_bus_layout.tres`（项目根目录） |

地图 TileSet（125 个）与地图场景、地形场景一起放在 `content/maps/mN/`，没有脚本——它们是编辑器资源，
给每个 TileSet 配一个脚本只会产生空壳。
地图目录在 `content/resource_catalog/resource_catalog.tscn` 配置；世界资源登记、地图读取和资源统计共用该目录。

## 逐对象资源（monsters）

132 个怪物对象各自放在它的动画目录里，和场景、图集同级：

```text
content/monsters/mon2/m_b_001_1/
  m_b_001_1.tres    MonsterDefinition
  m_b_001_1.tscn    ANI 场景
  m_b_001_1.webp    图集
```

`ResourceCatalog` 递归扫描配置的 `res://content/monsters` 收集这些对象并按 `id` 排序，
由 `catalog.monster(id)` 查询。

## 被动表（passives）不拆

`PassiveDefinition` 是被动技能的效果数值（`base` / `effect` / `increment`，效果编号 0–65），
不是图标也不是逐个对象，没有对应的场景。因此它保持为一张表：

```text
content/gameplay_tables/passives.tres
```

NPC 表（52 条 `NpcDefinition`）仍是一个对象一个文件；记录类型与具体记录都位于
`content/actors/`：

```text
content/actors/{hero,npc}/<角色>/<id>.tres
```

## battle 的模块划分

`battle/` 只是分类层，不放文件；里面的每个模块各自一个目录：

```text
battle/
  combat/                 战斗主场景与战斗逻辑；物种动作表位于 content/gameplay_tables/
  passives/               被动模块：passives.gd + passives.tscn + passives.tres
engine/data/passive_definition/
                         被动记录结构，由引擎侧玩法数据与内容表共用
engine/data/item_definition/
                         道具记录结构及规范名称文本源选择
engine/data/monster_definition/
                         物种记录结构与图标锚点换算；物种记录资源仍在 content/monsters/
engine/data/encounter_definition/、encounter_entry/
                         遭遇记录结构，由引擎侧玩法数据与内容表共用
game/field/encounters/encounter_weights/、encounter_rules/
                         本作动态遭遇权重表校验、等级分档与抽取规则
  presentation/pose/      战斗姿态与动作播放封装
  battle_side/            （原 battle/battle 的子模块，已平铺到这一级）
  battle_species/
  frame_pacing/
  item_effect/
engine/data/script_battle_definition/
                         脚本战斗配置结构，由引擎侧玩法数据与内容表共用
  status_effect/
  actor/ battle_view/ field/ …（其余模块）
```

被动逻辑（66 项效果折算）从 `battle.gd` 抽到 `passives.gd`，`battle.gd` 只保留
`Passives.effect_table(catalog, slot_table)` 的调用。

## 精灵图命名

图集文件名跟模块名一致：

- 模块只有一张图时，文件名 = 模块目录名（`menu/items/items.webp`、`battle/castle_back/castle_back.webp`）
- 模块有多张图时，以模块名作前缀：`core/window_frame/window_frame_box2.webp`、
  `core/window_frame/frames/window_frame_016.webp`、`main/main/main_title-0.webp`
- 地图是例外：一个地图组目录下有多张图层（`content/maps/m0/m0_0.webp` …），各自的 TileSet 直接引用，
  无法合成单张图（TileSet 不接受 AtlasTexture），因此保留 `mN_K` 命名
- 战斗背景是生成物：图集保留原生 identity（`battle/presentation/backdrops/atlas/map1_a_1.webp`），
  场景按背景号分目录（`backdrops/map11/{back,ground,front,top}.tscn`）；两者都由迁移期的生成脚本从
  `obj/map<N>.ani` + fbm 生成（脚本不入库），31 号沿用迁移时的 `castle_*`
  生成时要按 ANI 图层的 `mode` 挂原生混合材质：`map1` 的 d 层是 mode 7
  （LINEAR_DODGE），用 `native_blend_add.gdshader` + `native_mode = 22`，否则黑底按普通
  混合盖成黑色斜带

## 目录只有两种角色

- **分类层**：只放子目录，不放任何 `.gd` / `.tscn` / `.tres`（如 `battle/`、`core/`、`field/`）
- **模块**：只放自己的场景、脚本、数据与图集，不再嵌套其他模块

原先嵌在业务模块里的定义已全部提到分类层：`core/msg`、`core/text_tables`、
`core/ani_action`、`core/monster_attribute`、`core/monster_growth`、`core/monster_mix`、
`core/monster_mix_table`、`core/sprite_origins`、`core/touch_code`、`field/encounter_entry`、
`field/field_action`、`field/food_recipes`、`field/quest_goals`、`field/quest_mark`、
`field/quests_def`、`field/shop_table`、`main/event_scripts`、`menu/item_kind`、
`menu/slot_frame`、`menu/slot_frames`、`menu/slot_grade`、`menu/world_map_data`。
`AudioManager` 与场景现位于 `engine/audio/audio_manager/`；`text_sources.gd` 曾并入
`core/resource_catalog/`，`core/window_frame/frames/` 的图片平铺回模块根。

## 一个模块一张图

每个模块只保留一张 `<模块名>.webp`，多张图合并成图集，引用改用 `AtlasTexture` 区域：

- `main/main/main.webp`：标题图 0/1 + 标题闪光，`main.gd` 里按 `Rect2` 切
- `menu/status_skill/status_skill.webp`：状态页标题条、空图鉴位、锁标记，场景内用 `AtlasTexture`
- `core/window_frame/window_frame.webp`：窗框 box2/box4 与 13 个原生帧

地图排除：`content/maps/mN/` 下每张图层仍是独立文件，TileSet 不接受 `AtlasTexture`。
平台图标位于 `game/prime/data/platform-images/`，运行时按资源组装场景配置的目录和相对路径读取。

## 四位一体：着色器跟着模块走

`core/shaders/` 已删除，11 个 `.gdshader` 分别移入使用它的模块，与场景、脚本、数据同目录：

| 着色器 | 模块 |
| --- | --- |
| `encounter_zoom` | `field/encounter_transition/` |
| `item_cell_frame` | `menu/item_cell/` |
| `map_blend` | `field/map/` |
| `map_filter` | `field/field_runtime/` |
| `menu_map_blur` | `core/screen_shade/` |
| `prime_screen` | `main/title_visual/` |
| `prime_title` | `prime/window_title/` |
| `native_menu_brightness` | `menu/menu/` |
| `ani_brightness` | `core/monster_animation/` |
| `native_number_palette` | `core/number/` |
| `native_blend_mix`／`mul`／`add` | `engine/anim/native_blend/`（所有 ANI 图层共用） |

## 地图三块：map 实现、map_set 地图、map_actor 物件

`field/map/` 放地图实现；具体地图与地图物件分别放 `content/maps/`、`field/map_actor/`：

```text
field/map/            map.gd（BattleMap：通行、传送、占格规则）
                      map_renderer.tscn + map_renderer.gd
                      map_effect.tscn + map_effect_view.gd + map_effect.gd + map_blend.gdshader
content/maps/mN/      mN.tscn + 地形层 + TileSet + 图层（根节点挂 field/map/map.gd）
field/map_actor/      obj_f_XX.tscn + 贴图（地图可交互物件）
```

`field/map/` 是独立的地图实现模块；`field_runtime.tscn`
直接实例化 `field/map/map_renderer.tscn` 与 `field/map/map_effect.tscn`。
`field/map/map_renderer.gd` 通过注入的资源目录按 id 加载地图场景。
地图 HUD（`map_name_view`、`minimap`）仍留在 `field/`，它们属于野外 HUD，不是地图渲染。

## 标题闪光用 native_menu_brightness

闪光不是一个新写的着色器，而是 `menu/menu/native_menu_brightness.gdshader`
（`brightness` 0–63 的量化提亮）：`Flash/Sprite` 用该材质，脚本在相位出现时把
`brightness` 设为 63。因此：

- `main.webp` 保留三块：标题图 0、标题图 1、闪光图（28×21）
- 删除自造的 `flash_glow.gdshader`，`prime_screen.gdshader` 不再需要
- 其余着色器各归其模块（`native_number_palette` 在 `core/number/`、
  `native_blend_*` 在 `engine/anim/native_blend/`、`ani_brightness` 在 `core/monster_animation/` 等）

## main 只留入口，展示模块并入 prime

`main/` 现在只有一个模块：

```text
main/main/
  main.tscn   main.gd   main.webp
```

原 `main/` 下的展示内容全部并入 `prime/`：`background`、`elogo`、
`ensony`、`loading`、`platform-images`、`title`、`title_item`、`title_visual`、
`ui_select`、`ui_touch`。标题闪光仍在 `prime/title_visual/`，材质用
`menu/menu/native_menu_brightness.gdshader`。

## 入口只有根目录的 main.tscn

`main/` 目录已删除：入口场景是仓库根的 `main.tscn`，它的控制器在 `prime/entry.gd`
（类名 `Main`），标题图并入 `prime/title_visual/title_visual.webp` 的底部两格。

```text
main.tscn                    入口（project.godot 的 run/main_scene）
prime/entry.gd               入口逻辑
prime/title_visual/          标题可视层、标题图、闪光
```

## NPC 数据就近存放

52 条 `NpcDefinition` 不再集中在 `objects/`，而是放进各自角色场景目录（三位一体）：

```text
actors/npc/n_f_04/    n_f_04.tscn + n_f_04.webp + 4.tres
actors/hero/h_f_01/   h_f_01.tscn + h_f_01.webp + 0.tres   （NPC 0 用主角正面）
actors/hero/h_b_01/   h_b_01.tscn + h_b_01.webp + 1.tres   （NPC 1 用主角背面）
```

`ResourceCatalog.GAMEPLAY_OBJECT_DIRS["npcs"]` 改为递归扫描 `res://actors`。

## actors 的分组

`actors/` 不再把立绘、物件、特效都平铺在根上：

```text
actors/
  portrait/fc00 … fc49     角色立绘（face/fcNN）
  objects/obj_f_01 … obj_f_99  场景物件演员
  effects/ui_eff, f_emoticon   特效演员
  hero/h_f_01, h_b_01          主角
  npc/n_f_02 … n_f_49          NPC
  shared/                      共用图集
```

## 共用特效按消费方拆开

`actors/effects/` 已删除：

- `f_emoticon` 无任何引用（重复场景），删除；表情统一走 `field/emotion`。
- `ui_eff` 两个消费方只用 `action_001` 的一帧（64×63），另外 4 帧与 4 段动画无人使用。
  拆成各自模块的资源：

```text
menu/book_monster/book_monster_effect.tscn + .webp
menu/status_portrait/status_portrait_effect.tscn + .webp
```

`obj/ui_eff` 的 5 条精灵索引一并移除。

## 地图物件贴图归入 field/map_actor

`actors/objects/` 已删除，7 个物件移到 `field/map_actor/`：

```text
field/map_actor/obj_f_01  obj_f_02  obj_f_03  obj_f_04  obj_f_07  obj_f_89  obj_f_99
```

这些是**地图上的可交互物品**（宝箱、矿脉、树等），不是纯装饰：

- 绘制仍由 `game/field/runtime/field_actors/field_actors.gd` 按
  `GROUP_OBJECT_SELECTORS = [1, 2, 3, 4, 7, 99]` 取 `obj/obj_f_%02d` 作静态绘制或 ANI 播放。
- 交互分派与奖励见 [field-map-items.md](field-map-items.md)：物件外壳场景是
  `field/runtime/map_object/map_object.tscn`（带树木抖动动画），逻辑在
  `field/runtime/map_item_interaction/map_item_interaction.gd`。
- 每个 `map_actor/obj_f_*/` 里的 `.tscn` 是 ANI 转换出的**整体参考场景**，暂无人实例化；
  运行时用的是 `obj_f` 资源路径 + `actor_layers`，不要把这些 `.tscn` 当交互入口或删除。
- `obj/obj_f_89` 是 `obj_f_02` / `obj_f_04` 共用的帧包。

## 字体导入参数（随仓库提供）

`engine/ui/theme/*.ttf.import` 里的参数**决定点阵字形的渲染**（`.import` 一律入库，见入库范围）。
如果导入参数被覆盖回默认值，把 `engine/ui/theme/boutique-bitmap-regular-proportional-10px-round.ttf.import`
的 `[params]` 改成与原版一致（按仓库里的值改回即可，下面是校核用的值）：

```ini
antialiasing=0
hinting=0
subpixel_positioning=0
oversampling=1.0
allow_system_fallback=false
disable_embedded_bitmaps=true
compress=true
```

否则字体走矢量抗锯齿路径，表现为"变粗、变大、字形走样"。改完删除 `.godot/` 重新导入即可。
