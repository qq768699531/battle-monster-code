class_name ScreenShade
extends ColorRect
## 屏幕「半透明 + 模糊」层。同一时刻只显示一个实例，生命周期由 `UiWindows`
## （`engine/ui/window_manager`）统一管理：窗口栈里还有一扇窗口／确认框时这一层就可见，
## 并且挂在栈底那一扇的紧下方；最后一扇收起时才隐藏。
##
## 原生 `Field_Basic_Capture`／`Battle_info_Capture` 在第一扇窗口打开前把整帧画面写进
## `MapRes.map_scratch_image`，之后所有窗口层（含嵌套窗口）每帧 `Map_Copy()` 都拷同一张；
## 因此需要定格背景的调用方通过 `set_snapshot()` 传一张快照；没有快照时按纯黑底画（只留半透明黑），
## 不读实时屏幕。`UiWindows` 在一个窗层会话开始时总会传一张（原生 `Field_Basic_Capture` 的位置），
## 所以正常情况下走的都是定格帧。

## 逻辑分辨率 400×240（显示 800×480 的 2 倍）。原生 FillBLUR 在 400×240 缓存上按整像素取点，
## 放大后步长仍是 1 个逻辑像素。
const LOGICAL_SIZE := Vector2i(400, 240)

## 定格快照：窗口存在期间只保留一张，最后一扇窗口收起时释放。
var _snapshot: ImageTexture
## 没有快照时的替身：1×1 黑图，模糊出来仍是黑，等价于只留半透明黑。
static var _blank: ImageTexture


func _ready() -> void:
	_apply_pixel_step()
	visibility_changed.connect(_on_visibility_changed)


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		_snapshot = null
		_apply_snapshot()


## 由调用方设置一张定格背景（原生 `Field_Basic_Capture` 的时机）；不设时按纯黑底画。
func set_snapshot(image: Image) -> void:
	if image != null and not image.is_empty():
		_snapshot = ImageTexture.create_from_image(image)
	else:
		_snapshot = null
	_apply_snapshot()


func snapshot() -> ImageTexture:
	return _snapshot


func _apply_snapshot() -> void:
	var shader_material := material as ShaderMaterial
	if shader_material == null:
		return
	if _snapshot != null:
		shader_material.set_shader_parameter("snapshot", _snapshot)
	else:
		shader_material.set_shader_parameter("snapshot", _blank_texture())


static func _blank_texture() -> ImageTexture:
	if _blank == null:
		var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		image.fill(Color(0, 0, 0, 1))
		_blank = ImageTexture.create_from_image(image)
	return _blank


func _apply_pixel_step() -> void:
	var shader_material := material as ShaderMaterial
	if shader_material == null:
		return
	shader_material.set_shader_parameter("pixel_step",
		Vector2(1.0 / LOGICAL_SIZE.x, 1.0 / LOGICAL_SIZE.y))
