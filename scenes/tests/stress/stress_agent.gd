class_name StressAgent
extends CharacterBody2D
## Autonomous combat agent for stress testing.
## Animation contract mirrors sword_combat_player.gd.
## Character state is computed once per agent; layers only display it.

const MOVE_SPEED := 90.0
const ISO_Y_SCALE := 0.5

enum SimMode {
	FULL, ## C: AI + anim + move_and_slide
	ANIM_ONLY, ## A: AI + anim, no movement
	MOVE_NO_COLLIDE, ## B: AI + anim + position integrate, no move_and_slide
}

## When true: old layer path (play/sync every layer every physics tick).
var legacy_layer_path: bool = false
var sim_mode: SimMode = SimMode.FULL

var anim_lib: StressCombatAnim
var layer_count: int = 1
var arena_half: Vector2 = Vector2(900, 500)

var _facing: StressCombatAnim.Direction = StressCombatAnim.Direction.SOUTH
var _move_dir: StressCombatAnim.Direction = StressCombatAnim.Direction.SOUTH
var _stance: String = "top"
var _pending_stance: String = ""
var _moving: bool = false
var _desired_moving: bool = true
var _desired_move_vec: Vector2 = Vector2(0, 1)

var _transition_active: bool = false
var _transition_from: String = ""
var _transition_to: String = ""
var _transition_kind: String = "" ## "spot" | "walk"
var _transition_phase: int = 0
var _transition_move_dir: String = ""
var _transition_progress: float = 0.0
var _resume_walk_norm: float = -1.0
var _current_anim: String = ""
var _current_loop: bool = true
var _last_synced_frame: int = -1

var _ai_move_timer: float = 0.0
var _ai_facing_timer: float = 0.0
var _ai_stance_timer: float = 0.0
var _ai_stop_timer: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _layers: Array[CanvasItem] = [] ## body=AnimatedSprite2D; slaves=Sprite2D (opt) or AnimatedSprite2D (legacy)
var _body: AnimatedSprite2D
var _slave_sprites: Array[Sprite2D] = []

## Per-frame profile (usec), reset by harness each sample frame.
var prof_ai_usec: int = 0
var prof_motion_usec: int = 0
var prof_anim_usec: int = 0
var prof_play_usec: int = 0
var prof_sync_usec: int = 0


func setup(
	p_anim: StressCombatAnim,
	frames: SpriteFrames,
	p_layer_count: int,
	p_seed: int,
	p_arena: Vector2,
	p_sim_mode: SimMode = SimMode.FULL,
	p_legacy: bool = false
) -> void:
	anim_lib = p_anim
	layer_count = clampi(p_layer_count, 1, 8)
	arena_half = p_arena
	sim_mode = p_sim_mode
	legacy_layer_path = p_legacy
	_rng.seed = p_seed
	_stance = StressCombatAnim.STANCES[_rng.randi() % 3]
	_facing = (_rng.randi() % 8) as StressCombatAnim.Direction
	_move_dir = _facing
	_rebuild_layers(frames)
	_schedule_ai()
	_apply_animation(anim_lib.idle_name(_stance, _facing), true)


func _layer_modulate(i: int) -> Color:
	match i:
		0:
			return Color(1, 1, 1, 1)
		1:
			return Color(1.0, 0.75, 0.75, 0.85)
		2:
			return Color(0.75, 1.0, 0.75, 0.85)
		3:
			return Color(0.75, 0.85, 1.0, 0.85)
		4:
			return Color(1.0, 1.0, 0.7, 0.8)
		5:
			return Color(1.0, 0.7, 1.0, 0.8)
		6:
			return Color(0.7, 1.0, 1.0, 0.8)
		_:
			return Color(0.9, 0.9, 0.9, 0.75)


func _rebuild_layers(frames: SpriteFrames) -> void:
	for child in get_children():
		if child is AnimatedSprite2D or (child is Sprite2D and str(child.name).begins_with("Layer")):
			child.free()
	_layers.clear()
	_slave_sprites.clear()
	# Body always AnimatedSprite2D — single animation timeline.
	_body = AnimatedSprite2D.new()
	_body.name = "Layer0"
	_body.sprite_frames = frames
	_body.centered = true
	_body.modulate = _layer_modulate(0)
	_body.z_index = 0
	add_child(_body)
	_layers.append(_body)
	for i in range(1, layer_count):
		if legacy_layer_path:
			var spr := AnimatedSprite2D.new()
			spr.name = "Layer%d" % i
			spr.sprite_frames = frames
			spr.centered = true
			spr.modulate = _layer_modulate(i)
			spr.z_index = i
			add_child(spr)
			_layers.append(spr)
		else:
			# Display-only slave: same atlas frame as body, no play()/timeline.
			var slave := Sprite2D.new()
			slave.name = "Layer%d" % i
			slave.centered = true
			slave.modulate = _layer_modulate(i)
			slave.z_index = i
			add_child(slave)
			_layers.append(slave)
			_slave_sprites.append(slave)


func apply_unique_layer_textures(unique_textures: Array) -> void:
	if unique_textures.is_empty():
		return
	for child in get_children():
		if child is Sprite2D and str(child.name).begins_with("UniqueGear"):
			child.free()
	for i in layer_count:
		var tex: Texture2D = unique_textures[mini(i, unique_textures.size() - 1)]
		var gear := Sprite2D.new()
		gear.name = "UniqueGear%d" % i
		gear.texture = tex
		gear.region_enabled = true
		gear.region_rect = Rect2(0, 0, 128, 128)
		gear.centered = true
		gear.z_index = 20 + i
		gear.modulate = Color(1, 1, 1, 0.35)
		add_child(gear)


func _schedule_ai() -> void:
	_ai_move_timer = _rng.randf_range(0.4, 1.8)
	_ai_facing_timer = _rng.randf_range(0.3, 1.2)
	_ai_stance_timer = _rng.randf_range(0.8, 2.5)
	_ai_stop_timer = _rng.randf_range(2.0, 5.0)
	_pick_move_vector()


func _pick_move_vector() -> void:
	var angle := _rng.randf() * TAU
	_desired_move_vec = Vector2(cos(angle), sin(angle) * ISO_Y_SCALE).normalized()
	_desired_moving = true


func reset_profile() -> void:
	prof_ai_usec = 0
	prof_motion_usec = 0
	prof_anim_usec = 0
	prof_play_usec = 0
	prof_sync_usec = 0


func _physics_process(delta: float) -> void:
	## Legacy path kept all work here (inflates TIME_PHYSICS_PROCESS with layers).
	if legacy_layer_path:
		_tick_legacy(delta)
		return
	# Optimized: only motion that must couple to physics step.
	if sim_mode == SimMode.FULL:
		var t0 := Time.get_ticks_usec()
		_apply_motion_physics()
		prof_motion_usec += Time.get_ticks_usec() - t0


func _process(delta: float) -> void:
	if legacy_layer_path:
		return
	var t0 := Time.get_ticks_usec()
	_update_ai(delta)
	prof_ai_usec += Time.get_ticks_usec() - t0

	if sim_mode == SimMode.MOVE_NO_COLLIDE:
		t0 = Time.get_ticks_usec()
		_apply_motion_integrate(delta)
		prof_motion_usec += Time.get_ticks_usec() - t0
	elif sim_mode == SimMode.ANIM_ONLY:
		_moving = _desired_moving and _desired_move_vec != Vector2.ZERO
		if _moving:
			_move_dir = StressCombatAnim.direction_from_vector(_desired_move_vec, _move_dir)

	t0 = Time.get_ticks_usec()
	if _transition_active:
		_update_transition()
	else:
		_update_locomotion_or_idle()
	prof_anim_usec += Time.get_ticks_usec() - t0

	t0 = Time.get_ticks_usec()
	_sync_slave_layers_if_needed()
	prof_sync_usec += Time.get_ticks_usec() - t0


func _tick_legacy(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_update_ai(delta)
	prof_ai_usec += Time.get_ticks_usec() - t0

	t0 = Time.get_ticks_usec()
	match sim_mode:
		SimMode.ANIM_ONLY:
			_moving = _desired_moving and _desired_move_vec != Vector2.ZERO
			if _moving:
				_move_dir = StressCombatAnim.direction_from_vector(_desired_move_vec, _move_dir)
		SimMode.MOVE_NO_COLLIDE:
			_apply_motion_integrate(delta)
		_:
			_apply_motion_physics()
	prof_motion_usec += Time.get_ticks_usec() - t0

	t0 = Time.get_ticks_usec()
	if _transition_active:
		_update_transition()
	else:
		_update_locomotion_or_idle()
	prof_anim_usec += Time.get_ticks_usec() - t0

	t0 = Time.get_ticks_usec()
	_sync_layer_frames_legacy()
	prof_sync_usec += Time.get_ticks_usec() - t0


func _update_ai(delta: float) -> void:
	_ai_move_timer -= delta
	_ai_facing_timer -= delta
	_ai_stance_timer -= delta
	_ai_stop_timer -= delta
	if _ai_move_timer <= 0.0:
		_pick_move_vector()
		_ai_move_timer = _rng.randf_range(0.4, 1.8)
	if _ai_facing_timer <= 0.0:
		_facing = (_rng.randi() % 8) as StressCombatAnim.Direction
		_ai_facing_timer = _rng.randf_range(0.3, 1.4)
	if _ai_stance_timer <= 0.0:
		var next: String = str(StressCombatAnim.STANCES[_rng.randi() % 3])
		if next != _stance:
			if _transition_active:
				_pending_stance = next
			else:
				_begin_stance_transition(next)
		_ai_stance_timer = _rng.randf_range(0.9, 2.8)
	if _ai_stop_timer <= 0.0:
		_desired_moving = not _desired_moving
		if _desired_moving:
			_pick_move_vector()
		_ai_stop_timer = _rng.randf_range(1.5, 4.0)


func _apply_motion_physics() -> void:
	_moving = _desired_moving and _desired_move_vec != Vector2.ZERO
	if _moving:
		_move_dir = StressCombatAnim.direction_from_vector(_desired_move_vec, _move_dir)
		velocity = _desired_move_vec * MOVE_SPEED
	else:
		velocity = Vector2.ZERO
	move_and_slide()
	_clamp_arena()


func _apply_motion_integrate(delta: float) -> void:
	_moving = _desired_moving and _desired_move_vec != Vector2.ZERO
	if _moving:
		_move_dir = StressCombatAnim.direction_from_vector(_desired_move_vec, _move_dir)
		global_position += _desired_move_vec * MOVE_SPEED * delta
	_clamp_arena()


func _clamp_arena() -> void:
	var p := global_position
	var bounced := false
	if absf(p.x) > arena_half.x:
		p.x = signf(p.x) * arena_half.x
		_desired_move_vec.x = -_desired_move_vec.x
		bounced = true
	if absf(p.y) > arena_half.y:
		p.y = signf(p.y) * arena_half.y
		_desired_move_vec.y = -_desired_move_vec.y
		bounced = true
	if bounced:
		global_position = p
		_desired_move_vec = _desired_move_vec.normalized()


func _update_locomotion_or_idle() -> void:
	if anim_lib == null or _body == null or _body.sprite_frames == null:
		return
	if _moving:
		var rel := anim_lib.relative_move_name(_move_dir, _facing)
		_apply_animation(anim_lib.walk_name(rel, _stance, _facing), true, _resume_walk_norm)
		_resume_walk_norm = -1.0
	else:
		_apply_animation(anim_lib.idle_name(_stance, _facing), true)


func _begin_stance_transition(to_stance: String) -> void:
	var from_stance := _stance
	_transition_from = from_stance
	_transition_to = to_stance
	_transition_progress = 0.0
	if _moving:
		_transition_kind = "walk"
		_transition_move_dir = anim_lib.relative_move_name(_move_dir, _facing)
		var walk_norm := _current_walk_norm()
		_transition_phase = anim_lib.pick_phase_index(
			_transition_move_dir, from_stance, to_stance, walk_norm
		)
		_resume_walk_norm = anim_lib.phase_end_norm(
			_transition_move_dir, from_stance, to_stance, _transition_phase
		)
		var clip := anim_lib.walk_tr_name(
			_transition_move_dir, from_stance, to_stance, _transition_phase, _facing
		)
		_transition_active = true
		_apply_animation(clip, false)
	else:
		_transition_kind = "spot"
		_transition_move_dir = ""
		_transition_phase = 0
		_resume_walk_norm = 0.0
		_transition_active = true
		_apply_animation(anim_lib.spot_name(from_stance, to_stance, _facing), false)
	_stance = to_stance


func _update_transition() -> void:
	var frames := _frame_count(_current_anim)
	if not _body.is_playing() or _body.frame >= frames - 1:
		_finish_transition()
		return
	if frames > 1:
		_transition_progress = float(_body.frame) / float(frames - 1)
	else:
		_transition_progress = 1.0

	if _transition_kind == "walk" and _moving:
		var new_move := anim_lib.relative_move_name(_move_dir, _facing)
		var clip := anim_lib.walk_tr_name(
			new_move, _transition_from, _transition_to, _transition_phase, _facing
		)
		if new_move != _transition_move_dir or clip != _current_anim:
			_transition_move_dir = new_move
			_apply_animation(clip, false, _transition_progress)
	elif _transition_kind == "spot":
		var clip := anim_lib.spot_name(_transition_from, _transition_to, _facing)
		if clip != _current_anim:
			_apply_animation(clip, false, _transition_progress)


func _finish_transition() -> void:
	_transition_active = false
	_transition_progress = 0.0
	if not _pending_stance.is_empty() and _pending_stance != _stance:
		var next := _pending_stance
		_pending_stance = ""
		_begin_stance_transition(next)
		return
	_pending_stance = ""
	if _moving:
		_update_locomotion_or_idle()
	else:
		_resume_walk_norm = -1.0
		_apply_animation(anim_lib.idle_name(_stance, _facing), true)


func _current_walk_norm() -> float:
	if not _current_anim.begins_with("sword_walk_") or "_tr_" in _current_anim:
		return 0.0
	var frames := _frame_count(_current_anim)
	if frames <= 1:
		return 0.0
	return float(_body.frame) / float(frames)


func _frame_count(anim_name: String) -> int:
	if _body == null or _body.sprite_frames == null:
		return 1
	if not _body.sprite_frames.has_animation(anim_name):
		return 1
	return maxi(1, _body.sprite_frames.get_frame_count(anim_name))


func _apply_animation(anim_name: String, loop: bool, progress_norm: float = -1.0) -> void:
	if legacy_layer_path:
		_play_synced_legacy(anim_name, loop, progress_norm)
		return
	if _body == null or _body.sprite_frames == null:
		return
	if not _body.sprite_frames.has_animation(anim_name):
		return
	var same := anim_name == _current_anim and _body.animation == anim_name
	if same and progress_norm < 0.0 and _current_loop == loop:
		return

	var t0 := Time.get_ticks_usec()
	var frames := _body.sprite_frames.get_frame_count(anim_name)
	if _body.sprite_frames.get_animation_loop(anim_name) != loop:
		_body.sprite_frames.set_animation_loop(anim_name, loop)
	_body.play(anim_name)
	_current_anim = anim_name
	_current_loop = loop
	_last_synced_frame = -1

	var frame_i := _body.frame
	if progress_norm >= 0.0 and frames > 0:
		frame_i = clampi(
			int(round(clampf(progress_norm, 0.0, 0.999) * float(frames))),
			0,
			frames - 1
		)
		_body.frame = frame_i
	_push_texture_to_slaves(frame_i)
	_last_synced_frame = frame_i
	prof_play_usec += Time.get_ticks_usec() - t0


func _push_texture_to_slaves(frame_i: int) -> void:
	if _slave_sprites.is_empty() or _body.sprite_frames == null:
		return
	if not _body.sprite_frames.has_animation(_current_anim):
		return
	var tex: Texture2D = _body.sprite_frames.get_frame_texture(_current_anim, frame_i)
	for slave in _slave_sprites:
		slave.texture = tex


func _sync_slave_layers_if_needed() -> void:
	if _body == null or _slave_sprites.is_empty():
		return
	var f := _body.frame
	if f == _last_synced_frame:
		return
	_last_synced_frame = f
	_push_texture_to_slaves(f)


func _play_synced_legacy(anim_name: String, loop: bool, progress_norm: float = -1.0) -> void:
	if _body == null or _body.sprite_frames == null:
		return
	if not _body.sprite_frames.has_animation(anim_name):
		return
	var same := anim_name == _current_anim and _body.animation == anim_name
	if same and progress_norm < 0.0:
		return
	var t0 := Time.get_ticks_usec()
	var frames := _body.sprite_frames.get_frame_count(anim_name)
	for item in _layers:
		var spr := item as AnimatedSprite2D
		if spr == null:
			continue
		spr.sprite_frames.set_animation_loop(anim_name, loop)
		spr.play(anim_name)
	_current_anim = anim_name
	_current_loop = loop
	if progress_norm >= 0.0 and frames > 0:
		var frame_i := int(round(clampf(progress_norm, 0.0, 0.999) * float(frames)))
		frame_i = clampi(frame_i, 0, frames - 1)
		for item in _layers:
			var spr2 := item as AnimatedSprite2D
			if spr2:
				spr2.frame = frame_i
	prof_play_usec += Time.get_ticks_usec() - t0


func _sync_layer_frames_legacy() -> void:
	if _body == null or _layers.size() < 2:
		return
	var f := _body.frame
	var anim := _body.animation
	for i in range(1, _layers.size()):
		var spr := _layers[i] as AnimatedSprite2D
		if spr == null:
			continue
		if spr.animation != anim:
			spr.play(anim)
		spr.frame = f
