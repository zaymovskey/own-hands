extends Node2D
## Feasibility runtime: grouped atlases + cache + real gear-set textures.
## Auto suite: --feasibility-suite
## Cache-pressure (single run): --feasibility-cache-pressure

const LAB_REL := "build/feasibility_lab"
const MANIFEST := "res://assets/characters/hero/sword_combat_transitions_manifest.json"
const WARMUP_SEC := 2.0
const SAMPLE_SEC := 5.0
const PRESSURE_SAMPLE_SEC := 30.0
const CACHE_BUDGET_MB := 384.0
## Legacy constant kept for report parsing; pressure run disables the artificial cap.
const PRESSURE_BUDGET_MB := 160.0
const GEAR_SET_COUNT := 8
const PRESSURE_AGENTS := 50
const PRESSURE_LAYERS := 5
const PRESSURE_GEAR_SWAP_SEC := 0.55
const HITCH_MS := 33.3
const HITCH_HARD_MS := 50.0

const CacheScript := preload("res://scenes/tests/feasibility/feasibility_texture_cache.gd")
const LibScript := preload("res://scenes/tests/feasibility/feasibility_anim_library.gd")
const AgentScript := preload("res://scenes/tests/feasibility/feasibility_agent.gd")
const HelperScript := preload("res://scenes/tests/stress/stress_combat_anim.gd")

var lab_abs: String
var cache
var library
var helper
var agents: Array = []

var _boot_usec: int = 0
var _prev_usec: int = 0
var _ring: PackedFloat32Array = PackedFloat32Array()
var _ring_i: int = 0
var _ring_n: int = 0
var _sample_ms: PackedFloat32Array = PackedFloat32Array()
var _sample_frames: int = 0
var _sample_start_usec: int = 0
var _warmup_done: bool = false

var _auto: bool = false
var _pressure: bool = false
var _queue: Array[Dictionary] = []
var _phase: String = ""
var _phase_start_usec: int = 0
var _phase_dur: float = 0.0
var _csv: FileAccess
var _csv_path: String = ""
var _rows: Array = []
var _load_ms_at_config: int = 0
var _os_working_set_mb: float = -1.0
var _pressure_row: Dictionary = {}
var _hitch_count: int = 0
var _hitch_hard_count: int = 0
var _max_frame_ms: float = 0.0
var _sum_hitch_ms: float = 0.0
var _gear_swaps_sample: int = 0
var _needed_all_sets_mb: float = 0.0
var _needed_walk_sets_mb: float = 0.0
var _os_gpu_free_mb_before: float = -1.0
var _os_gpu_used_mb_before: float = -1.0
var _os_gpu_used_mb_after_preload: float = -1.0
var _os_gpu_used_mb_sample_end: float = -1.0
var _os_gpu_total_mb: float = -1.0
var _preload_ms: int = 0
var _preloaded: bool = false
var _held_outside_cache: int = 0
var _held_unique_textures: int = 0

@onready var agents_root: Node2D = $Agents
@onready var hud: Label = $HUD/Panel/Margin/VBox/Stats
@onready var camera: Camera2D = $Camera2D


func _init() -> void:
	_boot_usec = Time.get_ticks_usec()


func _ready() -> void:
	if camera:
		camera.enabled = true
	lab_abs = ProjectSettings.globalize_path("res://").path_join(LAB_REL)
	if not FileAccess.file_exists(lab_abs.path_join("catalog.json")):
		push_error("Missing bake output. Run feasibility_bake.gd first.")
		get_tree().quit(1)
		return
	_ring.resize(600)
	helper = HelperScript.new()
	helper.load_manifest(MANIFEST)
	cache = CacheScript.new()
	library = LibScript.new()
	_prev_usec = Time.get_ticks_usec()
	var args := OS.get_cmdline_user_args()
	if "--feasibility-cache-pressure" in args:
		_auto = true
		_pressure = true
		# No artificial 160 MB cap — size budget after measuring need vs free VRAM.
		cache.setup_mb(lab_abs, 65536.0, GEAR_SET_COUNT)
		cache.disable_budget()
		library.setup(lab_abs, cache)
		_start_pressure()
	elif "--feasibility-suite" in args or "--feasibility-auto" in args:
		_auto = true
		cache.setup_mb(lab_abs, CACHE_BUDGET_MB, GEAR_SET_COUNT)
		library.setup(lab_abs, cache)
		_start_suite()
	else:
		cache.setup_mb(lab_abs, CACHE_BUDGET_MB, GEAR_SET_COUNT)
		library.setup(lab_abs, cache)
		_spawn(50, 5, false)
	set_process(true)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var wall_ms := float(now - _prev_usec) / 1000.0
	_prev_usec = now
	# Include long hitch frames (sync atlas decode); only drop absurd stalls.
	if wall_ms > 0.0 and wall_ms < 120000.0:
		_ring[_ring_i] = wall_ms
		_ring_i = (_ring_i + 1) % _ring.size()
		_ring_n = mini(_ring_n + 1, _ring.size())
		if _warmup_done:
			_sample_ms.append(wall_ms)
			_sample_frames += 1
			_max_frame_ms = maxf(_max_frame_ms, wall_ms)
			if wall_ms >= HITCH_MS:
				_hitch_count += 1
				_sum_hitch_ms += wall_ms
			if wall_ms >= HITCH_HARD_MS:
				_hitch_hard_count += 1
	if _auto:
		_tick_auto(now)
	_refresh_hud()


func _spawn(n: int, layers: int, pressure_mode: bool) -> void:
	for a in agents:
		if is_instance_valid(a):
			a.free()
	agents.clear()
	cache.clear()
	cache.reset_stats()
	library.loaded_groups.clear()
	var t0 := Time.get_ticks_msec()
	if pressure_mode:
		_pressure_prepare_and_maybe_preload()
	else:
		library.ensure_group("idle", 0, true)
		library.ensure_group("walk", 0, true)
	_load_ms_at_config = Time.get_ticks_msec() - t0
	var grid := ceili(sqrt(float(n)))
	var spacing := 36.0 if n <= 50 else 28.0
	var swap_sec := PRESSURE_GEAR_SWAP_SEC if pressure_mode else 0.0
	for i in n:
		var ag = AgentScript.new()
		ag.position = Vector2((i % grid - grid * 0.5) * spacing, (i / grid - grid * 0.5) * spacing * 0.6)
		agents_root.add_child(ag)
		ag.setup(
			library,
			helper,
			layers,
			5000 + i * 17,
			Vector2(1000, 560),
			i % GEAR_SET_COUNT,
			GEAR_SET_COUNT,
			swap_sec
		)
		agents.append(ag)
	_warmup_done = false
	_sample_ms.clear()
	_sample_frames = 0
	_hitch_count = 0
	_hitch_hard_count = 0
	_max_frame_ms = 0.0
	_sum_hitch_ms = 0.0
	_gear_swaps_sample = 0
	_ring_n = 0
	_ring_i = 0
	_prev_usec = Time.get_ticks_usec()


func _start_suite() -> void:
	DirAccess.make_dir_recursive_absolute(lab_abs)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	_csv_path = lab_abs.path_join("feasibility_runtime_%s.csv" % stamp)
	_csv = FileAccess.open(_csv_path, FileAccess.WRITE)
	_csv.store_line(
		"agents,layers,fps_wall,fps_counted,low1_fps,avg_frame_ms,"
		+ "vram_mb,ram_static_mb,os_working_set_mb,"
		+ "cache_hits,cache_misses,cache_evictions,cache_resident_mb,cache_budget_mb,"
		+ "load_groups_ms,miss_latency_last_ms,load_time_ms_total,sample_frames,sample_wall_sec"
	)
	_queue.clear()
	for layers in [5, 8]:
		for n_agents in [50, 100]:
			_queue.append({"agents": n_agents, "layers": layers, "pressure": false})
	_phase = "next"
	_phase_start_usec = Time.get_ticks_usec()
	print("Feasibility suite → ", _csv_path)


func _start_pressure() -> void:
	DirAccess.make_dir_recursive_absolute(lab_abs)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	_csv_path = lab_abs.path_join("feasibility_cache_pressure_%s.csv" % stamp)
	_csv = FileAccess.open(_csv_path, FileAccess.WRITE)
	_csv.store_line(
		"agents,layers,gear_sets,needed_all_sets_mb,needed_walk_sets_mb,preloaded,"
		+ "fps_wall,fps_counted,low1_fps,avg_frame_ms,max_frame_ms,"
		+ "hitch_gt_33,hitch_gt_50,sum_hitch_ms,gear_swaps,"
		+ "vram_mon_mb,ram_static_mb,os_working_set_mb,"
		+ "os_gpu_used_before_mb,os_gpu_used_after_preload_mb,os_gpu_used_sample_end_mb,os_gpu_free_before_mb,"
		+ "cache_hits,cache_misses,cache_evictions,cache_resident_mb,"
		+ "evict_with_live_refs,held_outside_cache,held_unique_textures,"
		+ "miss_latency_last_ms,miss_latency_max_ms,load_time_ms_total,preload_ms,"
		+ "sample_frames,sample_wall_sec,gear_files"
	)
	_queue.clear()
	_queue.append({"agents": PRESSURE_AGENTS, "layers": PRESSURE_LAYERS, "pressure": true})
	_phase = "next"
	_phase_start_usec = Time.get_ticks_usec()
	print("Feasibility CACHE-PRESSURE (no 160MB cap, 30s sample) → ", _csv_path)
	print("gear_sets=%d | gear_files=%s" % [GEAR_SET_COUNT, str(cache.use_gear_set_files)])


func _pressure_prepare_and_maybe_preload() -> void:
	## Fact sizes: one packed library × N independent gear sets.
	var one_lib := float(cache.total_library_rgba_bytes()) / (1024.0 * 1024.0)
	var walk_ids: Array = library.groups["walk"]["atlas_ids"]
	var one_walk := float(cache.set_rgba_bytes(walk_ids)) / (1024.0 * 1024.0)
	_needed_all_sets_mb = one_lib * float(GEAR_SET_COUNT)
	_needed_walk_sets_mb = one_walk * float(GEAR_SET_COUNT)
	var gpu := _read_os_gpu_memory()
	_os_gpu_total_mb = float(gpu.get("total_mb", -1.0))
	_os_gpu_used_mb_before = float(gpu.get("used_mb", -1.0))
	_os_gpu_free_mb_before = float(gpu.get("free_mb", -1.0))
	print(
		"NEED all_sets=%.1fMB walk_sets=%.1fMB | OS GPU free=%.0fMB used=%.0fMB total=%.0fMB" % [
			_needed_all_sets_mb, _needed_walk_sets_mb,
			_os_gpu_free_mb_before, _os_gpu_used_mb_before, _os_gpu_total_mb
		]
	)
	# Prefer full library×sets if free VRAM allows; else walk×sets; else skip preload.
	var preload_target := ""
	if _os_gpu_free_mb_before < 0.0:
		preload_target = "all" # OS probe failed — still try full preload (desktop assumption)
	elif _needed_all_sets_mb <= _os_gpu_free_mb_before * 0.90:
		preload_target = "all"
	elif _needed_walk_sets_mb <= _os_gpu_free_mb_before * 0.90:
		preload_target = "walk"
	else:
		preload_target = ""
		print("SKIP preload: needed exceeds ~90% free VRAM")
	_preloaded = false
	_preload_ms = 0
	if preload_target != "":
		var t0 := Time.get_ticks_msec()
		var groups: Array = ["idle", "walk", "spot", "walk_tr"] if preload_target == "all" else ["idle", "walk"]
		for set_id in GEAR_SET_COUNT:
			for g in groups:
				library.ensure_group(str(g), set_id, true)
		_preload_ms = Time.get_ticks_msec() - t0
		_preloaded = true
		print("PRELOAD %s done in %d ms | resident=%.1fMB" % [preload_target, _preload_ms, cache.resident_mb()])
	var gpu2 := _read_os_gpu_memory()
	_os_gpu_used_mb_after_preload = float(gpu2.get("used_mb", -1.0))


func _tick_auto(now: int) -> void:
	var elapsed := float(now - _phase_start_usec) / 1e6
	if _phase == "next":
		if _queue.is_empty():
			if _pressure:
				_append_pressure_report()
			else:
				_write_report()
			if _csv:
				_csv.close()
			print("Feasibility done")
			get_tree().quit()
			return
		var cfg: Dictionary = _queue.pop_front()
		_spawn(int(cfg["agents"]), int(cfg["layers"]), bool(cfg.get("pressure", false)))
		_phase = "warmup"
		_phase_start_usec = Time.get_ticks_usec()
		_phase_dur = WARMUP_SEC
		return
	if _phase == "warmup" and elapsed >= _phase_dur:
		_warmup_done = true
		_sample_ms.clear()
		_sample_frames = 0
		_hitch_count = 0
		_hitch_hard_count = 0
		_max_frame_ms = 0.0
		_sum_hitch_ms = 0.0
		_sample_start_usec = Time.get_ticks_usec()
		cache.reset_stats()
		_gear_swaps_sample = _total_gear_swaps()
		_phase = "sample"
		_phase_start_usec = _sample_start_usec
		_phase_dur = PRESSURE_SAMPLE_SEC if _pressure else SAMPLE_SEC
		return
	if _phase == "sample" and elapsed >= _phase_dur:
		var row := _capture_row()
		_rows.append(row)
		if _pressure:
			_pressure_row = row
			_write_pressure_csv(row)
		else:
			_write_csv_row(row)
		_phase = "next"
		_phase_start_usec = Time.get_ticks_usec()


func _total_gear_swaps() -> int:
	var n := 0
	for a in agents:
		n += int(a.gear_swaps)
	return n


func _active_walk_set_mb() -> float:
	var ids: Array = library.groups["walk"]["atlas_ids"]
	return float(cache.set_rgba_bytes(ids)) / (1024.0 * 1024.0)


func _capture_row() -> Dictionary:
	var avg := 0.0
	var low1 := 0.0
	if _sample_ms.size() > 0:
		var sum := 0.0
		var sorted: Array = []
		for v in _sample_ms:
			sum += v
			sorted.append(v)
		avg = sum / float(_sample_ms.size())
		sorted.sort()
		var idx := clampi(int(ceil(float(sorted.size()) * 0.99)) - 1, 0, sorted.size() - 1)
		low1 = 1000.0 / maxf(float(sorted[idx]), 0.001)
	var wall_sec := float(Time.get_ticks_usec() - _sample_start_usec) / 1e6
	var fps_counted := float(_sample_frames) / maxf(wall_sec, 0.0001)
	_os_working_set_mb = _read_os_working_set_mb()
	var gpu_end := _read_os_gpu_memory()
	_os_gpu_used_mb_sample_end = float(gpu_end.get("used_mb", -1.0))
	var walk_mb: float = _active_walk_set_mb()
	var budget: float = float(cache.budget_mb())
	var swaps: int = _total_gear_swaps() - _gear_swaps_sample
	var fps_wall := 0.0
	if _sample_ms.size() > 0 and avg > 0.0:
		fps_wall = 1000.0 / avg
	var held: Dictionary = cache.unique_textures_held_by(agents)
	var outside: Array = cache.textures_held_outside_cache(agents)
	_held_unique_textures = held.size()
	_held_outside_cache = outside.size()
	return {
		"agents": agents.size(),
		"layers": agents[0].layer_count if agents.size() else 0,
		"gear_sets": GEAR_SET_COUNT,
		"budget_mb": budget,
		"needed_all_sets_mb": _needed_all_sets_mb,
		"needed_walk_sets_mb": _needed_walk_sets_mb,
		"preloaded": _preloaded,
		"preload_ms": _preload_ms,
		"active_walk_set_mb": walk_mb,
		"active_fits_budget": walk_mb <= budget or _pressure,
		"fps_wall": fps_wall,
		"fps_counted": fps_counted,
		"low1_fps": low1,
		"avg_frame_ms": avg,
		"max_frame_ms": _max_frame_ms,
		"hitch_gt_33": _hitch_count,
		"hitch_gt_50": _hitch_hard_count,
		"sum_hitch_ms": _sum_hitch_ms,
		"gear_swaps": swaps,
		"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0),
		"ram_static_mb": OS.get_static_memory_usage() / (1024.0 * 1024.0),
		"os_working_set_mb": _os_working_set_mb,
		"os_gpu_used_before_mb": _os_gpu_used_mb_before,
		"os_gpu_used_after_preload_mb": _os_gpu_used_mb_after_preload,
		"os_gpu_used_sample_end_mb": _os_gpu_used_mb_sample_end,
		"os_gpu_free_before_mb": _os_gpu_free_mb_before,
		"os_gpu_total_mb": _os_gpu_total_mb,
		"cache_hits": cache.hits,
		"cache_misses": cache.misses,
		"cache_evictions": cache.evictions,
		"cache_resident_mb": cache.resident_mb(),
		"cache_budget_mb": budget,
		"evict_with_live_refs": cache.evict_with_live_refs,
		"held_outside_cache": _held_outside_cache,
		"held_unique_textures": _held_unique_textures,
		"load_groups_ms": _load_ms_at_config,
		"miss_latency_last_ms": cache.last_miss_latency_ms,
		"miss_latency_max_ms": cache.max_miss_latency_ms,
		"load_time_ms_total": cache.load_time_ms_total,
		"sample_frames": _sample_frames,
		"sample_wall_sec": wall_sec,
		"gear_files": cache.use_gear_set_files,
		"resident_sets": cache.resident_set_ids(),
	}


func _read_os_working_set_mb() -> float:
	var pid := OS.get_process_id()
	var out: Array = []
	var err := OS.execute(
		"powershell",
		["-NoProfile", "-Command", "(Get-Process -Id %d).WorkingSet64/1MB" % pid],
		out,
		true
	)
	if err != 0 or out.is_empty():
		return -1.0
	return float(str(out[0]).strip_edges())


func _read_os_gpu_memory() -> Dictionary:
	## nvidia-smi board-level used/free — reliable for OpenGL Compatibility (per-process often N/A).
	var out: Array = []
	var err := OS.execute(
		"nvidia-smi",
		[
			"--query-gpu=memory.total,memory.used,memory.free",
			"--format=csv,noheader,nounits"
		],
		out,
		true
	)
	if err != 0 or out.is_empty():
		return {"total_mb": -1.0, "used_mb": -1.0, "free_mb": -1.0}
	var parts := str(out[0]).strip_edges().split(",")
	if parts.size() < 3:
		return {"total_mb": -1.0, "used_mb": -1.0, "free_mb": -1.0}
	return {
		"total_mb": float(parts[0].strip_edges()),
		"used_mb": float(parts[1].strip_edges()),
		"free_mb": float(parts[2].strip_edges()),
	}


func _write_csv_row(m: Dictionary) -> void:
	if _csv == null:
		return
	var line := "%d,%d,%.2f,%.2f,%.2f,%.3f,%.2f,%.2f,%.2f,%d,%d,%d,%.2f,%.1f,%d,%d,%d,%d,%.3f" % [
		m["agents"], m["layers"], m["fps_wall"], m["fps_counted"], m["low1_fps"], m["avg_frame_ms"],
		m["vram_mb"], m["ram_static_mb"], m["os_working_set_mb"],
		m["cache_hits"], m["cache_misses"], m["cache_evictions"], m["cache_resident_mb"], m["cache_budget_mb"],
		m["load_groups_ms"], m["miss_latency_last_ms"], m["load_time_ms_total"],
		m["sample_frames"], m["sample_wall_sec"]
	]
	_csv.store_line(line)
	_csv.flush()
	print("CSV: ", line)


func _write_pressure_csv(m: Dictionary) -> void:
	if _csv == null:
		return
	var line := (
		"%d,%d,%d,%.2f,%.2f,%s,%.2f,%.2f,%.2f,%.3f,%.3f,%d,%d,%.1f,%d,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%d,%d,%d,%.2f,%d,%d,%d,%d,%d,%d,%d,%d,%.3f,%s"
		% [
			m["agents"], m["layers"], m["gear_sets"],
			m["needed_all_sets_mb"], m["needed_walk_sets_mb"], str(m["preloaded"]).to_lower(),
			m["fps_wall"], m["fps_counted"], m["low1_fps"], m["avg_frame_ms"], m["max_frame_ms"],
			m["hitch_gt_33"], m["hitch_gt_50"], m["sum_hitch_ms"], m["gear_swaps"],
			m["vram_mb"], m["ram_static_mb"], m["os_working_set_mb"],
			m["os_gpu_used_before_mb"], m["os_gpu_used_after_preload_mb"], m["os_gpu_used_sample_end_mb"],
			m["os_gpu_free_before_mb"],
			m["cache_hits"], m["cache_misses"], m["cache_evictions"], m["cache_resident_mb"],
			m["evict_with_live_refs"], m["held_outside_cache"], m["held_unique_textures"],
			m["miss_latency_last_ms"], m["miss_latency_max_ms"], m["load_time_ms_total"], m["preload_ms"],
			m["sample_frames"], m["sample_wall_sec"], str(m["gear_files"]).to_lower()
		]
	)
	_csv.store_line(line)
	_csv.flush()
	print("PRESSURE CSV: ", line)


func _refresh_hud() -> void:
	if hud == null:
		return
	var avg := 0.0
	if _ring_n > 0:
		var s := 0.0
		for i in _ring_n:
			s += _ring[i]
		avg = s / float(_ring_n)
	var mode := "pressure" if _pressure else ("suite" if _auto else "manual")
	hud.text = "\n".join([
		"Feasibility (%s) budget=%.0fMB gear_sets=%d files=%s" % [
			mode, cache.budget_mb(), GEAR_SET_COUNT, str(cache.use_gear_set_files)
		],
		"FPS wall≈%.0f | agents=%d cache=%.0fMB hits=%d miss=%d evict=%d" % [
			1000.0 / maxf(avg, 0.001), agents.size(), cache.resident_mb(),
			cache.hits, cache.misses, cache.evictions
		],
		"VRAM mon=%.0fMB | RAM static=%.0fMB | maxFrame=%.1fms hitch33=%d" % [
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0),
			OS.get_static_memory_usage() / (1024.0 * 1024.0),
			_max_frame_ms, _hitch_count
		],
		("AUTO " + _phase) if _auto else "Manual",
	])


func _append_pressure_report() -> void:
	var m: Dictionary = _pressure_row
	if m.is_empty() and not _rows.is_empty():
		m = _rows.back()
	var path := lab_abs.path_join("FEASIBILITY_REPORT.md")
	var prev := ""
	if FileAccess.file_exists(path):
		prev = FileAccess.get_file_as_string(path)
		# Replace only §8 on re-run; keep historical §7 (160 MB thrash).
		var marker := "\n## 8. Cache-pressure unrestricted"
		var idx := prev.find(marker)
		if idx >= 0:
			prev = prev.substr(0, idx).strip_edges() + "\n"
	var walk_mb: float = float(m.get("active_walk_set_mb", 0.0))
	var lines: PackedStringArray = []
	lines.append("")
	lines.append("## 8. Cache-pressure unrestricted (no 160 MB cap)")
	lines.append("")
	lines.append("Generated: %s" % Time.get_datetime_string_from_system())
	lines.append("")
	lines.append("Same scenario as §7 (**50×5**, **8** real gear atlas sets, gear swaps) but **without** the artificial 160 MB LRU cap. Sample **30 s** wall-clock. Matrix not re-run.")
	lines.append("")
	lines.append("### Needed texture volume")
	lines.append("")
	lines.append("| Scope | RGBA8 |")
	lines.append("|-------|-------|")
	lines.append("| One packed library (12 atlases) | %.2f MB |" % (float(cache.total_library_rgba_bytes()) / (1024.0 * 1024.0)))
	lines.append("| One walk gear-set | **%.2f MB** |" % walk_mb)
	lines.append("| **8 × full library** (all groups) | **%.2f MB** |" % float(m.get("needed_all_sets_mb", 0)))
	lines.append("| 8 × walk-only | %.2f MB |" % float(m.get("needed_walk_sets_mb", 0)))
	lines.append("| OS GPU free before preload (`nvidia-smi`) | **%.0f MB** / %.0f total |" % [
		float(m.get("os_gpu_free_before_mb", -1)), float(m.get("os_gpu_total_mb", -1))
	])
	lines.append("| Preloaded before sample? | **%s** (preload %d ms) |" % [
		str(m.get("preloaded", false)), int(m.get("preload_ms", 0))
	])
	lines.append("")
	lines.append("### Results (30 s)")
	lines.append("")
	lines.append("| Metric | Value |")
	lines.append("|--------|-------|")
	lines.append("| FPS wall | **%.1f** |" % float(m.get("fps_wall", 0)))
	lines.append("| FPS counted | **%.1f** |" % float(m.get("fps_counted", 0)))
	lines.append("| 1%% low | **%.1f** |" % float(m.get("low1_fps", 0)))
	lines.append("| Avg / max frame ms | %.3f / **%.2f** |" % [
		float(m.get("avg_frame_ms", 0)), float(m.get("max_frame_ms", 0))
	])
	lines.append("| Hitches ≥33.3 / ≥50 ms | %d / %d |" % [int(m.get("hitch_gt_33", 0)), int(m.get("hitch_gt_50", 0))])
	lines.append("| Gear swaps in sample | **%d** |" % int(m.get("gear_swaps", 0)))
	lines.append("| Cache hits / misses / evictions | **%d / %d / %d** |" % [
		int(m.get("cache_hits", 0)), int(m.get("cache_misses", 0)), int(m.get("cache_evictions", 0))
	])
	lines.append("| Evicts with live external refs | **%d** |" % int(m.get("evict_with_live_refs", 0)))
	lines.append("| Sprite-held ImageTextures not in cache | **%d** |" % int(m.get("held_outside_cache", 0)))
	lines.append("| Unique ImageTextures held by sprites | %d |" % int(m.get("held_unique_textures", 0)))
	lines.append("| Cache resident MB | **%.1f** |" % float(m.get("cache_resident_mb", 0)))
	lines.append("| Godot VRAM monitor MB | %.1f |" % float(m.get("vram_mb", 0)))
	lines.append("| OS GPU used before / after preload / sample end (`nvidia-smi`) | **%.0f / %.0f / %.0f MB** |" % [
		float(m.get("os_gpu_used_before_mb", -1)),
		float(m.get("os_gpu_used_after_preload_mb", -1)),
		float(m.get("os_gpu_used_sample_end_mb", -1))
	])
	lines.append("| OS WorkingSet MB | **%.1f** |" % float(m.get("os_working_set_mb", 0)))
	lines.append("| RAM static MB | %.1f |" % float(m.get("ram_static_mb", 0)))
	lines.append("")
	lines.append("CSV: `%s`" % _csv_path)
	lines.append("")
	lines.append("### Why §7 showed cache resident 158.6 MB vs VRAM monitor 2089.6 MB")
	lines.append("")
	lines.append("1. **Cache resident** counts only entries still in the LRU dict (`w×h×4`). At the 160 MB cap it was capped near the budget (~159 MB) even while more textures existed.")
	lines.append("2. **Eviction ≠ GPU free.** `ImageTexture` refs remain alive while any `AtlasTexture` / `Sprite2D.texture` points at them. Removing a key from the cache dict drops the cache’s RefCounted hold, but sprites keep the RID resident. This run records `evict_with_live_refs` and `held_outside_cache` to make that visible.")
	lines.append("3. **Godot `RENDER_VIDEO_MEM_USED` for runtime `ImageTexture` (Compatibility)** is a known unreliable signal in this project (see ASSET_MEMORY_REPORT): it can sit far above both cache accounting and OS GPU deltas.")
	lines.append("4. Prefer **`nvidia-smi` board used/free** (+ WorkingSet) for feasibility decisions; treat the engine VRAM monitor as diagnostic only.")
	lines.append("")
	lines.append("### Read")
	lines.append("")
	lines.append("- Artificial 160 MB limit removed; budget disabled for this addendum.")
	lines.append("- Gear-swap / loco / stance logic unchanged; only preload + sample duration + OS GPU sampling differ.")
	lines.append("- No new animations/models; source `assets/` unchanged.")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(prev + "\n".join(lines) + "\n")
	f.close()
	print("REPORT append → ", path)
	print(
		"PRESSURE8 SUMMARY preloaded=%s resident=%.1f miss=%d evict=%d live_ref_evict=%d outside=%d fps=%.1f low1=%.1f OS_GPU_end=%.0f OS_WS=%.1f" % [
			str(m.get("preloaded", false)), float(m.get("cache_resident_mb", 0)),
			int(m.get("cache_misses", 0)), int(m.get("cache_evictions", 0)),
			int(m.get("evict_with_live_refs", 0)), int(m.get("held_outside_cache", 0)),
			float(m.get("fps_wall", 0)), float(m.get("low1_fps", 0)),
			float(m.get("os_gpu_used_sample_end_mb", -1)), float(m.get("os_working_set_mb", 0))
		]
	)


func _write_report() -> void:
	var bake: Dictionary = {}
	var bp := lab_abs.path_join("bake_stats.json")
	if FileAccess.file_exists(bp):
		bake = JSON.parse_string(FileAccess.get_file_as_string(bp))
	var lines: PackedStringArray = []
	lines.append("# FEASIBILITY_REPORT")
	lines.append("")
	lines.append("Generated: %s" % Time.get_datetime_string_from_system())
	lines.append("Lab: `%s`" % lab_abs)
	lines.append("Source assets unchanged. Lossless crop + dedupe + pack only.")
	lines.append("")
	lines.append("## Bake (full library)")
	lines.append("")
	lines.append("| Metric | Value |")
	lines.append("|--------|-------|")
	lines.append("| Animations | %s |" % str(bake.get("animation_count", "?")))
	lines.append("| Frame instances | %s |" % str(bake.get("total_frames", "?")))
	lines.append("| Unique cells | %s |" % str(bake.get("unique_cells", "?")))
	lines.append("| Pixel verify OK / checked | %s / %s |" % [str(bake.get("verify_ok", "?")), str(bake.get("verify_checked", "?"))])
	lines.append("| Atlases | %s |" % str(bake.get("atlas_count", "?")))
	lines.append("| Atlas RGBA8 theor. | %.2f MB |" % (float(bake.get("atlas_rgba8_bytes", 0)) / (1024.0 * 1024.0)))
	lines.append("")
	lines.append("## Runtime results")
	lines.append("")
	lines.append("| Agents | Layers | FPS wall | 1%% low | Cache hit/miss/evict | Resident MB |")
	lines.append("|--------|--------|----------|---------|----------------------|-------------|")
	for m in _rows:
		lines.append("| %d | %d | %.1f | %.1f | %d/%d/%d | %.1f |" % [
			m["agents"], m["layers"], m["fps_wall"], m["low1_fps"],
			m["cache_hits"], m["cache_misses"], m["cache_evictions"], m["cache_resident_mb"]
		])
	lines.append("")
	lines.append("CSV: `%s`" % _csv_path)
	var path := lab_abs.path_join("FEASIBILITY_REPORT.md")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	print("REPORT → ", path)
