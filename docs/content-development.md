# 内容开发手册

本文说明当前工程中新增精灵、NPC 和剧情的完整接入链路。内容资源放在 `content/`，
通用加载器在 `engine/`，玩法规则在 `game/`。修改原版生成数据之前先确认生成来源；
不要为了新内容在渲染层或资源加载器里增加按编号分支。

**当前边界：**战斗配置、NPC 动画结束行为和事件脚本可以就近维护；名称、对白、
遭遇等仍有集中表，图鉴也有固定编号范围。下面明确列出这些仍需修改的位置，不要把
单个资源能加载误认为新内容已经在整个游戏中可用。

## 新增精灵

1. 在 `content/monsters/mon2/m_b_NNN_1/` 建立战斗动画场景和同目录的
   `MonsterDefinition` `.tres`；参考 `m_b_000_1`。`NNN` 是基础物种号，定义中的
   `id` 必须唯一，基础号须小于 1000；觉醒实例使用基础号加 1000。
   资源目录递归收集 `MonsterDefinition`，不要为同一物种放两份定义。
2. 按 `engine/data/monster_definition/monster_definition.gd` 填写 `kind`、
   `attribute_group`、`attribute_entry`、`ability_inputs`、`attribute_inputs`、
   `name_record`、`prime_portrait_position`、`idle_frames` 等字段。对应显示名称和
   技能描述目前仍通过 `content/text_tables/zh_CN.tres` 中
   `common/item_mon.dat:item_mon.group.N.name` 等翻译键提供。
3. 战斗场景使用 `AnimationPlayer` 和分层 `Sprite2D`，动作片段名按
   `action_NNN_…` 编号；帧距 0.05 秒，长度为帧数乘 0.05 秒。逐帧位移放在
   `BattleMotion:position` 轨道；按动作内绝对帧变化的冲刺使用片段的
   `metadata/battle_dash`，不要另做第二套脚本时钟。需要独立觉醒外观时提供
   `mon2/m_b_NNN_2/m_b_NNN_2.tscn`；不存在时战斗使用普通形态。
4. 在该物种定义的 `battle_profile` 填完整战斗配置：`attack`、`skill` 为非空分段数组，
   每段至少包含整数 `animation`、数组 `hits` 和 `clones`；`status` 为整数。每个命中
   必须有 `frame`、`percent`、`all`、`behind`，每个分身必须有 `frame`、`animation`、
   `dash`、`dash_addend`、`all`；音效记录需要 `frame` 和 `id`。
   分段、命中、分身、音效与目标标志的字段及含义以
   `game/battle/combat/battle_species/battle_species.gd` 文件头和现有原版记录为准。
   `skill_target_flags` 如有指定只能是 33、34、65、66。非空 `battle_profile` 整条
   替换生成表对应物种，不是字段级合并；留空才使用 `battle-species.tres` 中原版记录。
   同一物种的觉醒形态共用战斗配置。目录及表内容有运行期缓存，修改后重启运行实例。
5. 野外显示需要 `content/monsters/mon1/m_f_NNN/m_f_NNN.tscn`；需要野外遭遇时，
   在 `content/gameplay_tables/encounters.tres` 的对应地图怪物池配置物种和权重，
   同时核对相关遭遇规则、等级及掉落。检查队伍、图鉴、立绘、战斗和需要使用的其他页面。

目前图鉴固定为 6 类、每类 22 条，编号 0–131；超出范围的新增物种即使可以加载战斗
配置，也不能据此认为图鉴及全部成长、存档、界面功能已经支持。扩展该范围须另行调整
图鉴及其相关规则并验证。各场景和文本也仍须单独准备。

## 新增 NPC

1. 在 `content/actors/npc/n_f_NN/` 放置对应的 `n_f_NN.tscn`、素材和
   `NpcDefinition` `.tres`，参考 `content/actors/npc/n_f_02/2.tres`。
   `id` 是 NPC 记录号，当前加载器要求所有记录从 0 连续；`field_sprite_id` 是场景编号，
   不必与记录号相同。填写 `interaction_code` 和 `idle_movement_gate`，其有效范围为
   0–255；交互码对应的服务行为见 `field_runtime.gd` 的 `_dispatch_npc_service()`。
2. 在定义的 `animation_next` 中按完整动作号配置特殊末帧行为：正数切换到该动作，
   -1 回待机，-2 停在末帧，-3 移除对象；没有该键时按通用规则重播。只在
   `CALLBACK_OR_RESTART` 结束模式下读取；显式重播和停末帧模式不查询这张表。
   不要在 `field_actors.gd` 再按 NPC 编号增加分支。
3. 在 `content/text_tables/zh_CN.tres` 提供 `npc:<记录号>` 名称。普通对白的结构目前
   存在 `content/text_tables/npc.tres`：添加 `npc/npcNNNN.cht` 来源及其 `groups`、
   `records`、`text`、`text_status`，参照已有 NPC；正文翻译键为
   `npc/npcNNNN.cht:组号/记录号`。新来源还须登记在
   `content/text_tables/text_sources.gd` 的来源清单中，否则加载器不认它。
4. 静态 NPC 在目标 `content/maps/mN/mN.tscn` 的 `Npcs` 下放置 `Marker2D`，设置
   `position`、`metadata/map_npc` 的 `resource_id` 和 `direction_code`，并显式设置
   `metadata/npc_dialogue`；参考 `content/maps/m123/m123.tscn`。坐标读取时按 16 像素
   一格转换。缺少对白来源会明确报错，不会按编号猜测。
5. 剧情动态 NPC 使用事件指令 `NPC_RECORDS`：参数依次是地图号、`x * 100 + y`、
   NPC 记录号、方向码、删除标志；没有地图节点时默认对白来源由
   `content/actors/npc_dialogue_sources.gd` 提供。确认剧情交互、普通对白、任务对白
   和服务页优先级均符合预期：当前事件的交互触发优先于普通 NPC 对话。

## 新增剧情事件

1. 在 `content/events/` 或其子目录新增 `*.event.tres`，使用
   `engine/data/event_scripts/event_scripts.gd`，在 `scripts` 字典中填写唯一整数事件号及
   QST 载荷；参考 `content/events/event_0004.event.tres`。每条载荷的 `schema` 为
   `battlemonster.qst.v1`，`records` 非空，每条记录包含整数 `opcode` 和恰好五个
   有符号 16 位范围内的整数参数。原有记录大部分仍在 `event_scripts.tres`。
   加载器递归合并分片，重复事件号或无效分片会让世界初始化失败，不按文件顺序覆盖。
2. 第一条记录是触发条件，后续记录才是指令：例如触发 1 是进入指定地图，4 是与指定
   NPC 交互，5 是区域，7／8 是战斗返回，9 是等级。完整枚举和参数见
   `story_defs.gd`、`story_events.gd` 和 `story_instructions.gd`；同一数字在首记录
   和后续记录中可能有不同含义。每条指令的参数以对应 `_op_*` 注释为准。
3. 将事件接入现有事件链：正常执行结束后转到当前事件号加 1；`Op.JUMP` 使用参数 0
   指定目标事件。后继不存在时链停止，事件不是因为文件存在就自动触发。
   需要与 NPC 对话触发时，首记录的触发 4 参数 0 必须匹配 NPC 记录号。
4. 使用 `Op.DIALOGUE` 时，当前事件号对应 `evt/evtNNNN.cht`，参数 0 选择对白组。
   事件对白结构目前集中在 `content/quests/quest_set/event_text.tres`；文本翻译在
   `content/text_tables/zh_CN.tres`，键为 `evt/evtNNNN.cht:组号/记录号`。新的对白来源
   同样须加入 `content/text_tables/text_sources.gd`。事件任务标题及任务记录分别查看
   `content/quests/quest_set/eN/` 和任务定义，不能把事件号与任务号混为一谈。
5. 对话、移动、镜头和战斗等异步效果由事件机等待表现层完成后继续，不能靠渲染函数
   直接发奖、写档或切换场景。若确需新指令，先在 `story_defs.gd` 定义协议，再在
   `story_instructions.gd` 实现并覆盖测试；不要将内容分支散入页面。

原版 `event_scripts.tres` 若从外部重新生成，须同步保留已迁到分片的事件并移除生成表中
对应条目，否则会被重复编号检查拒绝。场景传入独立 `EventScripts` 时会整体替换默认表；
如需分片，须在该资源自身配置目录。

## 验证

按实际改动选择测试；一次最多指定三个文件，并给测试进程设置超时：

```powershell
.\tests\run_tests.ps1 -Tests test_battle_species,test_battle_motion_tracks,test_native_sprite_contract -TimeoutSec 120
.\tests\run_tests.ps1 -Tests test_resource_catalog,test_field_actor_animation,test_story -TimeoutSec 120
```

还应在游戏中走通实际入口、触发与结束路径，检查重进地图、存档和所需界面。导出使用
资源重映射，新增目录扫描资源还应验证导出包；仅在编辑器内能加载不代表导出包正常。
资源或动画有缓存时，重新打开对应场景或重启游戏后再验证。
