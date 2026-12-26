extends "res://tests/unit/gut_case.gd"

## 战斗一次性表现层的绘制次序：`field.tscn` 的兄弟顺序就是绘制序。
## - `Effects`／`Hits`（分身、命中迸发）排在 `Actors` 之后：特效要压在精灵之上；
## - `Popups`（伤害数字）还要排在背景 `Foreground`／`Top` 之后：原版数字和战斗对象一同走
##   `Battle_objDraw()`，会被前景／顶层层盖住，这里上提到这两层之上，任何贴图都吃不掉数字。
##
## 文件名的 `zz_probe_blend` 是旧探针留下的（沙箱不允许删除／改名），内容已换成这些次序断言。

const FIELD_SCENE := "res://game/battle/field/field.tscn"
const MonsterScene = preload("res://engine/anim/monster_animation/monster_animation.tscn")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const BattleScene = preload("res://game/battle/combat/battle.tscn")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
const PartyCardScene = preload("res://game/battle/combat/party_card/party_card.tscn")
const PixelBorderScript = preload("res://engine/ui/pixel_border/pixel_border.gd")
const HitEffect = preload("res://game/battle/presentation/hit_effect/hit_effect.gd")
const Presentation = preload("res://game/battle/presentation/presentation.gd")
const VitalsScene = preload("res://game/battle/combat/vitals/vitals.tscn")
const CompactVitalsScene = preload("res://game/battle/combat/vitals/vitals_compact.tscn")
const TopNumberScene = preload("res://engine/ui/number/number_top.tscn")


func test_top_numbers_keep_glyphs_at_the_top_with_zero_or_full_height() -> void:
	var number: Control = TopNumberScene.instantiate()
	add_child_autofree(number)
	for height in [0.0, 7.0]:
		number.size = Vector2(50, height)
		number.present("1/88")
		await get_tree().process_frame
		await get_tree().process_frame
		for glyph: Control in number.get_child(0).get_children():
			var image: TextureRect = glyph.get_child(0)
			assert_almost_eq(image.global_position.y, number.global_position.y, 0.01,
				"数字字形不因容器高度不足而上移")


func test_vitals_numbers_align_vertically_with_hp_and_sp_icons() -> void:
	for scene: PackedScene in [VitalsScene, CompactVitalsScene]:
		var vitals: Control = scene.instantiate()
		vitals.name = "VitalsTest"
		vitals.position = Vector2(30, 40)
		add_child_autofree(vitals)
		for values: Array in [[1, 1, 11], [8888, 8888, 9999], [11, 9, 10]]:
			vitals.present({"attribute": 0, "hp": values[0], "max_hp": 9999,
				"sp": values[1], "max_sp": values[2]})
			await get_tree().process_frame
			await get_tree().process_frame
			var numbers: Array[Control] = [$VitalsTest/Metrics/HP/Number,
				$VitalsTest/Metrics/SP/Number]
			var icons: Array[Control] = [$VitalsTest/Metrics/HP/Icon,
				$VitalsTest/Metrics/SP/Icon]
			for line in range(numbers.size()):
				_assert_glyph_alignment(numbers[line], icons[line])
		vitals.free()


func _assert_glyph_alignment(number: Control, icon: Control) -> void:
	for glyph: Control in number.get_child(0).get_children():
		if not glyph.visible:
			continue
		var image: TextureRect = glyph.get_child(0)
		assert_almost_eq(image.global_position.y, icon.global_position.y,
			0.01, "数字字形与各自的 HP/SP 标签顶部对齐")


func test_vitals_attribute_frames_use_pixel_border_without_moving_icons() -> void:
	for scene: PackedScene in [VitalsScene, CompactVitalsScene]:
		var vitals: Control = scene.instantiate()
		var attribute: Control = vitals.find_child("Attribute", false, false)
		var icon: TextureRect = attribute.find_child("Icon", false, false)
		var border: Control = attribute
		if attribute.has_node("PixelBorder"):
			border = attribute.get_node("PixelBorder") as Control
		assert_eq(border.get_script(), PixelBorderScript)
		assert_eq(attribute.get("border_color"), Color.BLACK)
		assert_eq(attribute.get("bg_color"), Color(0, 0, 0, 0))
		assert_eq(icon.position, Vector2(1, 1))
		assert_eq(icon.size, Vector2(13, 13))
		vitals.free()


func _sibling_order() -> Dictionary:
	var state: SceneState = (load(FIELD_SCENE) as PackedScene).get_state()
	var order: Dictionary = { }
	for index in range(state.get_node_count()):
		order[String(state.get_node_name(index))] = index
	return order


func test_hit_effects_draw_after_actors() -> void:
	var order := _sibling_order()
	assert_gt(int(order["Effects"]), int(order["Actors"]), "分身排在 Actors 之后")
	assert_gt(int(order["Hits"]), int(order["Actors"]), "命中迸发排在 Actors 之后")


func _multi_actor_action(actor: int, target: int, action: String) -> Control:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var balls: Array = []
	for slot in range(6):
		var species := 35
		if slot == actor:
			species = 42
		var nickname := 1
		if slot < 3:
			nickname = 0
		var ball := Battle.make_ball(catalog,
			[species, 41, -1, 0, 0, 0, 0, 0, -1, -1], nickname)
		ball.hp = 100000
		ball.max_hp = 100000
		balls.append(ball)
	var battle = Battle.new(balls.slice(0, 3), balls.slice(3, 6),
		func(_limit: int) -> int: return 0)
	var view: Control = BattleScene.instantiate()
	view.name = &"LayerBattle"
	add_child_autofree(view)
	view.start(battle, null, AssetCatalog)
	battle.actor = actor
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	var field: Control = $LayerBattle/Field
	for display in field._actors:
		display.battle_pose.monster.set_manual(true)
	view._action._timeline.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if not action.is_empty():
		view._run(action, target)
	return view


func test_skill_depth_uses_moved_object_position_for_both_sides() -> void:
	for actor: int in [0, 3]:
		var target := 2
		if actor == 0:
			target = 5
		var view := _multi_actor_action(actor, target, "skill")
		var field: Control = $LayerBattle/Field
		var pose = field._actors[actor].battle_pose
		var previous := -0.5
		for frame: int in [8, 19, 31, 32, 34]:
			var seconds := (frame - previous) * FramePacing.NATIVE_FRAME_SECONDS
			pose.monster.advance(seconds)
			view._action._timeline.advance(seconds)
			previous = frame
			assert_false(pose.beam_effect.rectangles().is_empty(),
				"通过真实技能入口播放三发光柱")
			for other: int in [target - 1, target]:
				assert_gt(field._actors[actor].get_index(), field._actors[other].get_index(),
					"行动者已在目标 Y+1，不能被目标或其后方单位挡住")
		view.free()


func test_attack_keeps_foreground_occlusion_and_resorts_during_return() -> void:
	for actor: int in [2, 5]:
		var target := 0
		if actor == 2:
			target = 3
		var view := _multi_actor_action(actor, target, "attack")
		var field: Control = $LayerBattle/Field
		view._action._timeline.advance(FramePacing.NATIVE_FRAME_SECONDS * 0.5)
		assert_gt(field._actors[actor].get_index(), field._actors[target].get_index(),
			"贴身攻击排在目标前")
		assert_lt(field._actors[actor].get_index(), field._actors[target + 1].get_index(),
			"实际处于前方的非目标仍可遮挡，不能把攻击一律置顶")
		field.present_motion(view._action.poses, actor, 0.0, {},
			{actor: Vector2.ZERO}, target, {})
		assert_gt(field._actors[actor].get_index(), field._actors[target + 1].get_index(),
			"回槽连续位移更新后重排，不残留攻击落点的层级")
		view.free()


func test_hit_effect_uses_native_layer_offset() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	add_child_autofree(field)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var ball: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	field._actors[0].present(ball, {"action": 0})
	field._actors[0].position = Vector2(100, 100)
	field._show_popups([{"target": 0, "damage": 10}], [ball])
	var effect: Node2D = field.get_node("Hits").get_child(0)
	assert_almost_eq(effect.position.y, field.actor_render_position(0).y + 20.0, 0.01)


func test_battle_window_capture_includes_hit_effect() -> void:
	var view := _multi_actor_action(0, 5, "attack")
	view.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var without_effect: Image = get_viewport().get_texture().get_image()
	var field: Control = view._field
	field._show_action_effects([{"slot": 5, "action": HitEffect.DAMAGE_ACTION}], view._display_balls)
	var hit: Node2D = field.get_node("Hits").get_child(0)
	hit._flash.set_manual(true)
	hit._flash.seek_frame(1)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var with_effect: Image = get_viewport().get_texture().get_image()
	var area := Rect2i(0, 0, 400, 200)
	assert_true(hit.is_visible_in_tree())
	assert_gt(_image_difference(without_effect, with_effect, area), 10,
		"真实战斗命中特效必须改变画面")
	view.get_node("Items").open_items("item", {"inventory": {}, "parameter": {"moneyBalance": 0}},
		Presentation.new(AssetCatalog))
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var frozen: Image = UiWindows.background()
	assert_not_null(frozen)
	assert_gt(_excluded_overlay_pixels(with_effect, without_effect, frozen, area), 10,
		"窗口快照保留真实战斗命中特效")


func test_party_portrait_only_animates_for_active_actor() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var ball: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var card: Control = PartyCardScene.instantiate()
	add_child_autofree(card)
	var portrait: Node2D = card.portrait.animation
	card.present(ball, catalog.monsters[13], false)
	assert_false(card.get_node("Gradient").visible)
	assert_false(portrait._running)
	assert_eq(portrait._identity, "mon2/m_b_013_2", "战斗物种已带进化形态")
	card.present(ball, catalog.monsters[13], true)
	assert_true(card.get_node("Gradient").visible)
	assert_true(portrait._running)


func test_party_portrait_frame_uses_pixel_border_without_moving_portrait() -> void:
	var card: Control = PartyCardScene.instantiate()
	add_child_autofree(card)
	var border: Control = card.find_child("PortraitBorder", false, false)
	assert_not_null(border)
	assert_eq(border.get_script(), PixelBorderScript)
	assert_eq(border.size, Vector2(35, 35))
	assert_eq(border.get("border_colors"), PackedColorArray([
		Color.BLACK, Color(0.811765, 0.8, 0.8, 1),
	]))
	assert_eq(border.get("bg_color"), Color.TRANSPARENT)
	assert_true(border.get("inset_corners"))
	var background: ColorRect = card.find_child("PortraitBackground", false, false)
	assert_eq(background.color, Color(0.054902, 0.105882, 0.184314, 1))
	var gradient: Control = card.find_child("Gradient", false, false)
	var portrait: Control = card.find_child("Portrait", false, false)
	assert_eq(gradient.position, Vector2(2, 2))
	assert_eq(gradient.size, Vector2(31, 31))
	assert_eq(portrait.position, Vector2(2, 2))
	assert_eq(portrait.size, Vector2(31, 31))
	assert_lt(background.get_index(), gradient.get_index())
	assert_lt(gradient.get_index(), portrait.get_index())
	assert_lt(portrait.get_index(), border.get_index(), "头像不能遮盖边框内角")
	assert_lt(card.find_child("Food", false, false).get_index(), border.get_index())


func test_skill_description_frame_uses_pixel_border_and_keeps_layout() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	add_child_autofree(field)
	var skill: Control = field.find_child("Skill", true, false)
	var border: Control = skill.find_child("Border", false, false)
	assert_not_null(border)
	var shared_border: Control = border
	if border.has_node("PixelBorder"):
		shared_border = border.get_node("PixelBorder") as Control
	assert_eq(shared_border.get_script(), PixelBorderScript)
	assert_eq(skill.size, Vector2(156, 37))
	assert_eq(border.size, skill.size)
	assert_eq(border.get("border_colors"), PackedColorArray([
		Color.BLACK, Color(0.811765, 0.8, 0.8, 1),
	]))
	assert_eq(border.get("bg_color"), Color(0.054902, 0.105882, 0.184314, 1))
	assert_eq(skill.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	var rule: ColorRect = skill.find_child("Rule", false, false)
	assert_eq(rule.position, Vector2(1, 18))
	assert_eq(rule.size, Vector2(154, 1))
	var arrow: Control = skill.find_child("Arrow", false, false)
	var description: Control = skill.find_child("Description", false, false)
	assert_eq(arrow.position.x, 4.0)
	assert_eq(description.position.x, arrow.position.x + arrow.size.x + 2.0)
	assert_eq(description.get("horizontal_alignment"), HORIZONTAL_ALIGNMENT_LEFT)
	assert_eq(description.position.x + description.size.x, skill.size.x - 3.0)
	assert_lt(border.get_index(), rule.get_index(), "像素外框在标题与分隔线下方绘制")


func test_enemy_vitals_highlight_uses_white_pixel_border_for_current_actor() -> void:
	var view := _multi_actor_action(0, 5, "attack")
	var field: Control = view._field
	var enemy0: Control = field.get_node("Hud/Enemy0")
	var enemy1: Control = field.get_node("Hud/Enemy1")
	var selection0: Control = enemy0.find_child("Selection", false, false)
	var selection1: Control = enemy1.find_child("Selection", false, false)
	var shared_border: Control = selection0
	if selection0.has_node("PixelBorder"):
		shared_border = selection0.get_node("PixelBorder") as Control
	assert_eq(shared_border.get_script(), PixelBorderScript)
	assert_eq(selection0.get("border_colors"), PackedColorArray([Color.WHITE]))
	assert_eq(selection0.get("bg_color"), Color.BLACK)
	assert_true(selection0.visible, "敌方行动时突出对应上方精灵信息")
	assert_false(selection1.visible)
	view._acting_actor = 1
	view._refresh_display()
	assert_false(selection0.visible, "切换行动者时清除前一项高亮")
	assert_true(selection1.visible, "切换行动者时高亮新的上方精灵信息")
	view.free()


func test_frozen_enemy_between_graves_remains_visible_when_targeted() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	viewport.add_child(field)
	field.configure(AssetCatalog)
	field.backdrop_id = 21
	field._fill_backdrop()
	field.reset_camera()
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var balls: Array = []
	var poses: Array[Dictionary] = []
	var species := [86, 86, 86, 129, 19, 87]
	for slot in 6:
		var ball := Battle.make_ball(catalog,
			[species[slot], 100, -1, 0, 0, int(slot >= 3), 0, 0, -1, -1], 4)
		if slot < 3:
			ball.hp = 72 if slot == 1 else 0
		else:
			ball.direction = BattleSide.Code.PLAYER
			ball.statuses[33] = {"stacks": 1, "remaining": 1}
		balls.append(ball)
		poses.append({"action": AniAction.Clip.IDLE})
	var auxiliary: Array[Dictionary] = []
	var battle := Battle.new(balls.slice(0, 3), balls.slice(3), func(_limit: int) -> int: return 0)
	field.present(balls, poses, auxiliary, -1, "action", 3, 1)
	# 德古拉先变蛙，女娲再冰冻。按实际技能命中表结算，保留两个状态。
	for slot in [3, 4]:
		battle.actor = slot
		var identity := MonsterAnimation.battle_identity_for(species[slot], true)
		var result := battle.act("skill", 1, {species[slot]: MonsterAnimation.frame_counts(identity)})
		assert_true(result.ok, str(result.get("error", "")))
		field.present(balls, poses, auxiliary, slot, "action", slot, 1)
		await wait_seconds(0.5)
	field.present(balls, poses, auxiliary, -1, "target", 4, 1, [1], [], 6.0)
	var enemy: Control = field._actors[1]
	var frozen: Dictionary = enemy.battle_pose.monster.playback_state()
	assert_eq([frozen.identity, frozen.action, frozen.looped],
		["special/monster_transform", AniAction.Clip.IDLE, true], "冰晶覆盖在循环的青蛙替身上")
	var ice: Node2D = enemy.status_icons.get_child(0)
	assert_eq(ice.playback_state().action, 4, "原版冰晶入场后循环")
	for slot in [0, 2, 3, 4, 5]:
		_assert_slot_drawn(viewport, field, slot)
	# 原版冰晶会遮住小青蛙，单独检查被遮挡的替身。
	enemy.status_icons.hide()
	_assert_slot_drawn(viewport, field, 1)
	enemy.status_icons.show()
	balls[1].statuses.erase(26)
	field.present(balls, poses, auxiliary, -1, "target", 4, 1, [1], [], 6.0)
	await get_tree().process_frame
	_assert_slot_drawn(viewport, field, 1)
	balls[1].statuses.clear()
	field.present(balls, poses, auxiliary, -1, "target", 4, 1, [1], [], 6.0)
	assert_false(ice.visible, "解冻后收起冰晶")
	_assert_slot_drawn(viewport, field, 1)


## 同一帧只撤下指定槽的姿态，保持冰晶、护盾、光标和其他槽不动。
## 取脚底上方的躯干区域，排除单独绘制的地面阴影。
func _assert_slot_drawn(viewport: SubViewport, field: Control, slot: int) -> void:
	var pose: Control = field._actors[slot].battle_pose
	var area := Rect2i(Vector2i(field.actor_render_position(slot)) - Vector2i(24, 60), Vector2i(48, 50))
	if pose.monster.playback_state().identity == StatusEffect.TRANSFORM_IDENTITY:
		# m_b_998_1 的待机身体最低一帧从 y=-17 开始，取到内置阴影上沿 y=-7。
		area.size.y = 53
	pose.set_shadow_visible(false)
	RenderingServer.force_draw(false)
	var combined := viewport.get_texture().get_image().get_region(area)
	pose.hide()
	RenderingServer.force_draw(false)
	var without_body := viewport.get_texture().get_image().get_region(area)
	pose.show()
	pose.set_shadow_visible(true)
	# 只比较是否有差异会把特效边缘的零星变化误判为精灵。
	var changed := 0
	for y in area.size.y:
		for x in area.size.x:
			if combined.get_pixel(x, y) != without_body.get_pixel(x, y):
				changed += 1
	assert_gte(changed, 100, "选敌时槽 %d 的本体或墓碑可见" % slot)


func test_graves_stay_on_the_ground_until_revival() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var balls: Array = []
	for index in 6:
		var ball: Dictionary = Battle.make_ball(catalog,
			[13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		if index == 1 or index == 4:
			ball.hp = 0
		balls.append(ball)
	var poses: Array[Dictionary] = []
	field.present(balls, poses, poses, -1, "command", 3, -1, [], [], 6.0)
	var enemy: Vector2 = field.slot_position(1)
	var ally: Vector2 = field.slot_position(4)
	assert_eq(field.actor_render_position(4) + field.camera, ally)
	assert_false(field.scene_motion_targets(balls, 3).has(4), "墓碑不绑定后退动画")
	assert_false(field.scene_motion_targets(balls).has(1), "墓碑不绑定回位动画")
	field.set_focus(Vector2(202, 182), true)
	field.present_motion(poses, 0, 6.0, {}, {4: Vector2(9, 0)}, -1, {})
	assert_eq(field.actor_render_position(1) + field.camera, enemy)
	assert_eq(field.actor_render_position(4) + field.camera, ally)
	assert_ne(field.actor_shift(0), Vector2.ZERO, "存活的行动者照常后退")
	balls[0] = {}
	balls[4].hp = 1
	field.present(balls, poses, poses, -1, "command", 3, -1, [], [], 6.0)
	assert_eq(field.actor_render_position(1) + field.camera, enemy, "捕获其他精灵后墓碑不换位")
	assert_true(field.scene_motion_targets(balls, 3).has(4))
	assert_ne(field.actor_shift(4), Vector2.ZERO, "复活后重新参与后退")


func test_grave_keeps_each_units_direction_and_species() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	add_child_autofree(field)
	field.configure(AssetCatalog)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var specs: Array[Dictionary] = [
		{"slot": 0, "species": 13, "direction": 0},
		{"slot": 2, "species": 42, "direction": BattleSide.Code.PLAYER},
		{"slot": 3, "species": 35, "direction": BattleSide.Code.PLAYER},
		{"slot": 5, "species": 13, "direction": 0},
	]
	var balls: Array = []
	for index in 6:
		balls.append({})
	for spec: Dictionary in specs:
		var ball: Dictionary = Battle.make_ball(catalog,
			[int(spec.species), 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		ball.hp = 0
		ball.direction = int(spec.direction)
		balls[int(spec.slot)] = ball
	var poses: Array[Dictionary] = []
	var auxiliary: Array[Dictionary] = []
	field.present(balls, poses, auxiliary, -1, "command", -1, -1)
	var identities: Array[String] = []
	var directions: Array[int] = []
	var source_directions: Array[int] = []
	for spec: Dictionary in specs:
		var slot: int = int(spec.slot)
		var state: Dictionary = field._actors[slot].battle_pose.monster.playback_state()
		identities.append(String(state.identity))
		directions.append(int(state.direction))
		source_directions.append(int(balls[slot].direction))
	assert_eq(identities, ["special/battle_grave", "special/battle_grave",
		"special/battle_grave", "special/battle_grave"], "不同槽位和物种阵亡都换墓碑")
	assert_eq(directions, [0, BattleSide.Code.PLAYER, BattleSide.Code.PLAYER, 0],
		"敌我墓碑沿用对象自身朝向，友方镜像、敌方正向")
	assert_eq(source_directions, directions, "墓碑表现不回写战斗对象的朝向状态")


func test_damage_numbers_draw_above_the_backdrop_layers() -> void:
	var order := _sibling_order()
	assert_gt(int(order["Popups"]), int(order["BackdropFront"]), "伤害数字排在背景前景层之后")
	assert_gt(int(order["Popups"]), int(order["Top"]), "伤害数字排在背景顶层层之后")


func test_damage_number_uses_victim_object_x_in_both_directions() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	add_child_autofree(field)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var ball: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var number: Control = field._next_popup()
	for direction: int in [BattleSide.Code.PLAYER, BattleSide.Code.ENEMY]:
		ball.direction = direction
		field._actors[0].present(ball, {"action": 0})
		field._actors[0].position = Vector2(100, 100)
		assert_gt(absf(field.actor_bounds(0).get_center().x -
			field.actor_render_position(0).x), 0.01, "非对称贴图能区分包围盒中心和对象坐标")
		for damage: int in [10, 0, -10]:
			field._popup_cursor = 0
			field._show_popups([{"target": 0, "damage": damage}], [ball])
			assert_almost_eq(number.position.x, field.actor_render_position(0).x, 0.01,
				"伤害、MISS 和治疗都沿用受击对象横坐标，不随朝向偏移")


func test_hud_exit_interpolates_and_finishes_at_scene_end() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	add_child_autofree(field)
	watch_signals(field)
	field.start_hud_exit()
	var player: AnimationPlayer = field._hud_exit_player
	player.advance(0.075)
	assert_false(field.hud_exited())
	var animation := player.get_animation(&"exit")
	assert_almost_eq(float(animation.value_track_interpolate(0, 0.075)), 2.5, 0.001)
	player.advance(0.326)
	assert_true(field.hud_exited())
	assert_signal_emit_count(field, "hud_exit_finished", 1)
	field.reset_hud()
	assert_true(field.hud_exited(), "复位不能残留正在退场的状态")


func test_capture_removes_only_caught_actor_and_vitals() -> void:
	var view: Control = _multi_actor_action(3, 0, "")
	var field: Control = view._field
	var captured_card: Control = $LayerBattle/Field/Hud/Enemy0
	var dead_card: Control = $LayerBattle/Field/Hud/Enemy1
	var acquired: Array[int] = []
	view.battle.allow_flee = true
	view.battle.hero_level = view.battle.balls[0].level
	view.battle.balls[1].hp = 0
	view._display_balls = view.battle.presentation_balls()
	view._progress = {"inventory": {5000: 1}}
	view.selected_item = {"id": 5000, "type": 5, "index": 0}
	view.target = 0
	var consumed := []
	view._consume_item = func(id: int, _count: int) -> bool:
		consumed.append(id)
		return true
	view._capture_monster = func(record: Dictionary) -> MonsterAcquisition.Outcome:
		acquired.append(record.species)
		return MonsterAcquisition.Outcome.OBTAINED
	view.phase = "target"
	view.selected_action = "capture"
	view.press("Enter")
	$LayerBattle/Field.target_accepted.emit(0)
	assert_eq(consumed, [], "投球动作结束以前不扣球")
	var player: AnimationPlayer = field.capture_sequence.player
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.advance(1.4)
	player.advance(1.04)
	assert_eq([consumed, acquired.size(), view.battle.is_captured(0)], [[5000], 0, false])
	player.advance(0.02)
	assert_eq([acquired, view.battle.is_captured(0)], [[35], true])
	assert_true(not field._actors[0].visible and not captured_card.visible)
	assert_true(field._actors[1].visible and dead_card.visible and field._actors[2].visible)
	assert_eq(field._actors[1].battle_pose.monster.playback_state().identity,
		"special/battle_grave", "捕获退场不影响其他阵亡对象保留墓碑")
	player.advance(0.55)
	assert_eq(view.phase, "capture_result")
	view.free()


func test_capture_scene_runs_throw_and_failure_on_its_own_clock() -> void:
	var scene := preload("res://game/battle/presentation/capture_sequence/capture_sequence.tscn")
	var sequence: Node2D = scene.instantiate()
	add_child_autofree(sequence)
	var player: AnimationPlayer = sequence.player
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var events := []
	sequence.entered.connect(func(): events.append("enter"))
	sequence.thrown.connect(func(): events.append("throw"))
	sequence.failed.connect(func(): events.append("fail"))
	sequence.finished.connect(func(): events.append("done"))
	var actor_scene := preload("res://game/battle/combat/actor/actor.tscn")
	var actors := [actor_scene.instantiate(), actor_scene.instantiate()]
	for actor in actors:
		add_child_autofree(actor)
	sequence.begin(actors, 0, Vector2.ZERO)
	player.advance(0.25)
	assert_eq([events.size(), actors[1].modulate.a, actors[1].motion_offset.x, sequence.hero.visible],
		[0, 0.0, -25.0, false])
	player.advance(1.15)
	assert_eq([events, actors[0].motion_offset], [["enter", "throw"], Vector2(121, 223)])
	sequence.play_result(false)
	player.advance(1.06)
	assert_eq([sequence.burst.action, actors[0].modulate.a, events.size()], [38, 0.0, 2])
	player.advance(0.4)
	assert_eq([events, actors[0].modulate.a], [["enter", "throw", "fail", "done"], 1.0])


func test_capture_hero_does_not_fade_again_before_throw() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	get_tree().root.add_child(field)
	field.capture_begin(0)
	var player: AnimationPlayer = field.capture_sequence.player
	player.advance(0.55)
	var hero: Node2D = field.capture_sequence.hero
	assert_eq(hero.modulate.a, 1.0, "主角入场后保持不透明")
	player.advance(0.06)
	for frame in range(2):
		hero.seek_frame(frame)
		var faded := 0
		for sprite: Sprite2D in hero.visible_sprites():
			if sprite.material is ShaderMaterial and \
					int(sprite.material.get_shader_parameter("native_mode")) == 14:
				faded += 1
		assert_eq(faded, 0, "投球前第 %d 帧不能再次按图层淡入" % frame)
	assert_eq(hero.modulate.a, 1.0, "投球时对象透明度保持不变")
	hero.seek_frame(6)
	var additive := 0
	for sprite: Sprite2D in hero.visible_sprites():
		if sprite.material is ShaderMaterial and \
				int(sprite.material.get_shader_parameter("native_mode")) == 22:
			additive += 1
	assert_gt(additive, 0, "锁定透明度不移除精灵球的加色效果")
	var ordinary: Node2D = MonsterScene.instantiate()
	get_tree().root.add_child(ordinary)
	ordinary.present("hero/h_b_01", 1, 0, false)
	var ordinary_fades := 0
	for sprite: Sprite2D in ordinary.visible_sprites():
		if sprite.material is ShaderMaterial and \
				int(sprite.material.get_shader_parameter("native_mode")) == 14:
			ordinary_fades += 1
	assert_gt(ordinary_fades, 0, "不影响未锁定的原始动画库")
	ordinary.free()
	field.free()
