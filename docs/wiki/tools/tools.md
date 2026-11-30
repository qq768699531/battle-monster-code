# 工具手册

索引：[`../README.md`](../README.md)

仓库只带**运行期用得到的**工具：`tools/local_service/`（本地回环服务，游戏内网络页会拉起它）。
开发脚本（结构清单、资源重建、实例覆盖检查、uid 清理、导出检查）不入库——它们绑本机与本仓库的
旧布局，对克隆者没有意义；需要时在本地开发环境里放。

| 页 | 用途 |
| --- | --- |
| [`run-tests.md`](run-tests.md) | 跑指定的 GUT 用例 |

## 通用约定

- 失败只贴退出码与末几行；不为「弄清楚」去读工具源码。
- `tools\` 带 `.gdignore`，Godot 不扫描本目录，`.py` 不会被当成资源导入。

## 不在本仓库的工具

`probe_ida.py`、`export_*.py`、`convert_ani.py`、`parse_qstlist.py`、`ani_actions.py`、
`check_conventions.py`、`script\legacy\` 的格式解析器，以及它们的手册，都随原版取证材料放在
decompile 仓库：它们读的是原版 APK／IDA 快照，或（`check_conventions.py`）绑定了旧仓库的
`AGENTS.md` 与 `script/ani_actions.py`。
