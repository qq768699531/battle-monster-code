extends Node2D
## 新精灵的动作由场景内唯一的 AnimationPlayer 播放。

const ActorShadow = preload("res://engine/anim/actor_shadow/actor_shadow.gd")

signal hit_requested(hit_id: StringName)
signal clone_requested(clone_id: StringName)
signal sound_requested(sound_id: int)
signal sequence_finished

enum Action {
	BATTLE_IDLE,
	BATTLE_ATTACK,
	BATTLE_SKILL,
	BATTLE_DAMAGED,
	FIELD_FOLLOW,
	AWAKENED_IDLE,
	AWAKENED_ATTACK,
	AWAKENED_SKILL,
	AWAKENED_DAMAGED,
}

const ANIMATIONS: Array[StringName] = [
	&"battle_idle", &"battle_attack", &"battle_skill", &"battle_damaged", &"field_follow",
	&"awakened_idle", &"awakened_attack", &"awakened_skill", &"awakened_damaged",
]

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var body: Node2D = $Body
@onready var attack_effect: Sprite2D = $Body/CommonAttackEffect
@onready var shadow: ActorShadow = $ActorShadow
var _sequence: Array[StringName] = []
var _sequence_index := -1


func sprite_layers() -> Array[Node]:
	var layers: Array[Node] = shadow.sprite_layers()
	layers.append_array(body.get_children())
	return layers


func set_field_mode(field_mode: bool) -> void:
	shadow.set_field_mode(field_mode)


func set_shadow_visible(value: bool) -> void:
	shadow.set_shadow_visible(value)


func animation_configuration_error(has_awakened: bool, extra_clips: Array[StringName] = [],
		hit_events: Dictionary = {}, clone_clips: Dictionary = {}) -> String:
	var player := $AnimationPlayer as AnimationPlayer
	if $Body == null:
		return "Monster scene requires a Body node"
	if $Body/CommonAttackEffect == null:
		return "Monster scene requires a CommonAttackEffect node"
	if player == null:
		return "Monster scene requires an AnimationPlayer"
	if not player.animation_finished.is_connected(_on_animation_finished):
		return "Monster scene requires the animation_finished connection"
	var clips: Array[StringName] = [&"battle_idle", &"battle_damaged", &"field_follow"]
	if has_awakened:
		clips.append_array([&"awakened_idle", &"awakened_damaged"])
	clips.append_array(extra_clips)
	for clip: StringName in clips:
		if not player.has_animation(clip):
			return "Monster scene is missing animation: %s" % clip
		var animation := player.get_animation(clip)
		var error := _animation_event_error(animation, clip, hit_events, clone_clips)
		if not error.is_empty():
			return error
	return ""


func _animation_event_error(animation: Animation, clip: StringName,
		hit_events: Dictionary, clone_clips: Dictionary) -> String:
	for track: int in animation.get_track_count():
		if animation.track_get_type(track) != Animation.TYPE_METHOD or \
				animation.track_get_path(track) != NodePath("."):
			continue
		for key: int in animation.track_get_key_count(track):
			var error := _validate_animation_event(animation.track_get_key_value(track, key),
				clip, hit_events, clone_clips)
			if not error.is_empty():
				return error
	return ""


static func _validate_animation_event(call: Variant, clip: StringName,
		hit_events: Dictionary, clone_clips: Dictionary) -> String:
	if not call is Dictionary:
		return "Invalid monster animation event: %s" % clip
	var method: Variant = call.get("method", &"")
	if method not in [&"notify_hit", &"notify_clone", &"notify_sound"]:
		return ""
	var args: Variant = call.get("args", [])
	if not args is Array or args.size() != 1:
		return "Invalid monster animation event: %s" % clip
	if method == &"notify_sound":
		if not args[0] is int or args[0] < 0:
			return "Invalid monster animation event: %s" % clip
		return ""
	if not (args[0] is String or args[0] is StringName):
		return "Invalid monster animation event: %s" % clip
	var event_id := String(args[0])
	if event_id.is_empty() or \
			(method == &"notify_hit" and not hit_events.has(event_id)) or \
			(method == &"notify_clone" and not clone_clips.has(event_id)):
		return "Undefined monster animation event: %s" % event_id
	return ""


func play_action(action: Action) -> void:
	if action < 0 or action >= ANIMATIONS.size():
		push_error("Invalid monster animation action: %s" % action)
		return
	play_clip(ANIMATIONS[action], action == Action.FIELD_FOLLOW)


func play_clip(animation: StringName, field_mode: bool = false) -> void:
	if not animation_player.has_animation(animation):
		push_error("Monster scene is missing animation: %s" % animation)
		return
	_sequence.clear()
	_sequence_index = -1
	body.position = Vector2.ZERO
	attack_effect.hide()
	set_field_mode(field_mode)
	animation_player.play(animation)


func play_sequence(clips: Array[StringName]) -> bool:
	var error := sequence_error(clips)
	if not error.is_empty():
		push_error(error)
		return false
	_sequence = clips.duplicate()
	_sequence_index = 0
	animation_player.stop()
	body.position = Vector2.ZERO
	attack_effect.hide()
	set_field_mode(false)
	animation_player.play(_sequence[0])
	return true


func sequence_error(clips: Array[StringName]) -> String:
	if clips.is_empty():
		return "Monster action sequence is empty"
	for clip: StringName in clips:
		if not animation_player.has_animation(clip):
			return "Monster scene is missing animation: %s" % clip
		if animation_player.get_animation(clip).loop_mode != Animation.LOOP_NONE:
			return "Monster action sequence cannot loop: %s" % clip
	return ""


## 命中目标池在行动开始时建立，因此连同会被创建的分身一起读取方法轨。
func sequence_events(clips: Array[StringName], clone_clips: Dictionary) -> Dictionary:
	var pending: Array[StringName] = clips.duplicate()
	var visited := {}
	var hits: Array[String] = []
	var clones: Array[String] = []
	while not pending.is_empty():
		var clip: StringName = pending.pop_front()
		if visited.has(clip):
			continue
		visited[clip] = true
		var animation := animation_player.get_animation(clip)
		_collect_sequence_events(animation, clone_clips, pending, hits, clones)
	return {"hits": hits, "clones": clones}


static func _collect_sequence_events(animation: Animation, clone_clips: Dictionary,
		pending: Array[StringName], hits: Array[String], clones: Array[String]) -> void:
	for track: int in animation.get_track_count():
		if animation.track_get_type(track) != Animation.TYPE_METHOD or \
				animation.track_get_path(track) != NodePath("."):
			continue
		for key: int in animation.track_get_key_count(track):
			var call: Dictionary = animation.track_get_key_value(track, key)
			var method: StringName = call.get("method", &"")
			var args: Array = call.get("args", [])
			if args.size() != 1 or method not in [&"notify_hit", &"notify_clone"]:
				continue
			var event_id := String(args[0])
			if method == &"notify_hit" and not hits.has(event_id):
				hits.append(event_id)
			if method == &"notify_clone" and clone_clips.has(event_id) and not clones.has(event_id):
				clones.append(event_id)
			if method == &"notify_clone" and clone_clips.has(event_id):
				pending.append(clone_clips[event_id])


func _on_animation_finished(animation: StringName) -> void:
	if _sequence_index < 0 or animation != _sequence[_sequence_index]:
		return
	_sequence_index += 1
	if _sequence_index < _sequence.size():
		animation_player.play(_sequence[_sequence_index])
	else:
		_sequence.clear()
		_sequence_index = -1
		sequence_finished.emit()


func notify_hit(hit_id: StringName) -> void:
	hit_requested.emit(hit_id)


func notify_clone(clone_id: StringName) -> void:
	clone_requested.emit(clone_id)


func notify_sound(sound_id: int) -> void:
	sound_requested.emit(sound_id)
