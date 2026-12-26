extends "res://engine/ui/confirm_box/confirm_box.gd"
## 战斗全灭（原生状态 28 DIE，`Battle_Die_*`）的 Box2 窗口。
##
## 使用复活道具、免费复活和返回主菜单用是／否选择，复活成功和联网败北用单键确认。
##
## `Battle_Die_init` 先 `Battle_info_Capture()` 把当前画面拍成模糊 + 半透明底，所以本窗用
## 背景层由 `UiWindows` 的窗口栈统一挂在窗口下面；窗高与正文摆位和其余 Box2 页共用 `ConfirmLayout`，
## 与逃跑窗是同一个 `engine/ui/confirm_box`，只是多挂一层压暗。
