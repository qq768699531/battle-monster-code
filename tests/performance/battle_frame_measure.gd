extends Node
## Uncapped real-renderer battle measurement; run with --disable-vsync --max-fps 0
## and a wall-clock timeout. Frame intervals include waiting and are not GPU time.

const BattleScene: PackedScene = preload("res://game/battle/combat/battle.tscn")
const Battle = preload("res://game/battle/combat/battle.gd")
const BattleView = preload("res://game/battle/presentation/battle_view/battle_view.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const BattlePose = preload("res://game/battle/presentation/pose/pose.gd")
const WARMUP_FRAMES: int = 120
const SAMPLE_FRAMES: int = 300
const RUNS: int = 3


func _ready() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var enemies: Array = []
	var party: Array = []
	for species: int in [0, 17, 62]:
		enemies.append(Battle.make_ball(catalog, [species, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0))
		party.append(Battle.make_ball(catalog, [species, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1))
	var battle: Battle = Battle.new(enemies, party, func(_limit: int) -> int: return 0)
	var view: BattleView = BattleScene.instantiate()
	add_child(view)
	if not view.start(battle, null, AssetCatalog):
		push_error("Battle frame measurement could not start the battle")
		get_tree().quit(1)
		return
	view._display_balls = battle.presentation_balls()
	view._action.reset_poses(battle.balls)
	view._refresh_display()
	var viewport: RID = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	for frame: int in WARMUP_FRAMES:
		await RenderingServer.frame_post_draw
	if not _report_visible_actors():
		get_tree().quit(1)
		return
	for run: int in RUNS:
		await _measure_run(run, viewport)
	get_tree().quit()


func _report_visible_actors() -> bool:
	var actors: int = 0
	var layers: int = 0
	for node: Node in get_tree().get_nodes_in_group("monster_animation"):
		var actor: MonsterAnimation = node as MonsterAnimation
		if actor.get_parent() is BattlePose and actor.is_visible_in_tree() \
				and not actor.visible_sprites().is_empty():
			actors += 1
			layers += actor.visible_sprites().size()
	print("BENCH visible_actors=%d visible_layers=%d" % [actors, layers])
	if actors < 6:
		push_error("Battle frame measurement requires six visible monsters")
		return false
	return true


func _measure_run(run: int, viewport: RID) -> void:
	var values: Array[float] = []
	var gpu: Array[float] = []
	var cpu: Array[float] = []
	var previous: int = Time.get_ticks_usec()
	for frame: int in SAMPLE_FRAMES:
		await RenderingServer.frame_post_draw
		var current: int = Time.get_ticks_usec()
		values.append(float(current - previous) / 1000.0)
		previous = current
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
	values.sort()
	gpu.sort()
	cpu.sort()
	var total: float = 0.0
	for value: float in values:
		total += value
	print("BENCH run=%d mean=%.3f p50=%.3f p95=%.3f p99=%.3f max=%.3f render_cpu95=%.3f gpu95=%.3f" %
		[run, total / SAMPLE_FRAMES, values[150], values[285], values[297], values[299], cpu[285], gpu[285]])
