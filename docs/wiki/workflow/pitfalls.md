# 已知陷阱与调试

本页是 `AGENTS.md`「已知陷阱」「调试」的全量条目。`AGENTS.md` 只留最常踩的几条并指回本页。

## 调试

- **没有监听器，也没有调试快照**：不要引入「起进程 → 改源码 → 自动重启恢复现场」的一环，
  直接用 `godot --path .\game` 或编辑器跑。
- 手工复现某一次战斗／某个界面时，靠 `wiki` 与 beads 条目里记录的入口与存档操作走到那一步，不靠读档重放。
- 池化的一次性表现（`Field/Hits`、`Field/Effects`，`field.gd` 的 `TRANSIENT_POOL`）只在 `present()` 里建，
  不是持久状态，调试时按需触发。
- 显示 800×480（2 倍），逻辑 400×240。


## 已知陷阱

- **编辑器的内存副本会盖掉磁盘上的 `.tscn`**：Godot 编辑器会把打开着的场景整份从内存重存（顺带写入
  `uid`／`unique_id` 序列化差异），磁盘上的改动会被这份旧副本覆盖——表现为「改了没生效」「刚提交的内容
  其实是旧的」。实测 2026-11-22 `item_cell.tscn` 被覆盖两次，第一次甚至把错误内容提交进了 git。
  处置见「改动与热重载（强制）」：以磁盘为准并请用户重载该场景，**不要**反复重写同一份文件。
- **野外服务页的守卫链会越加越长**：每个页面各引入一个 `*_open` 布尔并并进所有同级守卫链（现在有
  `guild_open`／`shop_open`／`quest_open`／`inn_open`，每加一页要改二十来行）。接线能通、`test_field_runtime`
  也逐页覆盖「开页 → 释放 → `story.paused` 复位」，但**再加页之前应先把它们合并成 `service_open()`
  一处判定 + 单一 key 路由**（该技术债见 beads `bm-82`）。
- **盖住窗口的往往不是 `z_index`**：`menu.tscn` 的 `world_map` 在 `quest_detail` 之后，看起来该在最上层，实际被菜单自身的
  chrome（`Frame` 顶白条 + `Tab0..5`，`get_index()` 更大）压住；原生是靠 `Menu_Quest_mPaint` 在 overlay 2
  **跳过** `Menu_win_DrawBasic` 解决的。判层次先量 `get_index()` 与全局矩形，别先加 `z_index`。
- **`ext[539]` 不是「蓄力百分比」**：它是「本回合抢在所有人之前行动 + 指定目标」（`Battle_Ready_Set` 写、
  `Battle_Character_init` 当行动值权重、`Battle_Delay_Proc` 消费清零）。35／36 是「被打后立即反击」，
  不是缩放自己下一次攻击。
- **`Battle_Monster_procSkill()` 的返回值就是技能码**（`Param_dmg2SKILL` 的 `n0x31`），`battle-species.tres` 老的
  `status` 字段一直存的就是它；不要把它当成「缺失的数据」。
- 批量改写 CSV/大资源要写临时文件再原子替换。曾因「先截断再写」让并发的 Godot 进程读到半张表直接启动报错。
- **容器重排是延后的**：`GridContainer` 这类容器在隐藏状态下加入场景时排序请求会被丢掉，`show()` 的同一帧里所有格子还叠在容器原点，一帧之后才散开。所以「打开窗口 → 立刻点某格」必须在取矩形前 `await get_tree().process_frame`（`test_battle_view` 道具网格 8 条失败就是点在叠起来的最上面那格 `Cell17` 上）；产品侧靠开窗动画掩盖这一帧，不需要额外补排序。
- Godot 4 默认把 `.csv` 当翻译源（`csv_translation`，首列当 msgid、列头当语言）。若将来再引入数据 CSV，必须显式 `importer="keep"`，否则 `--import` 会生成一堆 `.translation` 副产物。
- typed `Array[int]` 会把 `0.5` 静默截断成 `0`，会悄悄废掉「拒绝非整数」的用例。
- `TextureRect` 的 `STRETCH_KEEP_CENTERED` 把偏移算成浮点：奇数尺寸会落在半像素上，最近邻采样会重复或丢掉一列像素。需要「原生整数原点」的图标（如 `item_icon.tscn`）要自己用 `draw_texture_rect` 画，`item_cell.tscn` 的 Icon 因此是实例化的子 Scene，不是带脚本的裸子节点。
- 实例全矩形 anchors 不会清除继承的 offsets，需要清零的要显式清零。
- 节点加入树后再 configure，保证 `@onready` 可用。
- 用例不要在顶层 preload `MainScene`，放到 deferred 的 `_run()` 里动态 load：顶层 preload 会让整个主场景在脚本编译期就进来，加载失败会连累同一文件的其它断言。
- `.tres` 的 payload 里可能有真实控制字符，不要假设是严格 JSON。
- **别在动画回调栈里拆树**：`AnimationPlayer.animation_finished` 触发后宿主立刻 `remove_child` +
  `queue_free` 会让引擎直接崩（2026-11-22 实测飞艇点确认 → signal 11）；同一帧里两个
  `AnimationPlayer` 各播一条收窗动画、再在 `closed` 里拆树也会崩。做法：先收的那层直接 `hide()`
  只留一条收窗动画，宿主的收尾信号用 `closed.emit.call_deferred()` 推到空闲队列再拆。
- **首次开战卡顿不是「加载慢」**：导出的 ANI 场景给每个 `Animation` 标了 `resource_local_to_scene`，
  清标志前的首次 `instantiate()` 会深拷贝整份动画库（单只 128 ms 量级），在 `start()` 里批量实例化
  就是那 900 ms。要摊平只能用 `MonsterAnimation.warm()`（只读入 + `_normalize_scene` 清标志、不实例化）
  ＋ `field_runtime` 的预读队列，别在同步路径里 `instantiate()`。见 `../battle/battle-performance.md`。
- **别用 `Start-Process` + `Stop-Process $p.Id` 管进程**：工具守卫会直接拒绝这类调用。长驻服务用
  async／detach 起，要停就 `Stop-Process -Id <PID>` 显式给 ID；子代理自检挂住也用这条收尾。
- **导出包里按目录扫描拿不到 `.tres`**：导出时文本资源换成 `<原名>.remap`（内容进 `.godot/exported/`
  的 `.res`／`.scn`），导入资源换成 `<原名>.import`（内容进 `.godot/imported/` 的 `.ctex`／
  `.oggvorbisstr`），所以 `ends_with(".tres")` 在导出 exe 里一律为假（2026-11-29 实测启动报
  `Gameplay object tree is empty: res://content/monsters`，整个 exe 卡在边界文本页）。扫描一律走
  `ResourcePaths.list_files()`／`logical_file_name()`（`engine/data/resource_paths/`），加载仍用
  还原后的原路径；改完必须真的导出跑一次（`export\test.console.exe --quit-after 240`），编辑器里
  看不出这个问题。
- **启动就停在「(空间不足) 无法启动游戏」不等于磁盘满**：那是 `SaveStore.check_storage()` 的
  探测失败（原生 `Prime_NotSpace`）。常见原因是 `user://` 写不进去（profile 只读、沙箱里跑
  exe、启动时目录还没建、杀软短暂占住刚写完的临时文件），所以探测前先建目录、写完删不掉
  不算失败、写失败重试一次、整轮再重试 3 次（前几次失败大多是瞬时占用）。存档只写 `user://`，
  发布版按 Godot 官方 `Data paths` 的跨平台做法开了 `use_custom_user_dir`，`user://` 落在
  `<data_path>/BattleMonster`（Windows `%APPDATA%\BattleMonster`、macOS `~/Library/Application
  Support/BattleMonster`、Linux `~/.local/share/BattleMonster`、移动端应用私有目录）。旧布局
  （`Godot/app_userdata/<项目名>`）的存档与设置由 `UserDirMigration` 首次启动搬一次：目标已有不
  覆盖、搬完写 `.migrated-from-default-user-dir` 标记、旧目录保留；目录名当稳定 ABI，改名就是丢档。
  为什么还开自定义目录：发布版常规做法（存档独立于编辑器共享目录、路径不随 Godot 版本变）。注意
  2026-11-29 那次「user:// 完全不可写」的真因不是这个目录（ACL 实测正常，真因见下一条 Low
  完整性标签），换目录只是顺带的规范整理，别把它当成那次故障的原因。排查看 stderr 的
  `Save storage is not writable: <绝对路径> (<errno>)`（exe 写不了日志时只看得到这一行）。
- **代理沙箱建出的目录会把 exe 弄成「Low 完整性」**：沙箱进程（本仓库的开发会话就是）写入的文件带
  `Mandatory Label\Low` 与 `S-1-4-…` 沙箱 ACE，并沿 `(OI)(CI)` 传给之后写入的一切——包括在
  编辑器里导出的 exe。Windows 启动可执行文件时会把进程压到文件那更低的级别，于是双击的进程
  写不了 `%APPDATA%`（能读能遍历、`CreateDirectoryW` 报 `ACCESS DENIED`；「以管理员身份运行」
  也一样，因为标签会把它压回去），表现为 logs/shader_cache/存档全部失败 + 启动页「(空间不足)」。
  判断：`icacls <exe>` 出现 `Mandatory Label\Low`（或目录出现同一个标签）。修法：对整个仓库树
  `icacls . /setintegritylevel "(OI)(CI)Medium" /T /C`（管理员），之后新建/导出的文件自然继承
  Medium；每次导出后跑 `tools\export_check\check_artifacts.ps1`（或 `-Fix`）守住。2026-11-29 实测：
  修前 15708 个文件全带 Low，双击的 exe 连 `%APPDATA%` 都建不了目录；修后 `%APPDATA%\BattleMonster\`
  正常出 `logs\`、`shader_cache\`、`setup.cfg`。
- **分发包不要另备一套资源**：`export_presets.cfg` 的 `export_filter="all_resources"` 已经把项目里的资源
  原样打进 exe，调试版和发布版读的是同一份 `res://`；不要为发布版复制／转换资源。日常出包在编辑器里
  **Project → Export → Export All**（两个预设都填了 `export_path`，产物在 `export/` 下），不需要额外脚本。
  注意 `export_presets.cfg` 是被 `.gitignore` 排除的本地文件，编辑器开着时可能被它改写；改完预设
  先关编辑器再导出，否则会报 `Invalid export preset name`。
- **实例内部挂的节点会在导出包里静默消失**（Godot 4.7.2／4.8.dev4，[godot#123208](https://github.com/godotengine/godot/issues/123208)）：
  `[node name="Grid" parent="Window/Content"]` 这类挂在**非 editable** 实例内部的节点，保存 tscn 或导出转
  `.scn` 时被 `PackedScene::pack()` 丢掉（实例的直接子节点不丢，编辑器里一切正常、无任何警告）。
  规则：
  - 引用了具体实例的场景节点统一加 `[editable path="..."]`（编辑器里勾 Editable Children 即可，文本里就是这一行）；
  - **不要在实例内部挂内容**；确需内容就抽成通用组件（独立 scene），挂到实例的直接子节点或页面根上；
  - 新增／改动场景后跑 `python tools/scan_instance_extras.py` 检查，`--apply` 会把缺的 editable 补上。
  2026-11-30 实测：`party_equipment.tscn` 导出包内只有 2 个节点（编辑器 29），补 editable 后 33 个，`Window/Content/Grid` 恢复。
