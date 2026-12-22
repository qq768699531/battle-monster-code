extends Control

## 野外快捷保存与 OPTION 保存共用的页面。原生 `Field_Save_*`（`FieldCanvas` 状态 2，`Field_Save_init` /
## `Field_Save_mRun` / `Field_Save_mPaint` / `Field_Save_mKeyPressed`）。
##
## `SavingWindow` 画「数据存档ing...」（msg 39），`Window` 画「已存档」（msg 41）＋确认键。
## 开窗到相位 4 后写盘，存档窗收拢后再展开结果窗；两扇窗的动画播放速度由本页场景单独配置，
## 保留切换过程而不影响其他窗口。关到底才把 `FieldCanvas` 切回行走。
## 原生 `Field_Save_mPaint` 在写盘后切换绘制入口；两窗开合时长尚无原版实测依据。
## 原生写盘失败不做处理，本移植在同一结果窗显示拒绝提示或具体写盘错误，不提交假成功。
##
## 窗口由共用组件 `components/box2_prompt` 承担（Box2 框体 + 两段绘制入口），本脚本只跑子状态、
## 写盘与确认：窗宽取 `Field_Save_mPaint` 的立即数 0xA0（160），窗高由 `ConfirmLayout` 按折行数算，
## 正文／点线／确认键的摆位全在组件里，这里不再摆位。遮罩与冻结背景归窗口管理器。

signal save_requested
signal closed


const Box2Prompt = preload("res://game/field/runtime/box2_prompt/box2_prompt.gd")

@onready var _saving_window: Control = $SavingWindow
@onready var _window: Control = $Window

var messages: Dictionary = {}

var _substate := 0
var _closing := false
var _pending_done := ""


## `message_id` 是开窗阶段显示的正文；`saves` 为真时开窗结束后先写盘，
## 再切换到 msg 41／38 的结果窗。`saves` 为假时直接把这条消息画成
## 带确认按钮的说明页（对应原生 `Game_infoInit` 的「现在无法存档」）。
func open(texts: Dictionary, message_id: int = Msg.Id.FIELD_SAVE_IN_PROGRESS,
		saves: bool = true) -> void:
	messages = texts
	_closing = false
	_pending_done = ""
	if saves:
		_substate = 1
	else:
		_substate = 3
	show()
	if saves:
		_window.hide()
		_saving_window.present(_text(message_id), Box2Prompt.Footer.NONE)
		_saving_window.show()
		_saving_window.open_window()
	else:
		_saving_window.hide()
		_present_done(_text(message_id))


## 写盘结果在存档窗收拢后展示；失败时显示具体错误。
func finish_save(error: int) -> void:
	if _substate != 2:
		return
	if error == OK:
		_pending_done = _text(Msg.Id.FIELD_SAVE_DONE)
	elif error == ERR_BUSY:
		_pending_done = _text(Msg.Id.FIELD_SAVE_UNAVAILABLE)
	else:
		_pending_done = "保存失败：%s；原存档保留。" % error_string(error)
	_saving_window.close_window()


func press(key: String) -> bool:
	if key not in ["Enter", "Space", "Escape", "Backspace"]:
		return false
	if _substate != 3 or _closing or _window.is_transitioning():
		return false
	_accept()
	return true


func substate() -> int:
	return _substate


func closing() -> bool:
	return _closing


func result_text() -> String:
	return _window.body_text()


func _present_done(message: String) -> void:
	_window.present_fitted(message, Box2Prompt.Footer.OK)
	_window.show()
	_window.open_window()


func _accept() -> void:
	if _substate != 3 or _closing or _window.is_transitioning():
		return
	_closing = true
	_window.close_window()


## 开到底后写盘，收拢结束再展开结果窗。
func _saving_finished(opened: bool) -> void:
	if opened:
		if _substate != 1:
			return
		_substate = 2
		save_requested.emit()
		return
	_saving_window.hide()
	if _pending_done.is_empty():
		return
	var message := _pending_done
	_pending_done = ""
	_substate = 3
	_present_done(message)


## 结果确认后的关窗结束才交还入口页面的输入。
func _done_finished(opened: bool) -> void:
	if opened:
		return
	_substate = 0
	_closing = false
	_window.hide()
	hide()
	closed.emit()


func _text(message_id: int) -> String:
	var value: Variant = messages.get(message_id, "")
	if value is String:
		return value
	return ""
