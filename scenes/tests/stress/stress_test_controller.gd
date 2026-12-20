extends Node2D
## Own Hands combat stress harness. Does not touch the combat prototype.
## Metrics use monotonic wall clock (Time.get_ticks_usec), not clamped game delta.

const SPRITE_FRAMES_PATH := "res://assets/characters/hero/sword_combat.tres"
const MANIFEST_PATH := "res://assets/characters/hero/sword_combat_transitions_manifest.json"
const ATLAS_PATH_TEMPLATE := "res://assets/characters/hero/sword_combat_%d.png"
const CSV_DIR := "user://stress_results"
const REPORT_COPY_DIR := "res://../build/stress_results"

const COUNT_OPTIONS := [1, 10, 25, 50, 100, 200, 500, 1000]
const LAYER_OPTIONS := [1, 3, 5, 8]
const DIAG_COUNTS := [25, 50, 100]
const DIAG_LAYERS := [1, 5, 8]
const WARMUP_SEC_WALL := 2.0
const SAMPLE_SEC_WALL := 5.0
const UNIQUE_TEX_CAP := 256

enum TextureMode { SHARED, UNIQUE }

var anim_lib: StressCombatAnim = StressCombatAnim.new()
var shared_frames: SpriteFrames
var agents: Array[StressAgent] = []
var unique_textures: Array[Texture2D] = []

var count_index: int = 1
var layer_index: int = 0
var texture_mode: TextureMode = TextureMode.SHARED
var sim_mode: StressAgent.SimMode = StressAgent.SimMode.FULL
var legacy_path: bool = false

var _boot_usec: int = 0
var _scene_ready_usec: int = 0
var _assets_loaded_ms: int = 0
var _first_frame_usec: int = -1

var _prev_frame_usec: int = 0
var _frame_wall_ms: PackedFloat32Array = PackedFloat32Array()
var _ring: PackedFloat32Array = PackedFloat32Array()
var _ring_i: int = 0
var _ring_filled: int = 0
const RING_SIZE := 600

var _sample_frame_count: int = 0
var _sample_wall_start_usec: int = 0
var _warmup_done: bool = false

var _auto_running: bool = false
var _auto_queue: Array[Dictionary] = []
var _auto_phase: String = ""
var _auto_phase_start_usec: int = 0
var _auto_phase_duration_sec: float = 0.0
var _csv_path: String = ""
var _csv_file: FileAccess
var _report_path: String = ""

## Aggregated profile over last frame (usec totals across agents).
var _prof_ai: int = 0
var _prof_motion: int = 0
var _prof_anim: int = 0
var _prof_play: int = 0
var _prof_sync: int = 0

@onready var stats_label: Label = $HUD/Panel/Margin/VBox/Stats
@onready var controls_label: Label = $HUD/Panel/Margin/VBox/Controls
@onready var agents_root: Node2D = $Agents
@onready var camera: Camera2D = $Camera2D


func _init() -> void:
	_boot_usec = Time.get_ticks_usec()


func _ready() -> void:
	# Run after agents so per-agent profile counters are for this frame.
	process_priority = -100
	_scene_ready_usec = Time.get_ticks_usec()
	_ring.resize(RING_SIZE)
	if camera:
		camera.make_current()
	anim_lib.load_manifest(MANIFEST_PATH)
	var t0 := Time.get_ticks_msec()
	shared_frames = load(SPRITE_FRAMES_PATH) as SpriteFrames
	_assets_loaded_ms = Time.get_ticks_msec() - t0
	_prev_frame_usec = Time.get_ticks_usec()
	_update_controls_text()
	_respawn()
	var user_args := OS.get_cmdline_user_args()
	if "--diag-suite" in user_args or "--stress-diag" in user_args:
		call_deferred("start_diag_suite")
	elif "--diag-after" in user_args:
		call_deferred("start_after_verify_suite")
	elif "--auto-smoke" in user_args:
		call_deferred("start_auto_suite", true)
	elif "--auto-suite" in user_args or "--stress-auto" in user_args:
		call_deferred("start_auto_suite", false)
	set_process(true)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _first_frame_usec < 0:
		_first_frame_usec = now
	var wall_ms := float(now - _prev_frame_usec) / 1000.0
	_prev_frame_usec = now
	_record_frame_wall(wall_ms)
	_collect_agent_profiles()
	if _auto_running:
		_tick_auto_wall(now)
	_refresh_stats()


func _unhandled_input(event: InputEvent) -> void:
	if _auto_running:
		if event.is_action_pressed("ui_cancel"):
			_stop_auto()
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key := event as InputEventKey
	match key.keycode:
		KEY_1:
			count_index = 0
			_respawn()
		KEY_2:
			count_index = 1
			_respawn()
		KEY_3:
			count_index = 2
			_respawn()
		KEY_4:
			count_index = 3
			_respawn()
		KEY_5:
			count_index = 4
			_respawn()
		KEY_6:
			count_index = 5
			_respawn()
		KEY_7:
			count_index = 6
			_respawn()
		KEY_8:
			count_index = 7
			_respawn()
		KEY_Q:
			layer_index = 0
			_respawn()
		KEY_W:
			layer_index = 1
			_respawn()
		KEY_E:
			layer_index = 2
			_respawn()
		KEY_R:
			layer_index = 3
			_respawn()
		KEY_T:
			texture_mode = (
				TextureMode.SHARED if texture_mode == TextureMode.UNIQUE else TextureMode.UNIQUE
			)
			_respawn()
		KEY_A:
			start_diag_suite()
		KEY_F5:
			_respawn()
		KEY_Z:
			sim_mode = StressAgent.SimMode.ANIM_ONLY
			_respawn()
		KEY_X:
			sim_mode = StressAgent.SimMode.MOVE_NO_COLLIDE
			_respawn()
		KEY_C:
			sim_mode = StressAgent.SimMode.FULL
			_respawn()
		KEY_L:
			legacy_path = not legacy_path
			_respawn()


func agent_count() -> int:
	return COUNT_OPTIONS[count_index]


func layer_count() -> int:
	return LAYER_OPTIONS[layer_index]


func _sim_mode_name(mode: StressAgent.SimMode) -> String:
	match mode:
		StressAgent.SimMode.ANIM_ONLY:
			return "A_anim"
		StressAgent.SimMode.MOVE_NO_COLLIDE:
			return "B_move_nocollide"
		_:
			return "C_full"


func _respawn() -> void:
	for a in agents:
		if is_instance_valid(a):
			a.free()
	agents.clear()
	unique_textures.clear()

	var n := agent_count()
	var layers := layer_count()
	var arena := Vector2(1100, 620)
	var grid := ceili(sqrt(float(n)))
	var spacing := 48.0 if n <= 100 else (28.0 if n <= 500 else 16.0)

	if texture_mode == TextureMode.UNIQUE:
		_build_unique_textures(mini(n * layers, UNIQUE_TEX_CAP))

	for i in n:
		var agent := StressAgent.new()
		agent.name = "Agent_%d" % i
		var gx := i % grid
		var gy := i / grid
		agent.position = Vector2(
			(gx - grid * 0.5) * spacing,
			(gy - grid * 0.5) * spacing * 0.6
		)
		agents_root.add_child(agent)
		agent.setup(
			anim_lib,
			shared_frames,
			layers,
			1000 + i * 97,
			arena,
			sim_mode,
			legacy_path
		)
		if texture_mode == TextureMode.UNIQUE and not unique_textures.is_empty():
			var slice: Array = []
			for L in layers:
				slice.append(unique_textures[(i * layers + L) % unique_textures.size()])
			agent.apply_unique_layer_textures(slice)
		agents.append(agent)
	_update_controls_text()
	_warmup_done = false
	_frame_wall_ms.clear()
	_ring_i = 0
	_ring_filled = 0
	_sample_frame_count = 0
	_prev_frame_usec = Time.get_ticks_usec()


func _build_unique_textures(count: int) -> void:
	unique_textures.clear()
	var sources: Array[Image] = []
	for sheet_i in range(1, 32):
		var path := ATLAS_PATH_TEMPLATE % sheet_i
		if not ResourceLoader.exists(path):
			break
		var tex := load(path) as Texture2D
		if tex == null:
			continue
		var img := tex.get_image()
		if img:
			sources.append(img)
	if sources.is_empty():
		push_error("Stress: no atlas images found for unique texture test")
		return
	for i in count:
		var src: Image = sources[i % sources.size()]
		var copy := Image.create(src.get_width(), src.get_height(), false, src.get_format())
		copy.copy_from(src)
		var px := i % mini(src.get_width(), 64)
		var py := (i / 64) % mini(src.get_height(), 64)
		var c := src.get_pixel(px, py)
		c.r = fmod(c.r + 0.01 * float((i % 17) + 1), 1.0)
		copy.set_pixel(px, py, c)
		unique_textures.append(ImageTexture.create_from_image(copy))


func _record_frame_wall(wall_ms: float) -> void:
	# Ignore first spike after respawn.
	if wall_ms <= 0.0 or wall_ms > 5000.0:
		return
	_ring[_ring_i] = wall_ms
	_ring_i = (_ring_i + 1) % RING_SIZE
	_ring_filled = mini(_ring_filled + 1, RING_SIZE)
	if _warmup_done:
		_frame_wall_ms.append(wall_ms)
		_sample_frame_count += 1


func _collect_agent_profiles() -> void:
	_prof_ai = 0
	_prof_motion = 0
	_prof_anim = 0
	_prof_play = 0
	_prof_sync = 0
	for a in agents:
		if not is_instance_valid(a):
			continue
		_prof_ai += a.prof_ai_usec
		_prof_motion += a.prof_motion_usec
		_prof_anim += a.prof_anim_usec
		_prof_play += a.prof_play_usec
		_prof_sync += a.prof_sync_usec
		a.reset_profile()


func _metrics() -> Dictionary:
	var avg_ms := 0.0
	var low1_fps := 0.0
	var fps_from_wall := 0.0
	if _ring_filled > 0:
		var sum := 0.0
		var sorted: Array = []
		for i in _ring_filled:
			var v: float = _ring[i]
			sum += v
			sorted.append(v)
		avg_ms = sum / float(_ring_filled)
		fps_from_wall = 1000.0 / maxf(avg_ms, 0.001)
		sorted.sort()
		var idx := clampi(int(ceil(float(sorted.size()) * 0.99)) - 1, 0, sorted.size() - 1)
		low1_fps = 1000.0 / maxf(float(sorted[idx]), 0.001)

	var sample_wall_sec := 0.0
	var fps_counted := 0.0
	if _sample_wall_start_usec > 0 and _sample_frame_count > 0:
		sample_wall_sec = float(Time.get_ticks_usec() - _sample_wall_start_usec) / 1_000_000.0
		if sample_wall_sec > 0.0:
			fps_counted = float(_sample_frame_count) / sample_wall_sec

	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var vram := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	var ram := OS.get_static_memory_usage()
	return {
		"fps_engine": Engine.get_frames_per_second(),
		"fps_wall": fps_from_wall,
		"fps_counted": fps_counted,
		"avg_frame_ms": avg_ms,
		"low1_fps": low1_fps,
		"cpu_process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"cpu_physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"ram_bytes": ram,
		"vram_bytes": vram,
		"draw_calls": draw_calls,
		"texture_count": _count_loaded_textures(),
		"agents": agents.size(),
		"layers": layer_count(),
		"texture_mode": "shared" if texture_mode == TextureMode.SHARED else "unique",
		"sim_mode": _sim_mode_name(sim_mode),
		"path": "legacy" if legacy_path else "optimized",
		"boot_to_ready_ms": int((_scene_ready_usec - _boot_usec) / 1000.0),
		"asset_load_ms": _assets_loaded_ms,
		"boot_to_first_frame_ms": maxi(int((_first_frame_usec - _boot_usec) / 1000.0), 0),
		"unique_textures_held": unique_textures.size(),
		"sample_frames": _sample_frame_count,
		"sample_wall_sec": sample_wall_sec,
		"prof_ai_ms": float(_prof_ai) / 1000.0,
		"prof_motion_ms": float(_prof_motion) / 1000.0,
		"prof_anim_ms": float(_prof_anim) / 1000.0,
		"prof_play_ms": float(_prof_play) / 1000.0,
		"prof_sync_ms": float(_prof_sync) / 1000.0,
		"max_physics_steps": Engine.max_physics_steps_per_frame,
		"physics_tick_hz": Engine.physics_ticks_per_second,
		"delta_clamp_ms": (
			1000.0 * float(Engine.max_physics_steps_per_frame)
			/ float(Engine.physics_ticks_per_second)
		),
	}


func _count_loaded_textures() -> int:
	var shared_atlases := 0
	for sheet_i in range(1, 64):
		var path := ATLAS_PATH_TEMPLATE % sheet_i
		if ResourceLoader.exists(path):
			shared_atlases += 1
		else:
			break
	return shared_atlases + unique_textures.size()


func _refresh_stats() -> void:
	var m := _metrics()
	stats_label.text = "\n".join([
		"FPS wall: %.1f | counted: %.1f | engine: %d" % [
			m["fps_wall"], m["fps_counted"], int(m["fps_engine"])
		],
		"Avg frame wall: %.2f ms | 1%% low: %.1f" % [m["avg_frame_ms"], m["low1_fps"]],
		"CPU process: %.2f ms | physics: %.2f ms" % [m["cpu_process_ms"], m["cpu_physics_ms"]],
		"Delta clamp≈%.1f ms (%d steps×%d Hz) — old 7.5 FPS artifact" % [
			m["delta_clamp_ms"], m["max_physics_steps"], m["physics_tick_hz"]
		],
		"Prof ms/frame agents: ai=%.2f motion=%.2f anim=%.2f play=%.2f sync=%.2f" % [
			m["prof_ai_ms"], m["prof_motion_ms"], m["prof_anim_ms"],
			m["prof_play_ms"], m["prof_sync_ms"]
		],
		"RAM: %.1f MB | VRAM: %.1f MB | Draws: %d | Tex: %d" % [
			float(m["ram_bytes"]) / (1024.0 * 1024.0),
			float(m["vram_bytes"]) / (1024.0 * 1024.0),
			m["draw_calls"], m["texture_count"]
		],
		"Agents: %d  Layers: %d  Mode: %s  Path: %s  Sim: %s" % [
			m["agents"], m["layers"], m["texture_mode"], m["path"], m["sim_mode"]
		],
		("AUTO: %s" % _auto_phase) if _auto_running else "",
	])


func _update_controls_text() -> void:
	controls_label.text = "\n".join([
		"Own Hands — Combat Stress (wall-clock metrics)",
		"Count [1-8] → %d | Layers [Q/W/E/R] → %d" % [agent_count(), layer_count()],
		"Sim [Z/X/C]: A_anim / B_move / C_full → %s" % _sim_mode_name(sim_mode),
		"Path [L]: legacy ↔ optimized → %s" % ("legacy" if legacy_path else "optimized"),
		"[A] diag suite (A/B/C × before/after)  [F5] respawn  [Esc] stop",
	])


func start_diag_suite() -> void:
	## Isolation matrix: path × sim × agents × layers (shared only).
	if _auto_running:
		return
	_open_csv("diag")
	_auto_queue.clear()
	for path_legacy in [true, false]:
		for mode in [
			StressAgent.SimMode.ANIM_ONLY,
			StressAgent.SimMode.MOVE_NO_COLLIDE,
			StressAgent.SimMode.FULL,
		]:
			for layers in DIAG_LAYERS:
				for count in DIAG_COUNTS:
					_auto_queue.append({
						"agents": count,
						"layers": layers,
						"mode": TextureMode.SHARED,
						"sim": mode,
						"legacy": path_legacy,
						"tag": "diag",
					})
	_auto_running = true
	_auto_phase = "next"
	_auto_phase_start_usec = Time.get_ticks_usec()
	_auto_phase_duration_sec = 0.0
	print("Stress DIAG suite → ", ProjectSettings.globalize_path(_csv_path))


func start_after_verify_suite() -> void:
	## Optimized C_full only — quick after-pass for report refresh.
	if _auto_running:
		return
	_open_csv("diag_after")
	_auto_queue.clear()
	legacy_path = false
	sim_mode = StressAgent.SimMode.FULL
	texture_mode = TextureMode.SHARED
	for layers in DIAG_LAYERS:
		for count in DIAG_COUNTS:
			_auto_queue.append({
				"agents": count,
				"layers": layers,
				"mode": TextureMode.SHARED,
				"sim": StressAgent.SimMode.FULL,
				"legacy": false,
				"tag": "after",
			})
	_auto_running = true
	_auto_phase = "next"
	_auto_phase_start_usec = Time.get_ticks_usec()
	print("Stress AFTER verify → ", ProjectSettings.globalize_path(_csv_path))


func start_auto_suite(smoke: bool = false) -> void:
	if _auto_running:
		return
	_open_csv("suite")
	_auto_queue.clear()
	legacy_path = false
	sim_mode = StressAgent.SimMode.FULL
	if smoke:
		_auto_queue.append({
			"agents": 25, "layers": 1, "mode": TextureMode.SHARED,
			"sim": StressAgent.SimMode.FULL, "legacy": false, "tag": "smoke"
		})
		_auto_queue.append({
			"agents": 50, "layers": 5, "mode": TextureMode.SHARED,
			"sim": StressAgent.SimMode.FULL, "legacy": false, "tag": "smoke"
		})
	else:
		for layers in LAYER_OPTIONS:
			for count in [1, 10, 25, 50, 100, 200]:
				_auto_queue.append({
					"agents": count, "layers": layers, "mode": TextureMode.SHARED,
					"sim": StressAgent.SimMode.FULL, "legacy": false, "tag": "shared"
				})
	_auto_running = true
	_auto_phase = "next"
	print("Stress suite → ", ProjectSettings.globalize_path(_csv_path))


func _open_csv(kind: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CSV_DIR))
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	_csv_path = "%s/stress_%s_%s.csv" % [CSV_DIR, kind, stamp]
	_csv_file = FileAccess.open(_csv_path, FileAccess.WRITE)
	if _csv_file == null:
		push_error("Cannot open CSV %s" % _csv_path)
		return
	_csv_file.store_line(
		"phase,agents,layers,texture_mode,sim_mode,path,"
		+ "fps_wall,fps_counted,fps_engine,avg_frame_ms_wall,low1_fps,"
		+ "cpu_process_ms,cpu_physics_ms,"
		+ "prof_ai_ms,prof_motion_ms,prof_anim_ms,prof_play_ms,prof_sync_ms,"
		+ "ram_mb,vram_mb,draw_calls,texture_count,unique_held,"
		+ "sample_frames,sample_wall_sec,delta_clamp_ms,"
		+ "boot_to_ready_ms,asset_load_ms,boot_to_first_frame_ms,"
		+ "warmup_sec_wall,sample_sec_wall,note"
	)


func _stop_auto() -> void:
	_auto_running = false
	_auto_phase = ""
	if _csv_file:
		_csv_file.close()
		_csv_file = null
		print("Stress suite saved: ", ProjectSettings.globalize_path(_csv_path))
		_copy_csv_and_write_report()
	var user_args := OS.get_cmdline_user_args()
	if (
		"--auto-suite" in user_args
		or "--stress-auto" in user_args
		or "--auto-smoke" in user_args
		or "--diag-suite" in user_args
		or "--stress-diag" in user_args
		or "--diag-after" in user_args
	):
		get_tree().quit()


func _tick_auto_wall(now_usec: int) -> void:
	var elapsed := float(now_usec - _auto_phase_start_usec) / 1_000_000.0
	if _auto_phase == "next":
		if _auto_queue.is_empty():
			_write_csv_row("suite_complete", _metrics(), "done")
			_stop_auto()
			return
		var cfg: Dictionary = _auto_queue.pop_front()
		count_index = COUNT_OPTIONS.find(int(cfg["agents"]))
		layer_index = LAYER_OPTIONS.find(int(cfg["layers"]))
		texture_mode = cfg["mode"] as TextureMode
		sim_mode = cfg["sim"] as StressAgent.SimMode
		legacy_path = bool(cfg["legacy"])
		_respawn()
		_auto_phase = "warmup"
		_auto_phase_start_usec = Time.get_ticks_usec()
		_auto_phase_duration_sec = WARMUP_SEC_WALL
		_warmup_done = false
		return
	if _auto_phase == "warmup":
		if elapsed >= _auto_phase_duration_sec:
			_warmup_done = true
			_frame_wall_ms.clear()
			_sample_frame_count = 0
			_sample_wall_start_usec = Time.get_ticks_usec()
			_auto_phase = "sample"
			_auto_phase_start_usec = _sample_wall_start_usec
			_auto_phase_duration_sec = SAMPLE_SEC_WALL
		return
	if _auto_phase == "sample":
		if elapsed >= _auto_phase_duration_sec:
			var m := _metrics()
			# Prefer sample-window wall stats.
			if _frame_wall_ms.size() > 0:
				var sum := 0.0
				var sorted: Array = []
				for v in _frame_wall_ms:
					sum += float(v)
					sorted.append(float(v))
				m["avg_frame_ms"] = sum / float(_frame_wall_ms.size())
				m["fps_wall"] = 1000.0 / maxf(m["avg_frame_ms"], 0.001)
				sorted.sort()
				var idx := clampi(
					int(ceil(float(sorted.size()) * 0.99)) - 1, 0, sorted.size() - 1
				)
				m["low1_fps"] = 1000.0 / maxf(float(sorted[idx]), 0.001)
				var wall_sec := float(Time.get_ticks_usec() - _sample_wall_start_usec) / 1_000_000.0
				m["sample_wall_sec"] = wall_sec
				m["sample_frames"] = _sample_frame_count
				m["fps_counted"] = (
					float(_sample_frame_count) / maxf(wall_sec, 0.0001)
				)
			_write_csv_row("steady", m, "post_warmup")
			_auto_phase = "next"
			_auto_phase_start_usec = Time.get_ticks_usec()


func _write_csv_row(phase: String, m: Dictionary, note: String) -> void:
	if _csv_file == null:
		return
	var line := (
		"%s,%d,%d,%s,%s,%s,%.2f,%.2f,%d,%.3f,%.2f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%.2f,%d,%d,%d,%d,%.3f,%.2f,%d,%d,%d,%.1f,%.1f,%s"
		% [
			phase,
			m["agents"],
			m["layers"],
			m["texture_mode"],
			m["sim_mode"],
			m["path"],
			float(m["fps_wall"]),
			float(m["fps_counted"]),
			int(m["fps_engine"]),
			float(m["avg_frame_ms"]),
			float(m["low1_fps"]),
			float(m["cpu_process_ms"]),
			float(m["cpu_physics_ms"]),
			float(m["prof_ai_ms"]),
			float(m["prof_motion_ms"]),
			float(m["prof_anim_ms"]),
			float(m["prof_play_ms"]),
			float(m["prof_sync_ms"]),
			float(m["ram_bytes"]) / (1024.0 * 1024.0),
			float(m["vram_bytes"]) / (1024.0 * 1024.0),
			int(m["draw_calls"]),
			int(m["texture_count"]),
			int(m["unique_textures_held"]),
			int(m["sample_frames"]),
			float(m["sample_wall_sec"]),
			float(m["delta_clamp_ms"]),
			int(m["boot_to_ready_ms"]),
			int(m["asset_load_ms"]),
			int(m["boot_to_first_frame_ms"]),
			WARMUP_SEC_WALL,
			SAMPLE_SEC_WALL,
			note,
		]
	)
	_csv_file.store_line(line)
	_csv_file.flush()
	print("CSV: ", line)


func _copy_csv_and_write_report() -> void:
	var src := ProjectSettings.globalize_path(_csv_path)
	var build_dir := "C:/_DATA/projects/own-hands/own-hands-gd/build/stress_results"
	DirAccess.make_dir_recursive_absolute(build_dir)
	var dest := "%s/%s" % [build_dir, src.get_file()]
	DirAccess.copy_absolute(src, dest)
	_report_path = "%s/%s_report.md" % [build_dir, src.get_file().get_basename()]
	_write_markdown_report(_report_path, dest)
	print("Report: ", _report_path)


func _write_markdown_report(path: String, csv_path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string("# Stress diagnostic report\n\n")
	f.store_string("CSV: `%s`\n\n" % csv_path)
	f.store_string("## Anomalies explained\n\n")
	f.store_string(
		"1. **7.5 FPS plateau** — previous harness measured `delta` from `_process`. "
		+ "Under load Godot clamps accumulated physics to "
		+ "`max_physics_steps_per_frame / physics_ticks_per_second` "
		+ "(default 8/60 ≈ **133.3 ms → 7.5 FPS**). "
		+ "This run uses wall-clock `Time.get_ticks_usec()` between rendered frames "
		+ "and also reports `fps_counted = sample_frames / sample_wall_sec`.\n\n"
	)
	f.store_string(
		"2. **Layers inflate `cpu_physics_ms`** — legacy path ran AI + animation + "
		+ "`play()`/`frame` sync for **every** AnimatedSprite2D layer inside "
		+ "`_physics_process`. More layers ⇒ more script work attributed to physics, "
		+ "not more collision cost (agents have no CollisionShape2D).\n\n"
	)
	f.store_string("## Root causes (confirmed)\n\n")
	f.store_string(
		"- Per-layer `sprite.play()` + `set_animation_loop()` every clip change\n"
		+ "- Per-physics-tick frame sync across all layers\n"
		+ "- Shared SpriteFrames loop flag rewritten from every layer/agent\n"
		+ "- All of the above billed to `TIME_PHYSICS_PROCESS`\n"
		+ "- Metrics used clamped game delta for FPS / warmup / sample timers\n\n"
	)
	f.store_string("## Optimizations (stress scene only)\n\n")
	f.store_string(
		"- Compute stance/facing/move/anim **once per agent**\n"
		+ "- Only body layer advances; slave layers `speed_scale=0`, sync frame on change\n"
		+ "- Animation/AI moved to `_process`; physics only `move_and_slide` in mode C\n"
		+ "- Isolation modes A/B/C for attribution\n"
		+ "- Wall-clock warmup/sample + counted FPS\n\n"
	)
	f.store_string("## How to read CSV\n\n")
	f.store_string(
		"- `path=legacy` vs `path=optimized`\n"
		+ "- `sim_mode=A_anim|B_move_nocollide|C_full`\n"
		+ "- Compare `cpu_physics_ms` and `prof_sync_ms`/`prof_play_ms` across layers\n"
		+ "- Trust `fps_wall` / `fps_counted`, not legacy delta-derived FPS\n"
	)
	f.close()
