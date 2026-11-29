extends "res://engine/ui/confirm_box/confirm_box.gd"
## 状态页能力分配的确认窗：原生 `Menu_Status_mKeyPressed` 的层 5 走
## `Menu_win_Box2_DrawSelect(160, nullptr, fxt 170, ::n1588, &window_count)`——
## 标准 Box2 是／否窗，正文 170，光标初值 1（默认「否」）；「是」才 `Param_abilApply()`，
## 任一条路都先 `Param_abilInit()` 把待分配点清 0 再关窗。
##
## 窗框、正文折行、点线、光标与落键都在 `engine/ui/confirm_box`，本页只保留原生出处。


## 打开确认：正文与默认光标按原生。
func present_confirmation(prompt: String) -> void:
	present_select(prompt, 1)
