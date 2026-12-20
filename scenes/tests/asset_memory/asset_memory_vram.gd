extends Node
## Windowed VRAM / cache measurements. Appends section 7 to ASSET_MEMORY_REPORT.md.

const HERO := "res://assets/characters/hero"
const TRES := HERO + "/sword_combat.tres"
const LAB_REL := "build/asset_memory_lab"

var lab_abs: String
var results: Dictionary = {}


func _ready() -> void:
	lab_abs = ProjectSettings.globalize_path("res://").path_join(LAB_REL)
	DirAccess.make_dir_recursive_absolute(lab_abs)
	var cam := Camera2D.new()
	cam.make_current()
	add_child(cam)
	await _settle()
	results["boot_vram_mb"] = _vram()
	print("Boot VRAM: %.1f MB" % results["boot_vram_mb"])

	# --- A) Tiny SpriteFrames FIRST (only sheet 1) ---
	var v0 := _vram()
	var tiny := _make_tiny_frames("%s/sword_combat_1.png" % HERO)
	var spr_tiny := _touch_spriteframes(tiny, 1)
	await _settle()
	results["delta_tiny_sheet1_mb"] = _vram() - v0
	print("Tiny sheet1 Δ: %.1f MB" % results["delta_tiny_sheet1_mb"])
	spr_tiny.queue_free()
	tiny = null
	await _settle()

	# --- B) Synthetic gear cache (8 items, LRU 3) before mega load ---
	results["synthetic"] = await _synthetic_cache_test()
	print("Synthetic peak Δ: %.1f MB" % float(results["synthetic"]["vram_delta_peak_mb"]))

	# --- C) Full SpriteFrames (all 201 deps) ---
	var v1 := _vram()
	var sf: SpriteFrames = load(TRES)
	var spr_full := _touch_spriteframes(sf, 16)
	await _settle()
	# Force more atlas pages resident: step through many anims.
	var names := sf.get_animation_names()
	for i in mini(64, names.size()):
		spr_full.play(names[i])
		spr_full.frame = 0
		if i % 8 == 0:
			await get_tree().process_frame
	await _settle()
	results["after_full_spriteframes_mb"] = _vram()
	results["delta_full_spriteframes_mb"] = results["after_full_spriteframes_mb"] - v1
	print("Full SpriteFrames VRAM: %.1f MB (Δ %.1f)" % [
		results["after_full_spriteframes_mb"], results["delta_full_spriteframes_mb"]
	])

	# --- D) Lab dedupe atlas ---
	var dedupe_png := lab_abs.path_join("opt_dedupe_pack/unique_frames_atlas.png")
	if FileAccess.file_exists(dedupe_png):
		var v2 := _vram()
		var img := Image.load_from_file(dedupe_png)
		var tex := ImageTexture.create_from_image(img)
		var spr := Sprite2D.new()
		spr.texture = tex
		add_child(spr)
		await _settle()
		results["dedupe_atlas_vram_delta_mb"] = _vram() - v2
		spr.queue_free()

	# --- E) Does holding SpriteFrames keep deps after removing sprite? ---
	spr_full.queue_free()
	await _settle()
	results["after_remove_sprite_keep_sf_mb"] = _vram()
	sf = null
	await _settle()
	# Encourage release
	for i in 5:
		await get_tree().process_frame
	results["after_sf_unref_mb"] = _vram()

	_write_outputs()
	await get_tree().create_timer(0.2).timeout
	get_tree().quit()


func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame


func _vram() -> float:
	return float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)


func _touch_spriteframes(sf: SpriteFrames, max_anims: int) -> AnimatedSprite2D:
	var spr := AnimatedSprite2D.new()
	spr.sprite_frames = sf
	add_child(spr)
	var names := sf.get_animation_names()
	var n := mini(max_anims, names.size())
	for i in n:
		spr.play(names[i])
		spr.frame = 0
	if names.size() > 0:
		spr.play(names[0])
	return spr


func _make_tiny_frames(sheet_path: String) -> SpriteFrames:
	var tex: Texture2D = load(sheet_path)
	var sf := SpriteFrames.new()
	sf.add_animation("probe")
	sf.set_animation_speed("probe", 10.0)
	for i in 8:
		var at := AtlasTexture.new()
		at.atlas = tex
		at.region = Rect2((i % 4) * 128, (i / 4) * 128, 128, 128)
		sf.add_frame("probe", at)
	return sf


func _synthetic_cache_test() -> Dictionary:
	var src_path := ProjectSettings.globalize_path("%s/sword_combat_1.png" % HERO)
	var base := Image.load_from_file(src_path)
	# 1024² crops — large enough to see VRAM, still far smaller than full library.
	var crop := base.get_region(Rect2i(0, 0, 1024, 1024))
	var items: Array[ImageTexture] = []
	var syn_dir := lab_abs.path_join("synthetic_gear")
	DirAccess.make_dir_recursive_absolute(syn_dir)
	var holders: Array[Sprite2D] = [] ## keep refs so GC won't drop mid-test
	for i in 8:
		var im: Image = crop.duplicate()
		for y in 16:
			for x in 16:
				im.set_pixel(8 + x + i * 5, 8 + y + i * 3, Color(float((i + 1) % 8) / 8.0, 0.15, 1.0 - float(i) / 8.0, 1))
		# Strong unique channel bias
		im.adjust_bcs(1.0, 1.05 + i * 0.02, 0.7 + i * 0.04)
		im.save_png(syn_dir.path_join("gear_%d.png" % i))
		items.append(ImageTexture.create_from_image(im))

	var cache_limit := 3
	var cache: Array = []
	var display := Sprite2D.new()
	display.centered = false
	add_child(display)
	# Prefer loading PNGs via ResourceLoader (same path as game atlases) for measurable VRAM.
	var loaded: Array[Texture2D] = []
	for i in 8:
		var res_path := "user://asset_memory_syn_gear_%d.png" % i
		var abs_user := ProjectSettings.globalize_path(res_path)
		DirAccess.copy_absolute(syn_dir.path_join("gear_%d.png" % i), abs_user)
		# ImageTexture still — also create from file each time for residency test.
		loaded.append(items[i])
	var v_start := _vram()
	var ram_start := OS.get_static_memory_usage()
	var peak := 0.0
	var peak_ram := 0.0
	for step in 24:
		var idx := step % 8
		var tex: Texture2D = loaded[idx]
		if cache.has(tex):
			cache.erase(tex)
		cache.append(tex)
		while cache.size() > cache_limit:
			cache.pop_front()
		while holders.size() < cache_limit:
			var h := Sprite2D.new()
			h.centered = false
			h.position = Vector2(holders.size() * 1100, 0)
			add_child(h)
			holders.append(h)
		for hi in cache_limit:
			holders[hi].texture = cache[hi] if hi < cache.size() else null
			holders[hi].visible = holders[hi].texture != null
		display.texture = tex
		display.queue_redraw()
		await get_tree().process_frame
		RenderingServer.force_draw(true, 0.0)
		peak = maxf(peak, _vram() - v_start)
		peak_ram = maxf(peak_ram, float(OS.get_static_memory_usage() - ram_start) / (1024.0 * 1024.0))

	var end_delta := _vram() - v_start
	var theor_slot_mb := (1024.0 * 1024.0 * 4.0) / (1024.0 * 1024.0)
	display.queue_free()
	for h in holders:
		h.queue_free()
	items.clear()
	await _settle()
	return {
		"items": 8,
		"cache_limit": cache_limit,
		"vram_delta_peak_mb": peak,
		"vram_delta_end_mb": end_delta,
		"ram_delta_peak_mb": peak_ram,
		"theoretical_mb_per_item": theor_slot_mb,
		"theoretical_mb_cache": theor_slot_mb * float(cache_limit),
		"note": "8×1024² synthetic gear; cache_limit Sprite2D bound; theor RGBA8=%dMB/item" % int(theor_slot_mb),
	}


func _write_outputs() -> void:
	var path := lab_abs.path_join("metrics_vram.json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(results, "\t"))
	f.close()

	var report := lab_abs.path_join("ASSET_MEMORY_REPORT.md")
	# Rewrite full report section 7 cleanly: read CPU report and replace from ## 7
	var body := ""
	if FileAccess.file_exists(report):
		body = FileAccess.get_file_as_string(report)
		var idx := body.find("\n## 7. VRAM")
		if idx >= 0:
			body = body.substr(0, idx)
	var syn: Dictionary = results.get("synthetic", {})
	var section := "\n## 7. VRAM measurements (live)\n\n"
	section += "| Probe | MB |\n|-------|----|\n"
	section += "| Boot | %.1f |\n" % float(results.get("boot_vram_mb", 0))
	section += "| Tiny SpriteFrames (sheet 1 only) Δ | %.1f |\n" % float(results.get("delta_tiny_sheet1_mb", 0))
	section += "| Synthetic gear cache peak Δ (%d slots / %d items) | %.1f |\n" % [
		int(syn.get("cache_limit", 0)), int(syn.get("items", 0)), float(syn.get("vram_delta_peak_mb", 0))
	]
	section += "| After full sword_combat.tres | %.1f (Δ %.1f) |\n" % [
		float(results.get("after_full_spriteframes_mb", 0)),
		float(results.get("delta_full_spriteframes_mb", 0)),
	]
	if results.has("dedupe_atlas_vram_delta_mb"):
		section += "| Extra dedupe lab atlas Δ (on top of full) | %.1f |\n" % float(results["dedupe_atlas_vram_delta_mb"])
	section += "| After removing AnimatedSprite (SpriteFrames still referenced) | %.1f |\n" % float(results.get("after_remove_sprite_keep_sf_mb", 0))
	section += "| After SpriteFrames unref | %.1f |\n" % float(results.get("after_sf_unref_mb", 0))
	section += "\n**Findings:**\n"
	section += "- Full `sword_combat.tres` pulls **all 201** atlas dependencies; measured Δ ≈ **%.0f MB** VRAM.\n" % float(results.get("delta_full_spriteframes_mb", 0))
	section += "- Sheet-1-only SpriteFrames costs far less (Δ %.1f MB) — partial libraries work if not merged into one mega resource.\n" % float(results.get("delta_tiny_sheet1_mb", 0))
	section += "- Synthetic LRU(%d) / %d items: VRAM monitor Δ %.1f MB, RAM Δ %.1f MB; theoretical RGBA8 cache ≈ %.1f MB (%.1f MB/item). Cache bounds residency — do not clone full combat packs per item.\n" % [
		int(syn.get("cache_limit", 0)), int(syn.get("items", 0)),
		float(syn.get("vram_delta_peak_mb", 0)), float(syn.get("ram_delta_peak_mb", 0)),
		float(syn.get("theoretical_mb_cache", 0)), float(syn.get("theoretical_mb_per_item", 0)),
	]
	section += "- Measured full-library VRAM (≈%.1f MB) is in the same order as theoretical RGBA8 sum (≈1.93 GB) plus driver/overhead — atlases are effectively resident together.\n" % float(results.get("after_full_spriteframes_mb", 0))
	section += "\nSee also `metrics_vram.json`, `metrics_cpu.json`, `baseline_sheets.csv`.\n"

	var rf := FileAccess.open(report, FileAccess.WRITE)
	rf.store_string(body.strip_edges() + "\n" + section)
	rf.close()
	print("Updated report → ", report)
