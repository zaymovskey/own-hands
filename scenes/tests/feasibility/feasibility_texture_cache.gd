class_name FeasibilityTextureCache
extends RefCounted
## Byte-budgeted atlas cache with prefetch, LRU eviction, and per-gear-set residency.
## Each (set_id, atlas_id) is an independent ImageTexture loaded from its own atlas file
## under gear_sets/set_N/ (fallback: shared atlases/ + in-memory duplicate for set>0).
## Budget uses theoretical RGBA8 (w*h*4) — reliable vs ImageTexture VRAM monitor gaps.

signal atlas_loaded(cache_key: String)
signal atlas_evicted(cache_key: String)

var lab_abs: String = ""
var budget_bytes: int = 256 * 1024 * 1024
var prefetch_enabled: bool = true
var gear_set_count: int = 8
var use_gear_set_files: bool = false

var _atlases: Dictionary = {} ## key "set:atlas" -> {tex, rgba_bytes, last_used, set_id, atlas_id}
var _bytes: int = 0
var _tick: int = 0
var hits: int = 0
var misses: int = 0
var evictions: int = 0
var load_time_ms_total: int = 0
var last_miss_latency_ms: int = 0
var max_miss_latency_ms: int = 0
var atlas_rgba_bytes: Dictionary = {} ## atlas_id -> int
## Evictions where ImageTexture still had external RefCounted holders (e.g. Sprite2D/AtlasTexture).
var evict_with_live_refs: int = 0
var last_evict_refcount: int = 0


func setup(p_lab: String, p_budget_bytes: int, p_gear_sets: int = 8) -> void:
	lab_abs = p_lab
	budget_bytes = maxi(p_budget_bytes, 1)
	gear_set_count = maxi(p_gear_sets, 1)
	use_gear_set_files = FileAccess.file_exists(
		lab_abs.path_join("gear_sets").path_join("set_0").path_join("atlas_000.png")
	)
	_probe_atlas_sizes()


func setup_mb(p_lab: String, p_budget_mb: float, p_gear_sets: int = 8) -> void:
	setup(p_lab, int(round(p_budget_mb * 1024.0 * 1024.0)), p_gear_sets)


func _probe_atlas_sizes() -> void:
	atlas_rgba_bytes.clear()
	var base := lab_abs.path_join("atlases")
	var dir := DirAccess.open(base)
	if dir == null:
		return
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if fn.begins_with("atlas_") and fn.ends_with(".png"):
			var id := int(fn.trim_prefix("atlas_").trim_suffix(".png"))
			var img := Image.load_from_file(base.path_join(fn))
			if img:
				atlas_rgba_bytes[id] = img.get_width() * img.get_height() * 4
		fn = dir.get_next()
	dir.list_dir_end()


func set_rgba_bytes(atlas_ids: Array) -> int:
	var total := 0
	for id in atlas_ids:
		total += int(atlas_rgba_bytes.get(int(id), 0))
	return total


func budget_mb() -> float:
	return float(budget_bytes) / (1024.0 * 1024.0)


func reset_stats() -> void:
	hits = 0
	misses = 0
	evictions = 0
	load_time_ms_total = 0
	last_miss_latency_ms = 0
	max_miss_latency_ms = 0
	evict_with_live_refs = 0
	last_evict_refcount = 0


func total_library_rgba_bytes() -> int:
	var total := 0
	for id in atlas_rgba_bytes.keys():
		total += int(atlas_rgba_bytes[id])
	return total


func disable_budget() -> void:
	## Effectively unlimited — keep accounting, never evict for size.
	budget_bytes = 1 << 62


func resident_mb() -> float:
	return float(_bytes) / (1024.0 * 1024.0)


func resident_bytes() -> int:
	return _bytes


func resident_count() -> int:
	return _atlases.size()


func resident_set_ids() -> Array[int]:
	var seen: Dictionary = {}
	for k in _atlases.keys():
		seen[int(_atlases[k]["set_id"])] = true
	var out: Array[int] = []
	for s in seen.keys():
		out.append(int(s))
	out.sort()
	return out


func cache_key(set_id: int, atlas_id: int) -> String:
	return "%d:%d" % [set_id, atlas_id]


func pin(atlas_ids: Array, set_id: int = 0, mark_use: bool = true) -> void:
	for id in atlas_ids:
		request(int(id), set_id, mark_use)


func prefetch(atlas_ids: Array, set_id: int = 0) -> void:
	if not prefetch_enabled:
		return
	pin(atlas_ids, set_id, false)


func _atlas_path(set_id: int, atlas_id: int) -> String:
	if use_gear_set_files:
		return lab_abs.path_join("gear_sets").path_join("set_%d" % set_id).path_join(
			"atlas_%03d.png" % atlas_id
		)
	return lab_abs.path_join("atlases").path_join("atlas_%03d.png" % atlas_id)


func request(atlas_id: int, set_id: int = 0, mark_use: bool = true) -> Texture2D:
	_tick += 1
	var key := cache_key(set_id, atlas_id)
	if _atlases.has(key):
		hits += 1
		if mark_use:
			_atlases[key]["last_used"] = _tick
		return _atlases[key]["tex"]
	misses += 1
	var t0 := Time.get_ticks_msec()
	var path := _atlas_path(set_id, atlas_id)
	var img := Image.load_from_file(path)
	if img == null and set_id != 0 and not use_gear_set_files:
		# Fallback: derive independent texture from base atlas PNG.
		img = Image.load_from_file(_atlas_path(0, atlas_id))
		if img:
			img = img.duplicate()
	if img == null:
		push_error("Cache miss load failed: %s" % path)
		last_miss_latency_ms = Time.get_ticks_msec() - t0
		load_time_ms_total += last_miss_latency_ms
		max_miss_latency_ms = maxi(max_miss_latency_ms, last_miss_latency_ms)
		return null
	var tex := ImageTexture.create_from_image(img)
	var nbytes := img.get_width() * img.get_height() * 4
	atlas_rgba_bytes[atlas_id] = nbytes
	last_miss_latency_ms = Time.get_ticks_msec() - t0
	load_time_ms_total += last_miss_latency_ms
	max_miss_latency_ms = maxi(max_miss_latency_ms, last_miss_latency_ms)
	_bytes += nbytes
	_atlases[key] = {
		"tex": tex,
		"rgba_bytes": nbytes,
		"last_used": _tick if mark_use else _tick - 1,
		"set_id": set_id,
		"atlas_id": atlas_id,
	}
	_evict_if_needed(key)
	atlas_loaded.emit(key)
	return tex


func _evict_if_needed(keep_key: String = "") -> void:
	while _bytes > budget_bytes and _atlases.size() > 0:
		var oldest_key := ""
		var oldest_tick := 1 << 30
		for k in _atlases.keys():
			if keep_key != "" and str(k) == keep_key and _atlases.size() > 1:
				continue
			var lu: int = _atlases[k]["last_used"]
			if lu < oldest_tick:
				oldest_tick = lu
				oldest_key = str(k)
		if oldest_key == "":
			break
		var victim: Dictionary = _atlases[oldest_key]
		var tex: Texture2D = victim.get("tex")
		# refcount before erase includes the cache entry itself (>=1).
		var rc := 0
		if tex != null:
			rc = tex.get_reference_count()
		_bytes -= int(victim["rgba_bytes"])
		_atlases.erase(oldest_key)
		evictions += 1
		# After erase, any remaining refs are external (AtlasTexture / Sprite2D / locals).
		if tex != null:
			last_evict_refcount = tex.get_reference_count()
			if last_evict_refcount > 0:
				evict_with_live_refs += 1
		elif rc > 1:
			evict_with_live_refs += 1
			last_evict_refcount = rc - 1
		atlas_evicted.emit(oldest_key)
		if _atlases.size() <= 1 and _bytes > budget_bytes:
			break


func unique_textures_held_by(nodes: Array) -> Dictionary:
	## Returns {instance_id: Texture2D} for ImageTextures currently referenced by Sprite2D layers.
	var held: Dictionary = {}
	for n in nodes:
		if n == null or not is_instance_valid(n):
			continue
		for c in n.get_children():
			if c is Sprite2D:
				var t: Texture2D = (c as Sprite2D).texture
				if t is AtlasTexture:
					var at := t as AtlasTexture
					if at.atlas:
						held[at.atlas.get_instance_id()] = at.atlas
				elif t:
					held[t.get_instance_id()] = t
	return held


func textures_held_outside_cache(nodes: Array) -> Array:
	## ImageTextures referenced by sprites but not present in the cache dict (post-evict leaks).
	var held := unique_textures_held_by(nodes)
	var outside: Array = []
	var in_cache: Dictionary = {}
	for k in _atlases.keys():
		var tex: Texture2D = _atlases[k]["tex"]
		if tex:
			in_cache[tex.get_instance_id()] = true
	for id in held.keys():
		if not in_cache.has(id):
			outside.append(held[id])
	return outside


func clear() -> void:
	_atlases.clear()
	_bytes = 0
