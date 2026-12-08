extends Control

## 属性槽：一个流派的代表精灵 + 下方的属性图标框。
##
## 外部只给物种号与焦点，属性由 `MonsterDefinition.attribute_group` 决定：
## `attribute_group - 1` 选 `common/ui_battle` 第 14 帧（198×30，六枚 33×30 图标）里的一列，
## 同时决定选中格的渐变与白框颜色。原生见 `Menu_CharacterSelect_Draw`：
## 未选中格 `JC_grpSetMODE(GRP_MODE_GRAY)` + `Menu_battleDrawIcon14`，
## 选中格 `JC_grpFillGradientV`（`v42` 六对色）+ 白色圆角框。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const FieldAction = preload("res://game/field/runtime/field_action/field_action.gd")
const GRAYSCALE_SHADER := preload("res://engine/anim/monster_animation/ani_brightness.gdshader")

## `Menu_battleDrawIcon14` 的图标尺寸与图集帧。
const ICON_SIZE := Vector2i(33, 30)
const ATTRIBUTE_FRAME := "common/ui_battle/frame-014"
## 属性数量（`item_attr.dat` 的 1..6 组）。
const ATTRIBUTE_COUNT := 6
## `Menu_CharacterSelect_Draw` 的 `v42` 六对渐变（上、下）。
const SELECTION_GRADIENT: Array[Array] = [
	[Color("#5a8ebd"), Color("#05052c")],
	[Color("#bd3c29"), Color("#2c0505")],
	[Color("#6b9629"), Color("#052c05")],
	[Color("#5aa69c"), Color("#052c2c")],
	[Color("#cea629"), Color("#2c2c05")],
	[Color("#ad65ce"), Color("#2c052c")],
]
## 属性名/页脚文字的颜色：`common/msg.fxt` 154–159 的 `[color=#...]`。
const ATTRIBUTE_COLORS: Array[Color] = [
	Color("#80d0f0"), Color("#e06040"), Color("#a0d040"),
	Color("#90f0e0"), Color("#e0e040"), Color("#f090f0"),
]
## 立绘在 33×93 格内的原点（`Menu_CharacterSelect_Draw:140-141`：x + 16、y − 10 + 119）。
const PORTRAIT_ORIGIN := Vector2(16, 83)
## `Menu_CharacterSelect_Draw` 的 `v43`：每个属性候选的 x／y 偏移与朝向码。
const PORTRAIT_LAYOUT: Array[Vector3i] = [
	Vector3i(-2, 0, FieldAction.Facing.RIGHT), Vector3i(-10, 0, FieldAction.Facing.RIGHT),
	Vector3i(-15, -5, FieldAction.Facing.RIGHT), Vector3i(0, 0, FieldAction.Facing.LEFT),
	Vector3i(18, 0, FieldAction.Facing.LEFT), Vector3i(11, 0, FieldAction.Facing.LEFT),
]

var last_error := ""

var _catalog: GameplayData
var _gray_material: ShaderMaterial
var _selection_textures: Dictionary = {}
static var _icon_textures: Dictionary = {}


func _ready() -> void:
	_catalog = AssetCatalog.load_gameplay_catalog()
	_gray_material = ShaderMaterial.new()
	_gray_material.shader = GRAYSCALE_SHADER
	_gray_material.set_shader_parameter("grayscale", true)


## 外部只给物种号与焦点；属性、图标、颜色、立绘站位都由物种记录在内部决定。
func present(species_id: int, focused: bool) -> bool:
	last_error = ""
	if _catalog == null:
		last_error = "图鉴未载入"
		return false
	var definition: MonsterDefinition = _catalog.monster(species_id)
	if definition == null:
		last_error = "物种 %d 不在图鉴里" % species_id
		return false
	var attribute := attribute_index(_catalog, species_id)
	var selected := $Selected as TextureRect
	selected.texture = _selection_texture(attribute)
	selected.visible = focused
	($Outline as Control).visible = focused
	var icon := $Icon as TextureRect
	if not _icon_textures.has(attribute):
		var frame := AssetCatalog.load_sprite(ATTRIBUTE_FRAME) as AtlasTexture
		if frame == null:
			last_error = "属性图标 %s 载入失败" % ATTRIBUTE_FRAME
			return false
		var atlas := AtlasTexture.new()
		atlas.atlas = frame.atlas
		atlas.region = Rect2(frame.region.position + Vector2(attribute * ICON_SIZE.x, 0),
			Vector2(ICON_SIZE))
		_icon_textures[attribute] = atlas
	icon.texture = _icon_textures[attribute]
	if focused:
		icon.material = null
	else:
		icon.material = _gray_material
	var portrait: Node2D = $Clip/Portrait
	var layout: Vector3i = PORTRAIT_LAYOUT[attribute]
	portrait.position = PORTRAIT_ORIGIN + Vector2(layout.x, layout.y)
	if not portrait.present(MonsterAnimation.battle_identity_for(species_id, false), AniAction.Clip.IDLE, layout.z):
		last_error = portrait.last_error
		return false
	# 先定播放状态再切灰度：`set_running(..., reset_pose)` 的 seek 会把 ANI 轨里的材质写回来。
	portrait.set_running(focused, true)
	portrait.set_grayscale(not focused)
	return true


## 属性下标 0..5：`attribute_group` 是原生 1..6 组号。
static func attribute_index(catalog: GameplayData, species_id: int) -> int:
	var definition: MonsterDefinition = null
	if catalog != null:
		definition = catalog.monster(species_id)
	if definition == null:
		return 0
	return clampi(int(definition.attribute_group) - 1, 0, ATTRIBUTE_COUNT - 1)


static func attribute_color(attribute: int) -> Color:
	return ATTRIBUTE_COLORS[clampi(attribute, 0, ATTRIBUTE_COUNT - 1)]


## `msg.fxt` 154–159 的形状是 `[color=#RRGGBB][火[/color]`，取中间那段正文。
static func attribute_label(markup: String) -> String:
	var open := markup.find("]")
	var close := markup.rfind("[/color]")
	if open < 0 or close <= open:
		return markup
	return markup.substr(open + 1, close - open - 1)


func _selection_texture(attribute: int) -> Texture2D:
	if _selection_textures.has(attribute):
		return _selection_textures[attribute]
	var pair: Array = SELECTION_GRADIENT[attribute]
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 1.0])
	gradient.colors = PackedColorArray(pair)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_LINEAR
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.0, 1.0)
	texture.width = 33
	texture.height = 93
	_selection_textures[attribute] = texture
	return texture
