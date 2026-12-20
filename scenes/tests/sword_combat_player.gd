extends CharacterBody2D
## Combat locomotion + stance prototype for great-sword SpriteFrames.
##
## Prototype limits (documented):
## - Mid-transition start/stop of walking does NOT crossfade to spot/walk clips.
##   The current transition clip finishes, then idle/walk resumes in the target stance.
## - Stance requests during a transition are queued (last wins); no interrupt.

@export var walk_speed: float = 80.0
@export var run_speed: float = 160.0
@export var sprite_frames: SpriteFrames
@export var transitions_manifest: String = "res://assets/characters/hero/sword_combat_transitions_manifest.json"
@export var target: Node2D

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var debug_label: Label = $DebugLayer/DebugLabel

enum Direction {
	EAST,
	SOUTHEAST,
	SOUTH,
	SOUTHWEST,
	WEST,
	NORTHWEST,
	NORTH,
	NORTHEAST,
}

const DIRECTION_NAMES := {
	Direction.EAST: "East",
	Direction.SOUTHEAST: "Southeast",
	Direction.SOUTH: "South",
	Direction.SOUTHWEST: "Southwest",
	Direction.WEST: "West",
	Direction.NORTHWEST: "Northwest",
	Direction.NORTH: "North",
	Direction.NORTHEAST: "Northeast",
}

## Relative move dir index 0..7 → locomotion folder name (facing-relative).
const REL_MOVE_NAMES := [
	"forward",
	"forward_right",
	"right",
	"back_right",
	"back",
	"back_left",
	"left",
	"forward_left",
]

const STANCE_LEFT := "left"
const STANCE_TOP := "top"
const STANCE_RIGHT := "right"

var facing: Direction = Direction.SOUTH
var movement_direction: Direction = Direction.SOUTH
var is_running: bool = false
var is_walking: bool = false
var is_target_locked: bool = false

var stance: String = STANCE_TOP
var pending_stance: String = ""

var _transition_active: bool = false
var _transition_from: String = ""
var _transition_to: String = ""
var _transition_kind: String = "" ## "spot" | "walk"
var _transition_move_dir: String = ""
var _transition_phase_index: int = 0
var _transition_progress: float = 0.0 ## 0..1 within current clip
var _transition_was_walking: bool = false
var _resume_walk_norm: float = 0.0

## phase_index rows keyed by "dir|from|to"
var _phase_table: Dictionary = {}
var _current_anim: String = ""
var _missing_logged: Dictionary = {}


func _ready() -> void:
	if sprite_frames != null:
		sprite.sprite_frames = sprite_frames
	_load_phase_table()
	_play_anim(_idle_anim_name(stance, facing), true)


func _physics_process(delta: float) -> void:
	_handle_focus_input()
	_update_movement()
	_handle_stance_input()

	if _transition_active:
		_update_transition(delta)
	else:
		_update_locomotion_or_idle()

	_update_debug()


func _handle_focus_input() -> void:
	## Same as player.gd toggle_focus (T): lock facing on the enemy.
	if Input.is_action_just_pressed("toggle_focus"):
		if is_instance_valid(target):
			is_target_locked = not is_target_locked
	if not is_instance_valid(target):
		is_target_locked = false


func _handle_stance_input() -> void:
	## Arrow keys: Left / Up / Right → left / top / right stance.
	var requested := ""
	if Input.is_action_just_pressed("stance_left"):
		requested = STANCE_LEFT
	elif Input.is_action_just_pressed("stance_top"):
		requested = STANCE_TOP
	elif Input.is_action_just_pressed("stance_right"):
		requested = STANCE_RIGHT
	if requested.is_empty() or requested == stance:
		return
	if _transition_active:
		pending_stance = requested
		return
	_begin_stance_transition(requested)


func _update_movement() -> void:
	var input: Vector2 = Input.get_vector(
		"move_left", "move_right", "move_up", "move_down"
	)
	var direction := Vector2(
		input.x - input.y,
		(input.x + input.y) * 0.5
	)
	is_running = Input.is_action_pressed("sprint") and direction != Vector2.ZERO
	is_walking = direction != Vector2.ZERO and not is_running
	var current_speed: float = run_speed if is_running else walk_speed
	velocity = direction * current_speed
	move_and_slide()
	if direction != Vector2.ZERO:
		movement_direction = get_direction_from_vector(direction)

	if is_target_locked and is_instance_valid(target):
		facing = get_direction_from_vector(target.global_position - global_position)
	elif direction != Vector2.ZERO:
		facing = movement_direction


func _update_locomotion_or_idle() -> void:
	if is_walking or is_running:
		var move_dir := _relative_move_name()
		var anim := _walk_anim_name(move_dir, stance, facing)
		_play_anim(anim, true, _resume_walk_norm)
		_resume_walk_norm = -1.0
	else:
		_play_anim(_idle_anim_name(stance, facing), true)


func _begin_stance_transition(to_stance: String) -> void:
	var from_stance := stance
	_transition_from = from_stance
	_transition_to = to_stance
	_transition_was_walking = is_walking or is_running
	_transition_progress = 0.0

	if _transition_was_walking:
		_transition_kind = "walk"
		_transition_move_dir = _relative_move_name()
		var walk_norm := _current_walk_norm()
		_transition_phase_index = _pick_phase_index(
			_transition_move_dir, from_stance, to_stance, walk_norm
		)
		var meta := _phase_meta(_transition_move_dir, from_stance, to_stance, _transition_phase_index)
		_resume_walk_norm = float(meta.get("phase_end_norm", walk_norm))
		var anim := _walk_tr_anim_name(
			_transition_move_dir, from_stance, to_stance, _transition_phase_index, facing
		)
		_transition_active = true
		_play_anim(anim, false)
	else:
		_transition_kind = "spot"
		_transition_move_dir = ""
		_transition_phase_index = 0
		_resume_walk_norm = 0.0
		var anim := _spot_anim_name(from_stance, to_stance, facing)
		_transition_active = true
		_play_anim(anim, false)

	# Enter target stance identity for subsequent locomotion naming once done.
	stance = to_stance


func _update_transition(_delta: float) -> void:
	if not sprite.is_playing() or sprite.frame >= _frame_count(_current_anim) - 1:
		_finish_transition()
		return

	var frames := _frame_count(_current_anim)
	if frames > 1:
		_transition_progress = float(sprite.frame) / float(frames - 1)
	else:
		_transition_progress = 1.0

	# Facing / relative move can change mid-transition — swap clip, keep progress.
	if _transition_kind == "walk" and (is_walking or is_running):
		var new_move := _relative_move_name()
		if new_move != _transition_move_dir:
			_transition_move_dir = new_move
			var anim := _walk_tr_anim_name(
				_transition_move_dir,
				_transition_from,
				_transition_to,
				_transition_phase_index,
				facing
			)
			_play_anim(anim, false, _transition_progress)
		else:
			# Same move dir, facing changed → same relative clip name usually, but
			# camera side suffix changes.
			var anim := _walk_tr_anim_name(
				_transition_move_dir,
				_transition_from,
				_transition_to,
				_transition_phase_index,
				facing
			)
			if anim != _current_anim:
				_play_anim(anim, false, _transition_progress)
	elif _transition_kind == "spot":
		var anim := _spot_anim_name(_transition_from, _transition_to, facing)
		if anim != _current_anim:
			_play_anim(anim, false, _transition_progress)


func _finish_transition() -> void:
	_transition_active = false
	_transition_progress = 0.0
	# Prototype: ignore whether walk started/stopped mid-clip — resume from current input.
	if not pending_stance.is_empty() and pending_stance != stance:
		var next := pending_stance
		pending_stance = ""
		_begin_stance_transition(next)
		return
	pending_stance = ""
	if is_walking or is_running:
		_update_locomotion_or_idle()
	else:
		_resume_walk_norm = -1.0
		_play_anim(_idle_anim_name(stance, facing), true)


func _relative_move_name() -> String:
	var relative: int = int(movement_direction) - int(facing)
	if relative < 0:
		relative += 8
	return REL_MOVE_NAMES[relative]


func _current_walk_norm() -> float:
	if not _current_anim.begins_with("sword_walk_") or "_tr_" in _current_anim:
		return 0.0
	var frames := _frame_count(_current_anim)
	if frames <= 1:
		return 0.0
	return float(sprite.frame) / float(frames)


func _play_anim(anim_name: String, loop: bool, progress_norm: float = -1.0) -> void:
	if sprite.sprite_frames == null:
		return
	if not sprite.sprite_frames.has_animation(anim_name):
		if not _missing_logged.has(anim_name):
			_missing_logged[anim_name] = true
			push_warning("Missing combat animation: %s" % anim_name)
		return
	var same := anim_name == _current_anim and sprite.animation == anim_name
	if same and progress_norm < 0.0:
		return

	var frames := sprite.sprite_frames.get_frame_count(anim_name)
	sprite.sprite_frames.set_animation_loop(anim_name, loop)
	sprite.play(anim_name)
	_current_anim = anim_name

	if progress_norm >= 0.0 and frames > 0:
		var frame_i := int(round(clampf(progress_norm, 0.0, 0.999) * float(frames)))
		frame_i = clampi(frame_i, 0, frames - 1)
		sprite.frame = frame_i


func _frame_count(anim_name: String) -> int:
	if sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(anim_name):
		return 1
	return maxi(1, sprite.sprite_frames.get_frame_count(anim_name))


func _idle_anim_name(st: String, dir: Direction) -> String:
	return "sword_idle_%s_%s" % [st, DIRECTION_NAMES[dir]]


func _walk_anim_name(move_dir: String, st: String, dir: Direction) -> String:
	return "sword_walk_%s_%s_%s" % [move_dir, st, DIRECTION_NAMES[dir]]


func _spot_anim_name(from_st: String, to_st: String, dir: Direction) -> String:
	return "sword_%s_to_%s_%s" % [from_st, to_st, DIRECTION_NAMES[dir]]


func _walk_tr_anim_name(
	move_dir: String, from_st: String, to_st: String, phase: int, dir: Direction
) -> String:
	return "sword_walk_%s_tr_%s_to_%s_p%02d_%s" % [
		move_dir, from_st, to_st, phase, DIRECTION_NAMES[dir]
	]


func _load_phase_table() -> void:
	_phase_table.clear()
	if not FileAccess.file_exists(transitions_manifest):
		push_warning("Transitions manifest missing: %s" % transitions_manifest)
		return
	var text := FileAccess.get_file_as_string(transitions_manifest)
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("Bad transitions manifest JSON")
		return
	for entry in data.get("transitions", []):
		var key := "%s|%s|%s" % [entry["direction"], entry["from_stance"], entry["to_stance"]]
		if not _phase_table.has(key):
			_phase_table[key] = []
		_phase_table[key].append(entry)
	for key in _phase_table.keys():
		_phase_table[key].sort_custom(func(a, b): return int(a["phase_index"]) < int(b["phase_index"]))


func _phase_meta(move_dir: String, from_st: String, to_st: String, phase: int) -> Dictionary:
	var key := "%s|%s|%s" % [move_dir, from_st, to_st]
	var rows: Array = _phase_table.get(key, [])
	for row in rows:
		if int(row["phase_index"]) == phase:
			return row
	return {}


func _pick_phase_index(move_dir: String, from_st: String, to_st: String, walk_norm: float) -> int:
	var key := "%s|%s|%s" % [move_dir, from_st, to_st]
	var rows: Array = _phase_table.get(key, [])
	if rows.is_empty():
		return 0
	var best_idx := 0
	var best_start := -1.0
	for row in rows:
		var start_n := float(row["phase_start_norm"])
		if start_n <= walk_norm + 0.0001 and start_n >= best_start:
			best_start = start_n
			best_idx = int(row["phase_index"])
	return best_idx


func get_direction_from_vector(direction: Vector2) -> Direction:
	if direction == Vector2.ZERO:
		return facing
	var x: float = absf(direction.x)
	var y: float = absf(direction.y) * 2.0
	if y < x * 0.5:
		return Direction.EAST if direction.x > 0 else Direction.WEST
	if x < y * 0.5:
		return Direction.SOUTH if direction.y > 0 else Direction.NORTH
	if direction.x > 0 and direction.y > 0:
		return Direction.SOUTHEAST
	if direction.x > 0 and direction.y < 0:
		return Direction.NORTHEAST
	if direction.x < 0 and direction.y > 0:
		return Direction.SOUTHWEST
	return Direction.NORTHWEST


func _update_debug() -> void:
	if debug_label == null:
		return
	var move_name := _relative_move_name() if (is_walking or is_running) else "-"
	var look_name: String = DIRECTION_NAMES[facing]
	var walk_phase := _current_walk_norm()
	if _transition_active and _transition_kind == "walk":
		walk_phase = _resume_walk_norm
	var ram := OS.get_static_memory_usage()
	var vram := -1
	if RenderingServer.has_method("get_rendering_info"):
		vram = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED))
	debug_label.text = "\n".join([
		"FPS: %.0f" % Engine.get_frames_per_second(),
		"RAM: %.1f MB" % (float(ram) / (1024.0 * 1024.0)),
		("VRAM: %.1f MB" % (float(vram) / (1024.0 * 1024.0))) if vram >= 0 else "VRAM: n/a",
		"stance: %s" % stance,
		"target_stance: %s" % (_transition_to if _transition_active else (pending_stance if not pending_stance.is_empty() else stance)),
		"anim: %s" % _current_anim,
		"move_rel: %s" % move_name,
		"look: %s" % look_name,
		"focus: %s" % ("ON" if is_target_locked else "off"),
		"walk_phase: %.3f" % walk_phase,
		"transition: %s" % ("%.0f%%" % (_transition_progress * 100.0) if _transition_active else "—"),
	])
