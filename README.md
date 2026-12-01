# Battle Monster

Battle Monster 的公开代码仓库，用于管理源码、测试与文档。

## 原版游戏

《Battle Monster》是一款 Android 平台的怪物养成游戏，由 ensony 开发。本项目是对原版游戏的独立实现。

本项目为非官方项目，与原版游戏开发方无隶属关系，亦未获得其授权。游戏名称、商标及原版资源归各自权利人所有。

## 仓库内容

- 本项目自行实现的游戏代码与开发工具
- 运行所需的贴图、音频与字体：随仓库提供，克隆后不需要另行准备资源
- 测试、文档和开发约定
- 构建与发布配置

原版 APK 及其解包产物，以及本地缓存、个人配置、密钥与凭据不进入本仓库。

## 运行

克隆后在项目根目录用 Godot 4.7 打开一次，让引擎导入资源即可运行；命令行导入：

```powershell
godot --headless --path . --import
```

## 参与

提交前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 许可证

本项目以 [GNU General Public License v3.0](LICENSE) 发布。
