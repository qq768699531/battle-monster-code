# 测试

GUT 9.7.1（`addons/gut`，MIT）＋ `tests/unit/` 下的用例，从旧仓库 `BattleMonster/game/tests` 迁回。

## 控制流检查

`python tools\check_control_flow.py --summary` 使用 `gdtoolkit` 4.5.0、Python 3.11+
及 PowerShell 7 (`pwsh`) 的语法树检查 Git 跟踪及未忽略的 GDScript、Python、PowerShell
文件，并用 GLSL 语法树检查 shader；先用 `python -m pip install -r
tools\requirements-control-flow.txt` 安装 Python 依赖。有违规时返回 1，解析失败返回 2。
可省略 `--summary` 查看位置，或在命令末尾指定文件。检查器自身的测试：
`python -m unittest discover -s tools -p test_check_control_flow.py`。

函数体本身不计层；每层 `if`／`elif`／`else`、`for`、`while` 和 `match` 控制结构计一层，
同级分支不叠加，匿名函数重新计数。Python 的 `try`／`except`／`else`／`finally` 算一层；
上下文管理器和推导式不算控制流语句。每条嵌套诊断标出首次超过三层的结构，
不重复报告其内更深结构。条件表达式在函数内外均禁止。

PowerShell 的 `try`／`catch`／`finally`、`trap`、`switch` 和循环分别算一层，脚本块
表达式重新计数。shader 的 `if`／`else if`、`for`、`while`、`do` 和 `switch` 算一层；
先剔除注释和字符串扫描 `?`，并去除单行 uniform 提示后用 GLSL 语法树检查嵌套，
无法解析的 Godot 方言显式报错，不视为合规。

CMD／BAT 仅接受简单的 PowerShell 启动器语法（注释、关闭回显、`setlocal`、
调用脚本并返回退出码）；其他批处理语法以解析失败退出，不视为合规。它不是通用批处理解析器。
`addons/` 等第三方代码和被忽略的生成产物不属于上述扫描范围。

## 跑法

```powershell
.\tests\run_tests.ps1                                    # 全部用例（跑全量前先看「预算」与「结束策略」）
.\tests\run_tests.ps1 -Tests test_story,test_battle      # 只跑指定文件
.\tests\run_tests.ps1 -Tests test_story -TestName test_event_step_state # 筛选单个文件中的用例名
.\tests\run_tests.ps1 -List                              # 只列用例文件名
.\tests\run_tests.ps1 -Full                              # 打印 GUT 全量输出
```

- 一次 Godot 启动跑完（`-gdir=res://tests/unit`），冷启动约 1.8 秒，其余是 GUT 实测测试时间。
- **不加 `--headless`**：部分用例仍读帧缓冲，headless 下会挂住。
- 第一次跑之前要导一次工程：`godot --headless --path . --import`。
- GUT 在脚本解析失败时仍会以 0 退出，`run_tests.ps1` 会拦「没跑到」并返回非 0。

### Web 新游戏启动回归

先以生产预设导出 `index.html`，然后用 Node.js 22+ 与 Chromium 运行：

```powershell
node tests\tools\web_startup_smoke.cjs <Web导出目录> <Chromium可执行文件> <结果目录>
```

使用一次性浏览器资料，不读取或修改玩家存档。测试实际经过欢迎页、标题、空存档槽进入
新游戏；shader 编译失败、上下文丢失、脚本异常或 150 秒墙钟超时均返回非零。
结果包含截图、完整控制台和标题／启动／野外的渲染帧间隔，标题与野外各取 300 帧，
输出 avg／p95／p99／max 及超过 60 Hz／30 Hz 预算的帧数。
间隔包含 VSync、浏览器调度及同步图形调用等待，不是 GPU 计时，也不保证异步 GPU、
合成器和实际呈现已完成。`enterFieldMs` 包含自动按键间隔和场景准备，不是纯加载耗时；
首帧耗时从导航计时起算。测试前后对照须使用同一浏览器、设备和生产构建设置。

### 结束策略：不设墙钟超时，出错即退

- **默认 `-TimeoutSec 0`**：不再按 180 秒砍进程。慢用例（整轮几十秒）以前会被砍在
  执行中途，看起来就是「GUT 每次都 TIMEOUT」；被砍的 Godot 还留在后台抢 `user://`
  日志和窗口，下一次更慢。
- **出错即退**：轮询 GUT 输出，见到 `[Failed]`、`[GUT ERROR]`、`SCRIPT ERROR`、
  `Failed to load script` 或崩溃标记就立刻结束整棵进程树并返回 1，不再陪剩余用例跑完。
  输出里会带「命中」的那一行和「当前用例」，避免只知道失败、不知道在哪。
- 结束的是整棵进程树（`godot_console` 还会拉起真正的游戏进程），并等它真的退出；
  残留进程会锁住 `user://logs`，下一次启动就报 `Failed to open 'user://logs/...'`。
- 失败时保留完整日志并打印路径（`%TEMP%\gut-*.log`），成功才删。
- 仍要墙钟兜底就显式传 `-TimeoutSec <秒>`。

> 代价：出现第一个失败就停，看不到后面的用例。跑本轮 1–3 个文件时这是想要的；
> 要做一次「全绿确认」，先把第一个失败修掉再跑。

## 预算：单项 ≤ 100ms

**任何单项测试超过 100ms 直接删掉**，不靠并行、缓存或"只跑一次"掩盖。这条规则是为了让测试始终能在
一次呼吸内跑完，改一点就能全量验证。

当前基线：**65 个脚本、225 项测试、913 次断言，GUT 实测 6.6 秒**（2026-11-30，GUT 9.7.1）。
单个文件普遍在 1 秒内；最慢的几个（`test_window_manager`、`test_book`、`test_status_allocation`）
是带真实节点/抓帧的用例，仍在 1 秒上下。

保留的大多是纯逻辑／数据用例：战斗结算、战斗核心、存档、事件（23 项）、任务数据、怪物合成表、
提示/文本资源、触控映射、窗口过渡等。多数单项真实耗时在 1–60ms。

## 测量方法

GUT 不报单项耗时，用「逐项单跑」的方式测：每次只跑一个 `test_*` 方法，读 GUT 的 `Time`，
再减去约 430ms 的固定开销（脚本加载＋首帧），就是该项的真实耗时。
测量脚本做法见 git 历史里的 `.tmp/measure_cases.ps1`（临时件，不入库）。

老用例删除时的依据（真实耗时 >100ms）：

| 用例 | 单项耗时 | 类型 |
| --- | --- | --- |
| `test_ui_scene_ownership` | 9.7s | 逐个 load 全部场景 |
| `test_monster_mix` | 3.5s | 等 1.4s 计时器 ×2 |
| `test_book` | 2.2s | 长流程 |
| `test_field_runtime`（12 项） | 均 0.4–1.9s | 走位等待 |
| 各 `*_view` 渲染用例 | 0.6–3.7s | UI 截图/布局断言 |
| `test_service_client` | 0.6–1.1s | 服务客户端 |
| `test_message_stack` | 0.15s/项 | 像素断言 |
| `test_original_resource_export` | 0.19s | 加载 1300+ 资源 |

需要恢复某项时 `git log -- tests/unit/<文件名>` 找回旧版本即可，但**不要直接加回来**：先按 100ms 预算
瘦身（去掉等待、去掉 UI 像素断言）再入库。

## 失败分类

每个失败先判定是**代码错**还是**用例过期**，再动手。历史分类与已修项见
[`../docs/port-audit.md`](../docs/port-audit.md) 与 git log；当前基线全绿。
