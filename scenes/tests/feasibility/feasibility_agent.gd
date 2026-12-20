class_name FeasibilityAgent
extends Node2D
## Combat-logic agent using grouped cropped atlases + real per-gear texture sets.

const MOVE_SPEED := 90.0
const ISO_Y_SCALE := 0.5
const CELL := 128

var lib ## FeasibilityAnimLibrary
var anim_helper ## StressCombatAnim
var layer_count: int = 1
var gear_id: int = 0
var gear_set_count: int = 8
var arena_half: Vector2 = Vector2(900, 500)
## When > 0, gear swaps on this interval during runtime (cache-pressure mode).
var force_gear_swap_sec: float = 0.0
## When true, open groups without pinning all atlases (stream per frame via cache).
var stream_atlases: bool = false

var _facing = 2 ## South
var _move_dir = 2
var _stance: String = "top"
var _pending_stance: String = ""
var _moving: bool = false
var _desired_moving: bool = true
var _desired_move_vec: Vector2 = Vector2(0, 1)

var _transition_active: bool = false
var _transition_from: String = ""
var _transition_to: String = ""
var _transition_kind: String = ""
var _transition_phase: int = 0
var _transition_move_dir: String = ""
var _transition_progress: float = 0.0
var _resume_walk_norm: float = -1.0
var _current_anim: String = ""

var _ai_move_timer: float = 0.0
var _ai_facing_timer: float = 0.0
var _ai_stance_timer: float = 0.0
var _ai_stop_timer: float = 0.0
var _ai_gear_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

var _layers: Array[Sprite2D] = []
var _frame_i: int = 0
var _frame_age: float = 0.0
var _anim_def: Dictionary = {}
var gear_swaps: int = 0


func setup(
	p_lib,
	p_helper,
	p_layers: int,
	p_seed: int,
	p_arena: Vector2,
	p_gear: int,
	p_gear_sets: int = 8,
	p_force_gear_swap_sec: float = 0.0
) -> void:
	lib = p_lib
	anim_helper = p_helper
	layer_count = clampi(p_layers, 1, 8)
	gear_set_count = maxi(p_gear_sets, 1)
	gear_id = posmod(p_gear, gear_set_count)
	force_gear_swap_sec = p_force_gear_swap_sec
	stream_atlases = force_gear_swap_sec > 0.0
	arena_half = p_arena
	_rng.seed = p_seed
	_stance = str(anim_helper.STANCES[_rng.randi() % 3])
	_facing = _rng.randi() % 8
	_move_dir = _facing
	_rebuild_layers()
	_schedule_ai()
	lib.ensure_group("idle", gear_id, not stream_atlases)
	_play(anim_helper.idle_name(_stance, _facing), true)


func _rebuild_layers() -> void:
	for c in get_children():
		c.queue_free()
	_layers.clear()
	# Layers are visual stacks only. Gear identity comes from distinct texture sets,
	# not from recoloring a shared sprite.
	var layer_alpha := [1.0, 0.92, 0.88, 0.84, 0.80, 0.76, 0.72, 0.68]
	for i in layer_count:
		var spr := Sprite2D.new()
		spr.centered = false
		spr.z_index = i
		spr.modulate = Color(1, 1, 1, float(layer_alpha[i % layer_alpha.size()]))
		add_child(spr)
		_layers.append(spr)


func set_gear(id: int) -> void:
	var next := posmod(id, gear_set_count)
	if next == gear_id:
		next = posmod(gear_id + 1, gear_set_count)
	gear_id = next
	gear_swaps += 1
	# Keep layer nodes; only texture set changes.
	if not _current_anim.is_empty():
		var g: String = str(lib.group_for_anim(_current_anim))
		if not g.is_empty():
			lib.ensure_group(g, gear_id, not stream_atlases)
	_apply_current_frame(true)


func _schedule_ai() -> void:
	_ai_move_timer = _rng.randf_range(0.4, 1.6)
	_ai_facing_timer = _rng.randf_range(0.3, 1.2)
	_ai_stance_timer = _rng.randf_range(0.8, 2.4)
	_ai_stop_timer = _rng.randf_range(1.5, 4.0)
	if force_gear_swap_sec > 0.0:
		_ai_gear_timer = _rng.randf_range(0.15, maxf(0.35, force_gear_swap_sec))
	else:
		_ai_gear_timer = _rng.randf_range(2.0, 5.0)
	_pick_move()


func _pick_move() -> void:
	var a := _rng.randf() * TAU
	_desired_move_vec = Vector2(cos(a), sin(a) * ISO_Y_SCALE).normalized()
	_desired_moving = true


func _process(delta: float) -> void:
	_update_ai(delta)
	_apply_motion(delta)
	if _transition_active:
		_update_transition()
	else:
		_update_loco()
	_advance_anim(delta)


func _update_ai(delta: float) -> void:
	_ai_move_timer -= delta
	_ai_facing_timer -= delta
	_ai_stance_timer -= delta
	_ai_stop_timer -= delta
	_ai_gear_timer -= delta
	if _ai_move_timer <= 0.0:
		_pick_move()
		_ai_move_timer = _rng.randf_range(0.4, 1.6)
	if _ai_facing_timer <= 0.0:
		_facing = _rng.randi() % 8
		_ai_facing_timer = _rng.randf_range(0.3, 1.3)
	if _ai_stance_timer <= 0.0:
		var next: String = str(anim_helper.STANCES[_rng.randi() % 3])
		if next != _stance:
			if _transition_active:
				_pending_stance = next
			else:
				_begin_transition(next)
		_ai_stance_timer = _rng.randf_range(0.9, 2.6)
	if _ai_stop_timer <= 0.0:
		_desired_moving = not _desired_moving
		if _desired_moving:
			_pick_move()
		_ai_stop_timer = _rng.randf_range(1.5, 4.0)
	if _ai_gear_timer <= 0.0:
		set_gear(_rng.randi() % gear_set_count)
		if force_gear_swap_sec > 0.0:
			_ai_gear_timer = force_gear_swap_sec
		else:
			_ai_gear_timer = _rng.randf_range(2.5, 6.0)


func _apply_motion(delta: float) -> void:
	_moving = _desired_moving and _desired_move_vec != Vector2.ZERO
	if _moving:
		_move_dir = StressCombatAnim.direction_from_vector(_desired_move_vec, _move_dir)
		position += _desired_move_vec * MOVE_SPEED * delta
	var p := position
	var bounced := false
	if absf(p.x) > arena_half.x:
		p.x = signf(p.x) * arena_half.x
		_desired_move_vec.x *= -1.0
		bounced = true
	if absf(p.y) > arena_half.y:
		p.y = signf(p.y) * arena_half.y
		_desired_move_vec.y *= -1.0
		bounced = true
	if bounced:
		position = p
		_desired_move_vec = _desired_move_vec.normalized()


func _update_loco() -> void:
	if _moving:
		lib.ensure_group("walk", gear_id, not stream_atlases)
		var rel: String = anim_helper.relative_move_name(_move_dir, _facing)
		_play(anim_helper.walk_name(rel, _stance, _facing), true, _resume_walk_norm)
		_resume_walk_norm = -1.0
	else:
		lib.ensure_group("idle", gear_id, not stream_atlases)
		_play(anim_helper.idle_name(_stance, _facing), true)


func _begin_transition(to_stance: String) -> void:
	var from_st := _stance
	_transition_from = from_st
	_transition_to = to_stance
	_transition_progress = 0.0
	if _moving:
		_transition_kind = "walk"
		lib.ensure_group("walk_tr", gear_id, not stream_atlases)
		_transition_move_dir = anim_helper.relative_move_name(_move_dir, _facing)
		var walk_norm := _frame_norm()
		_transition_phase = anim_helper.pick_phase_index(
			_transition_move_dir, from_st, to_stance, walk_norm
		)
		_resume_walk_norm = anim_helper.phase_end_norm(
			_transition_move_dir, from_st, to_stance, _transition_phase
		)
		_transition_active = true
		_play(
			anim_helper.walk_tr_name(
				_transition_move_dir, from_st, to_stance, _transition_phase, _facing
			),
			false
		)
	else:
		_transition_kind = "spot"
		lib.ensure_group("spot", gear_id, not stream_atlases)
		_transition_active = true
		_play(anim_helper.spot_name(from_st, to_stance, _facing), false)
	_stance = to_stance


func _update_transition() -> void:
	if _anim_def.is_empty():
		_finish_transition()
		return
	var frames: Array = _anim_def.get("frames", [])
	if frames.size() > 1:
		_transition_progress = float(_frame_i) / float(frames.size() - 1)
	if _transition_kind == "walk" and _moving:
		var new_move: String = anim_helper.relative_move_name(_move_dir, _facing)
		var clip: String = anim_helper.walk_tr_name(
			new_move, _transition_from, _transition_to, _transition_phase, _facing
		)
		if new_move != _transition_move_dir or clip != _current_anim:
			_transition_move_dir = new_move
			_play(clip, false, _transition_progress)
	elif _transition_kind == "spot":
		var clip2: String = anim_helper.spot_name(_transition_from, _transition_to, _facing)
		if clip2 != _current_anim:
			_play(clip2, false, _transition_progress)


func _finish_transition() -> void:
	_transition_active = false
	if not _pending_stance.is_empty() and _pending_stance != _stance:
		var n := _pending_stance
		_pending_stance = ""
		_begin_transition(n)
		return
	_pending_stance = ""
	_update_loco()


func _frame_norm() -> float:
	var frames: Array = _anim_def.get("frames", [])
	if frames.size() <= 1:
		return 0.0
	return float(_frame_i) / float(frames.size() - 1)


func _play(anim_name: String, loop: bool, progress_norm: float = -1.0) -> void:
	if anim_name == _current_anim and progress_norm < 0.0:
		return
	var g: String = str(lib.group_for_anim(anim_name))
	if g.is_empty():
		return
	lib.ensure_group(g, gear_id, not stream_atlases)
	_anim_def = lib.get_anim(anim_name)
	if _anim_def.is_empty():
		return
	_anim_def = _anim_def.duplicate(true)
	_anim_def["loop"] = loop
	_current_anim = anim_name
	var frames: Array = _anim_def.get("frames", [])
	if progress_norm >= 0.0 and frames.size() > 0:
		_frame_i = clampi(
			int(round(clampf(progress_norm, 0.0, 0.999) * float(frames.size()))),
			0,
			frames.size() - 1
		)
	else:
		_frame_i = 0
	_frame_age = 0.0
	_apply_current_frame(true)


func _advance_anim(delta: float) -> void:
	if _anim_def.is_empty():
		return
	var frames: Array = _anim_def.get("frames", [])
	if frames.is_empty():
		return
	var speed: float = float(_anim_def.get("speed", 12.0))
	var dur: float = float(frames[_frame_i].get("duration", 1.0))
	_frame_age += delta * speed
	while _frame_age >= dur:
		_frame_age -= dur
		if _frame_i >= frames.size() - 1:
			if _transition_active:
				_finish_transition()
				return
			if bool(_anim_def.get("loop", true)):
				_frame_i = 0
			else:
				return
		else:
			_frame_i += 1
		dur = float(frames[_frame_i].get("duration", 1.0))
		_apply_current_frame(false)


func _apply_current_frame(_force: bool) -> void:
	var frames: Array = _anim_def.get("frames", [])
	if frames.is_empty() or _frame_i >= frames.size():
		return
	var fr: Dictionary = frames[_frame_i]
	var tex: Texture2D = lib.make_frame_texture(fr, gear_id)
	if tex == null:
		return
	var ox := int(fr["ox"])
	var oy := int(fr["oy"])
	var off := Vector2(-CELL * 0.5 + float(ox), -CELL * 0.5 + float(oy))
	for spr in _layers:
		spr.texture = tex
		spr.position = off
