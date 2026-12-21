extends Node2D
## 标题画面：开机 LOGO、标题动画与白闪都在 Scene 的 AnimationPlayer 里，脚本只切状态与绑定数据。
## 标题侧按 title.ani 的动作拆成三个 Scene，每个 Scene 只放一个动作：`TitleGroup/Enter`（动作 0
## 入场：版权 + 两块闪光）、`TitleGroup/Loop`（动作 1 立绘循环）、`TitleGroup/Detail`（动作 2 静态叠层）。
## 循环立绘的拼块先在 400×240 的透明 SubViewport 合成，再整体缩放，避免非整数缩放时拼块之间露缝。
## 子场景的动画由 Scene 的 Animation 资源接入：`logo` 用 animation 轨道驱动 ElLogo／EnsOny；
## 标题的「入场→循环」用 `current_animation` 轨道接力——animation 轨道在父动画结束时会把子
## 播放器一起停掉，循环接不上；而父动画一停，Godot 又把 `current_animation` 还原成该轨道的
## 第一个键，所以 `menu_open` 也写一条 action_001，菜单收起、重新入场时循环不会掉回入场。
##
## 开机 LOGO 的三段也在这条 `logo` 动画里：elogo 0–1.35 s → ensony 1.35–4.4 s → 评级徽章 4.4–7.45 s，
## 第三段只有右上角两枚徽章（`Grade`／`GradeDetail`），动画末尾把两条可见性轨写成 false；LOGO 期间背景
## 走白底（`background.gd`）。这条动画是 LOGO 唯一的钟：播完发 `logo_finished`，状态机不再自己数帧。

## `logo` 动画 1.55 s 的方法轨（原生 `Prime_Logo_mRun` 第 31 帧 → `EFC_mdaPlayDATA(152)`）。
const LOGO_AUDIO_ID := 152

## LOGO 的音频点到了：由 `logo` 动画的方法轨喊，`entry` 转给 `AudioManager`。
signal logo_sound_requested(resource_id: int)
## `logo` 动画播完了：LOGO 状态跟着结束。
signal logo_finished
signal title_entrance_finished
signal menu_ready_changed(ready: bool)

const Runtime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
## 原生 `Prime_Title_Draw` 的动作 1/2 从 `run_counter+5` 帧起画；标题入场（run_counter 0）
## 的动作 1 第一帧就是第 5 帧。动作 0 的末尾 0–4 帧是入场的过渡帧，循环从第 5 帧接上。
var _title_sprites: Array[Sprite2D] = []
var _menu_labels: Array[Label] = []
var _menu_text: Array[String] = []
var _title_textures: Array[Texture2D] = []
var _capture_viewport: SubViewport
var _captured_background: Texture2D
var _scene := -1
## 标题入场与菜单入场分别由场景播放器结束事件开放命中区。
var title_ready := false
var menu_ready := false
var menu_opacity := 0.5
var menu_count := 0
var menu_y0 := 109.0
var menu_y1 := 109.0
var menu_y2 := 109.0
var menu_y3 := 109.0
var menu_y4 := 109.0
var menu_y5 := 109.0
var _menu_open := false
var _playing := ""
## 菜单打开过的压黑一旦触发就不再取消（标题页回退/重进仍保持 50% 半透明）。
var _menu_dimmed := false
@onready var _fade_overlay: ColorRect = $Fade
@onready var _menu_dim: ColorRect = $MenuDim
@onready var _player: AnimationPlayer = $Player
@onready var _menu_player: AnimationPlayer = $MenuPlayer
@onready var _logo: Node2D = $Logo
@onready var _title_group: Node2D = $TitleGroup
@onready var _loop_viewport: SubViewport = $TitleGroup/Loop/Viewport

func _ready() -> void:
	_loop_viewport.world_2d = World2D.new()
	for item in $Menu.get_children():
		_title_sprites.append(item.get_node("Image"))
		_menu_labels.append(item.get_node("Label"))
	# `Player.animation_finished` 在 tscn 里连到 `_on_animation_finished`。


## `logo` 动画 1.55 s 的方法轨：原生 `Prime_Logo_mRun` 的第 31 帧（31 × 50 ms）开始播 Logo.ogg。
func _on_logo_sound() -> void:
	logo_sound_requested.emit(LOGO_AUDIO_ID)


func _on_animation_finished(animation: StringName) -> void:
	if animation == &"logo":
		logo_finished.emit()
	elif animation == &"title":
		title_ready = true
		title_entrance_finished.emit()


func _on_menu_animation_finished(animation: StringName) -> void:
	if animation == &"entrance":
		menu_ready = true
		menu_ready_changed.emit(true)


func reset() -> void:
	_scene = -1
	_menu_open = false
	_playing = ""
	title_ready = false
	menu_ready = false
	menu_count = 0
	_player.stop()
	_menu_player.stop()
	_logo.hide()
	_title_group.hide()
	for image in _title_sprites: image.hide()
	for label in _menu_labels: label.hide()
	for item in $Menu.get_children(): item.reset_menu()
	$MenuDim.hide()
	_fade_overlay.visible = false


func present(paint: Dictionary) -> void:
	var scene := int(paint.scene)
	if scene != Runtime.LOGO and scene != Runtime.TITLE:
		if _scene != scene:
			reset()
			_scene = scene
		return
	var menu_open := bool(paint.get("menu_open", false))
	if scene != _scene or menu_open != _menu_open:
		reset()
	_scene = scene
	_menu_open = menu_open
	if menu_open:
		_menu_dimmed = true
		if not menu_ready and not _menu_player.is_playing():
			if bool(paint.get("skip_menu_entrance", false)):
				_menu_player.play(&"settled")
				_menu_player.advance(0)
				menu_ready = true
			else:
				_menu_player.play(&"entrance")
				_menu_player.advance(0)
	if scene == Runtime.LOGO:
		_logo.show()
		if _playing != "logo":
			_player.play("logo")
			_playing = "logo"
		return
	_title_group.show()
	# 入场（菜单未开）和菜单打开后的循环／压黑都走 Scene 里的动画：`title` / `menu_open`。
	var animation := "title"
	if menu_open:
		animation = "menu_open"
	if _playing != animation:
		_player.play(animation)
		_playing = animation
	_render_menu(paint.items)
	# 半透明压黑：菜单一点开就是 50%，之后一直保持（不随菜单关闭/重进被取消）。
	if _menu_dimmed:
		_menu_dim.visible = true
		_menu_dim.color = Color(0, 0, 0, 0.5)


func release_capture() -> void:
	if _capture_viewport != null:
		_capture_viewport.queue_free()
		_capture_viewport = null
		_captured_background = null


func _capture_title() -> void:
	if _capture_viewport != null:
		_capture_viewport.queue_free()
	_capture_viewport = $CaptureTemplate.duplicate() as SubViewport
	_capture_viewport.world_2d = World2D.new()
	_capture_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_capture_viewport)
	for group: Node2D in [_logo, _title_group]:
		if not group.visible:
			continue
		var copy := group.duplicate() as Node2D
		for viewport: SubViewport in copy.find_children("*", "SubViewport", true, false):
			viewport.world_2d = World2D.new()
		_capture_viewport.get_node("Layers").add_child(copy)
		_copy_animation_state(group, copy)
	_captured_background = _capture_viewport.get_texture()
	_freeze_title_capture(_capture_viewport)


## 复制出来的子树要从源节点抄一次动画位置，否则会从 autoplay 的第一帧开始画。
func _copy_animation_state(source: Node, copy: Node) -> void:
	for player: AnimationPlayer in source.find_children("*", "AnimationPlayer", true, false):
		var target := copy.get_node_or_null(source.get_path_to(player)) as AnimationPlayer
		if target == null:
			continue
		if player.current_animation.is_empty():
			target.stop()
			continue
		target.play(player.current_animation)
		target.seek(player.current_animation_position, true)
		target.pause()


func _freeze_title_capture(viewport: SubViewport) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if is_instance_valid(viewport):
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _render_menu(items: Array) -> void:
	if not _menu_open:
		return
	var positions := [menu_y0, menu_y1, menu_y2, menu_y3, menu_y4, menu_y5]
	for item_value: Variant in items:
		if not item_value is Dictionary:
			continue
		var item: Dictionary = item_value
		var index := int(item.index)
		if index < 0 or index >= _menu_labels.size():
			continue
		var display := $Menu.get_child(index)
		display.present(item, _menu_text[index], _title_textures[1])
		display.set_menu_pose(positions[index], menu_opacity, index < menu_count,
			bool(item.selected), menu_ready, _title_textures[0])


func menu_regions(selection: int, coordinate_space: Node2D = null) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not menu_ready:
		# 入场动画没播完之前菜单项不接受点击（原生 `interactive := opening >= 7`）。
		return result
	for index in range($Menu.get_child_count() - 1, -1, -1):
		var item := $Menu.get_child(index)
		if not item.visible:
			continue
		var rect: Rect2 = item.hit_rect()
		var space: Node2D = self
		if coordinate_space != null:
			space = coordinate_space
		rect.position = space.to_local(rect.position)
		var key: int = TouchCode.Pad.DOWN
		if index == selection:
			key = TouchCode.Key.OK
		elif index < selection:
			key = TouchCode.Pad.UP
		result.append({"x": int(rect.position.x), "y": int(rect.position.y),
			"width": int(rect.size.x), "height": int(rect.size.y),
			"key": key, "repeats": maxi(1, absi(index - selection))})
	return result
