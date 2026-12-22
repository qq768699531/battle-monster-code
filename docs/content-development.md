# 内容开发手册

本文说明当前工程中新增精灵、NPC 和剧情的接入方式。内容资源放在 `content/`，
通用加载器在 `engine/`，玩法规则在 `game/`。修改原版生成数据之前先确认生成来源；
不要为了新内容在渲染层或资源加载器里增加按编号分支。

**当前边界：**正式清单使用 132 个精灵，数值和原版战斗配置已接入玩法；
语义动画的命中、分身和声音事件也已接入战斗。原版 NPC 和剧情仍保留集中表；
新增 NPC 和剧情对白可以放在各自目录的文本分片中。

## 新增精灵

1. 在 `content/monsters/` 下为精灵建立一个目录，放一张贴图、一个场景和一个以
   `.monster.gd` 结尾的定义脚本。只有登记到 `content/monsters/monster_manifest.tres`
   的内容才会加载，不扫描目录。`id` 使用存档中的整数物种号；新增时选择与清单中现有
   物种不冲突的非负编号。旧版 `MonsterDefinition` 资源和定义脚本共用同一组编号。
   清单内有负数或重复编号时，加载失败并保留上次成功加载的目录。
2. 定义脚本继承 `MonsterContent`，只在 `_init()` 中填写数据、翻译键和 `scene_path`。
   不在初始化时执行玩法、读写存档或连接信号。玩法规则放在 `game/`。
   不要 `preload` 动画场景，参考
   `content/monsters/species/monster_000/monster_000.monster.gd`。
   `data` 必须包含 `attribute_group`、六项整数 `ability_inputs`、六项整数
   `attribute_inputs`、`prime_portrait_position`、`idle_frames` 和 `battle_profile`；
   可选字段及检查规则见 `monster_content.gd`。`battle_profile` 当前仍须使用
   `battle_species.gd` 校验的原版动作号及事件结构。

   `text_keys` 必须包含名称键 `name`，技能描述等也应填写对应的全局翻译键；
   不要在精灵脚本中写死翻译文本。在精灵目录创建各语言的 `Translation` 资源，
   设置 `locale` 和翻译键，并在定义脚本的 `translations` 数组中引用这些资源；
   只有清单中精灵的翻译会注册。`monster/` 来源前缀已允许用于新精灵，键不能与
   同语言的其他内容重复。现有原版精灵仍使用原版集中翻译资源。
   使用 `monster.text("name")` 等读取当前语言；缺少键或翻译会报错。
   `data` 是内容数据，`awakened` 可选，表示同一精灵的觉醒形态，不是另一物种或进化链。
3. 把贴图用于该场景，以普通 `Node2D` 为根节点，挂载
   `engine/anim/monster_content_view/monster_content_view.gd`，添加名为 `Body` 的
   `Node2D` 子节点，将精灵贴图图层放在 `Body` 下，再添加名为 `AnimationPlayer`
   的子节点。场景中的动画分别命名：

   将 `AnimationPlayer` 的 `animation_finished` 信号连接到根节点的
   `_on_animation_finished`，供多段动作依次播放。

   主角、NPC 和精灵使用通用的 `engine/anim/actor_shadow/actor_shadow.tscn`
   子场景，命名为 `ActorShadow` 并放在角色图层之前；独立使用时可配置 `field_mode` 切换野外阴影；
   默认随角色根节点移动。原版战斗精灵在同一 `AnimationPlayer` 中通过组件根节点的
   `animation_frame` 轨道保留 ANI 阴影层的逐帧坐标、贴图、材质及多投影；空帧不绘制阴影。
   阴影的偏移独立于本体图层，不能用本体高度或 bounds 推算，也不能添加独立计时器。
   通用阴影默认使用
   战斗阴影帧，野外跟随使用野外阴影；其他需要不同阴影的内容可配置组件根节点的
   `texture` 和 `field_texture`。直接播放自定义野外片段时，向 `play_clip` 传入野外标记。

   | 用途 | 动画名 |
   | --- | --- |
   | 战斗待机、攻击、技能、受击 | `battle_idle`、`battle_attack`、`battle_skill`、`battle_damaged` |
   | 野外跟随 | `field_follow` |
   | 觉醒战斗待机、攻击、技能、受击 | `awakened_idle`、`awakened_attack`、`awakened_skill`、`awakened_damaged` |

   待机、受击和野外跟随动画必需；设置非空 `awakened` 时还需觉醒待机和受击。
   攻击和技能使用定义中选择的片段，默认使用表中的名称。所有帧、时间和
   循环设置由场景的 `AnimationPlayer` 管理；欢迎页加载时检查动画是否齐全。
   游戏的野外方向及战斗待机、受击会直接使用这些语义片段；无需为它们另写原版编号动画。
   将场景加入场景树后，通过场景根节点的 `play_action()` 和脚本的 `Action` 枚举
   选择动作，例如：

   ```gdscript
   const MonsterContentView = preload("res://engine/anim/monster_content_view/monster_content_view.gd")
   # view 是已加入场景树的精灵场景根节点。
   view.play_action(MonsterContentView.Action.BATTLE_ATTACK)
   ```

   `attack_clips`、`skill_clips` 按播放顺序声明多个片段，觉醒形态使用
   `awakened_attack_clips`、`awakened_skill_clips`。`follow_clips` 分别声明
   `down`、`up`、`side` 三个方向，默认共用 `field_follow`。`clone_clips` 以分身
   标识关联动画名；`hit_events` 以命中标识保存效果数据。它们引用的动画必须放在
   同一个 `AnimationPlayer` 中，缺少片段会报错。
   多段播放使用 `view.play_sequence(monster.attack_clips)`；片段不能循环，全部结束后
   发出 `sequence_finished`。调用 `play_action()` 或 `play_clip()` 会中断当前序列。

   可在 `AnimationPlayer` 中以 `common_attack` 名称添加
   `engine/anim/monster_attack/monster_attack.tres` 动画库，选择
   `&"common_attack/thrust"`（前冲）或 `&"common_attack/jump"`（跃击）作为攻击片段。
   这两种动作移动 `Body`，保留当前精灵姿态，阴影继续跟随根节点；命中事件标识均为
   `attack`，须在 `hit_events` 中配置。它们由同一个 `AnimationPlayer` 播放，可与自定义
   攻击片段依次组合，不会并行播放精灵逐帧动画。

   攻击特效使用 `engine/anim/monster_attack_effect/monster_attack_effect.tscn`，
   其帧图集由所有精灵共用；可在精灵的 `AnimationPlayer` 中控制组件根节点的
   `texture`、`transform` 和 `visible`，不要把共用特效贴图合并进各精灵的贴图。
   把该组件作为 `Body/CommonAttackEffect`，初始隐藏，并以 `common_effect` 名称添加
   `engine/anim/monster_attack_effect/monster_attack_effect.tres` 动画库，即可在
   攻击片段中选择 `&"common_effect/impact"`。通用特效不自行结算命中，与攻击片段
   按顺序使用同一个播放器；切换动作时会隐藏未播放完的特效。

   在动画的方法轨上调用根节点的 `notify_hit(命中标识)`、
   `notify_clone(分身标识)` 或 `notify_sound(音效资源号)`。战斗在这些事件发生时分别
   结算命中、创建分身或播放音效；同一个动作可有多次命中。不要另建计时器或在绘制时结算。
   命中与分身标识必须分别在 `hit_events` 和 `clone_clips` 中声明，例如：

   ```gdscript
   hit_events = {
       "attack": {"percent": 100, "all": false, "behind": false},
   }
   clone_clips = {"echo": &"clone_echo"}
   clone_events = {"echo": {"all": true, "target_relative": true}}
   ```

   命中的 `percent` 是本次使用的伤害池百分比，`all` 表示对全部候选目标结算，
   `behind` 表示命中时反转目标朝向。技能可另设 `skill_code`；`sound` 和
   `miss_sound` 分别指定命中成功音效和失败音效。方法轨的 `notify_sound` 则无条件播放。
   分身默认在本体位置、针对当前目标；`all` 为每个候选目标创建分身，
   `skip_first` 可跳过首个目标，`target_relative` 让分身从自己的目标位置开始。
   分身动作可继续触发命中、声音和分身事件；本体和所有分身结束后才推进回合。
   分身使用场地的固定表现槽，超出同时显示数量会明确报错。
   技能横幅以普通或觉醒待机的首帧作为语义精灵的肖像。
4. 在 `content/monsters/monster_manifest.tres` 的 `entries` 中添加该定义脚本。
   未登记的脚本不会加载；清单中重复的物种号会报错。替换现有物种时必须替换原来的条目，
   不能保留两个相同编号。欢迎页绘制后按显式清单异步加载全部物种表现，不扫描精灵目录。
   进度前半按清单和去重后已校验的物种场景数计算，后半使用主场景的线程加载进度。
   全部成功且欢迎动画结束后才显示确定键。
   不完整的玩法数据会导致目录加载报错。调用
   `AssetCatalog.load_monster_content_catalog()` 后可从返回对象的 `monsters` 字典按
   `id` 取得定义，再通过 `scene.instantiate()` 创建场景。重复 ID、缺少场景或翻译键
   会报错。定义在首次读取后缓存，修改后重启运行实例。

定义的基础数值和觉醒数值覆盖已进入玩法；觉醒 `data.battle_profile` 可提供完整的
战斗配置，未填写时使用普通形态的配置。
现有原版精灵仍按原版 `battle_profile` 和编号动画驱动；使用语义动画的独立精灵
由自身场景的动作序列和方法轨驱动战斗，不会同时执行原版分段的命中。
存档和图鉴记录保留完整物种号；图鉴按物种属性追加已登记的新物种，并保留原版位置。
战斗物种号和觉醒状态分别保存。
战斗墓碑和变身特效已使用独立表现标识，不再占用物种号。不能仅凭定义能加载就认定
对应编号已能在游戏中使用。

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
3. 在 NPC 目录创建 `*.text.tres` 文本分片，按下文格式填写对白来源和翻译。
   名称翻译键为 `npc:<记录号>`，对白翻译键为 `npc/npcNNNN.cht:组号/记录号`；
   在 NPC 定义的 `dialogue_source` 填写该来源。不要再修改原版集中表或来源清单。
4. 静态 NPC 在目标 `content/maps/mN/mN.tscn` 的 `Npcs` 下放置 `Marker2D`，设置
   `position`、`metadata/map_npc` 的 `resource_id` 和 `direction_code`，并显式设置
   可选设置 `metadata/npc_dialogue` 覆盖定义中的来源；参考
   `content/maps/m123/m123.tscn`。坐标读取时按 16 像素一格转换。
5. 剧情动态 NPC 使用事件指令 `NPC_RECORDS`：参数依次是地图号、`x * 100 + y`、
   NPC 记录号、方向码、删除标志；优先使用定义中的对白来源，未声明时使用原版
   `npc/npcNNNN.cht`（NNNN 为四位记录号）。确认剧情交互、普通对白、任务对白
   和服务页优先级均符合预期：当前事件的交互触发优先于普通 NPC 对话。

## 新增剧情事件

1. 在 `content/events/` 或其子目录新增 `*.event.tres`，使用
   `engine/data/event_scripts/event_scripts.gd`，在 `scripts` 字典中填写唯一整数事件号。
   每个事件包含 `trigger`、有序 `actions` 和 `preserved_data`；每个触发条件或动作
   都有语义名称 `kind` 和五个整数 `arguments`。参考 `event_scripts.tres`。
   加载器递归合并分片，重复事件号或无效分片会让世界初始化失败，不按文件顺序覆盖。
2. 触发条件和动作使用独立的名称空间，例如 `MAP`、`INTERACT_LATCH` 或 `RECT`
   是触发条件，`DIALOGUE`、`MOVE_ACTOR` 和 `WAIT` 是动作。定义与参数语义分别见
   `story_defs.gd`、`story_events.gd` 和 `story_instructions.gd`。
3. 将事件接入现有事件链：正常执行结束后转到当前事件号加 1；`Op.JUMP` 使用参数 0
   指定目标事件。后继不存在时链停止，事件不是因为文件存在就自动触发。
   需要与 NPC 对话触发时，`INTERACT_LATCH` 的第一个参数必须匹配 NPC 记录号。
4. 使用 `Op.DIALOGUE` 时，当前事件号对应 `evt/evtNNNN.cht`，参数 0 选择对白组。
   在事件目录创建 `*.text.tres`，以该来源和 `evt/evtNNNN.cht:组号/记录号` 翻译键
   填写对白。事件任务标题及任务记录分别查看
   `content/quests/quest_set/eN/` 和任务定义，不能把事件号与任务号混为一谈。
5. 对话、移动、镜头和战斗等异步效果由事件机等待表现层完成后继续，不能靠渲染函数
   直接发奖、写档或切换场景。若确需新指令，先在 `story_defs.gd` 定义协议，再在
   `story_instructions.gd` 实现并覆盖测试；不要将内容分支散入页面。

事件总表包含现有剧情事件；新增分片不得使用总表中已有的编号，否则会被重复编号检查
拒绝。场景传入独立 `EventScripts` 时会整体替换默认表；
如需分片，须在该资源自身配置目录。

## NPC 和剧情文本分片

在 `content/actors/` 或 `content/events/` 的内容目录创建 `*.text.tres`；目录会递归
扫描。分片使用 `engine/data/text_tables/text_tables.gd`，`payloads` 保存对白结构，
`translations` 引用各语言的 `Translation` 资源。例如：

```ini
[gd_resource type="Resource" script_class="TextTables" format=3]

[ext_resource type="Script" path="res://engine/data/text_tables/text_tables.gd" id="1"]
[ext_resource type="Translation" path="res://content/events/example/zh_CN.tres" id="2"]

[resource]
script = ExtResource("1")
payloads = {
"evt/evt9998.cht": {
"schema": "battlemonster.cht.runtime.v1",
"format": "cht",
"groups": [{"records": [{"text": "", "text_status": "mapped"}]}]
}
}
translations = Array[Translation]([ExtResource("2")])
```

使用 Godot 创建 `Translation` 资源并设置 `locale`；上例需要翻译键
`evt/evt9998.cht:0/0`。同一个来源的组号与记录号从零开始；NPC 名称另用
`npc:<记录号>`。分片中的来源与现有来源不得重复，同一语言的同一翻译键也不得重复；
不同语言可以使用相同键。`text` 是结构占位，运行时由翻译资源提供正文。
修改语言资源后重新启动游戏以刷新已缓存的对白。

## 验证

按实际改动选择测试；一次最多指定三个文件，并给测试进程设置超时：

```powershell
.\tests\run_tests.ps1 -Tests test_battle_species,test_battle_motion_tracks,test_native_sprite_contract -TimeoutSec 120
.\tests\run_tests.ps1 -Tests test_resource_catalog,test_field_actor_animation,test_story -TimeoutSec 120
```

还应在游戏中走通实际入口、触发与结束路径，检查重进地图、存档和所需界面。导出使用
资源重映射，新增目录扫描资源还应验证导出包；仅在编辑器内能加载不代表导出包正常。
资源或动画有缓存时，重新打开对应场景或重启游戏后再验证。
