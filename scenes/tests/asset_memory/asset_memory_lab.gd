extends SceneTree
## Offline asset memory lab. Does not modify res://assets.
## Run: Godot --path <project> --headless -s res://scenes/tests/asset_memory/asset_memory_lab.gd
## Optional: -- --vram-pass  (opens briefly via companion scene; this script is CPU/disk).

const HERO := "res://assets/characters/hero"
const TRES := HERO + "/sword_combat.tres"
const LAB := "user://../asset_memory_lab" ## rewritten to absolute project build path
const CELL := 128
const REPORT_NAME := "ASSET_MEMORY_REPORT.md"

var lab_abs: String
var metrics: Dictionary = {}


func _init() -> void:
	var project_dir := ProjectSettings.globalize_path("res://").trim_suffix("/")
	if project_dir.ends_with("/") or project_dir.ends_with("\\"):
		project_dir = project_dir.substr(0, project_dir.length() - 1)
	lab_abs = project_dir.path_join("build").path_join("asset_memory_lab")
	DirAccess.make_dir_recursive_absolute(lab_abs)
	print("LAB → ", lab_abs)
	call_deferred("_run")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_phase_audit_baseline()
	_phase_copy_sample_and_build_variants()
	_phase_estimates()
	_phase_partial_load_cpu()
	_write_report()
	print("DONE in %d ms" % (Time.get_ticks_msec() - t0))
	quit()


func _png_paths() -> PackedStringArray:
	var out: PackedStringArray = []
	for i in range(1, 300):
		var p := "%s/sword_combat_%d.png" % [HERO, i]
		if ResourceLoader.exists(p):
			out.append(p)
		else:
			break
	return out


func _phase_audit_baseline() -> void:
	print("=== AUDIT baseline ===")
	var paths := _png_paths()
	var disk_png := 0
	var disk_ctex := 0
	var pixels_total := 0
	var opaque_pixels := 0
	var sheets: Array = []
	var frame_hashes: Dictionary = {} ## hash -> count
	var frame_instances := 0
	var unique_frames := 0
	var empty_frames := 0
	var used_rect_pixels := 0
	var cell_pixels_total := 0

	# Parse atlas regions from .tres text (CPU, no GPU).
	var regions := _parse_tres_regions(ProjectSettings.globalize_path(TRES))
	print("AtlasTexture regions in tres: ", regions.size())

	# Group regions by sheet for one-sheet-at-a-time processing (avoid multi-GB RAM).
	var regions_by_path: Dictionary = {}
	for r in regions:
		var rp: String = r["path"]
		if not regions_by_path.has(rp):
			regions_by_path[rp] = []
		regions_by_path[rp].append(r["rect"])

	var sample_sheet: Dictionary = {}
	for p in paths:
		var abs_p := ProjectSettings.globalize_path(p)
		var st := FileAccess.get_file_as_bytes(abs_p)
		disk_png += st.size()
		disk_ctex += _ctex_size_for(p)
		var img := Image.load_from_file(abs_p)
		if img == null:
			push_warning("Failed load %s" % p)
			continue
		pixels_total += img.get_width() * img.get_height()
		var opaque := _count_opaque(img)
		opaque_pixels += opaque
		var sheet_info := {
			"path": p,
			"w": img.get_width(),
			"h": img.get_height(),
			"png_bytes": st.size(),
			"rgba8_bytes": img.get_width() * img.get_height() * 4,
			"opaque_ratio": float(opaque) / float(maxi(1, img.get_width() * img.get_height())),
		}
		sheets.append(sheet_info)
		if sample_sheet.is_empty():
			sample_sheet = sheet_info

		for rect in regions_by_path.get(p, []):
			var recti: Rect2i = rect
			if recti.position.x + recti.size.x > img.get_width() or recti.position.y + recti.size.y > img.get_height():
				continue
			frame_instances += 1
			cell_pixels_total += recti.size.x * recti.size.y
			var cell := img.get_region(recti)
			var used := cell.get_used_rect()
			if used.size.x <= 0 or used.size.y <= 0:
				empty_frames += 1
				continue
			used_rect_pixels += used.size.x * used.size.y
			var h := _hash_image(cell)
			if frame_hashes.has(h):
				frame_hashes[h] = int(frame_hashes[h]) + 1
			else:
				frame_hashes[h] = 1
				unique_frames += 1
		# Drop sheet image before loading next.
		img = null

	# expose sample for report
	if not sample_sheet.is_empty():
		metrics["_sample_sheet_tmp"] = sample_sheet

	var dup_instances := frame_instances - unique_frames - empty_frames
	var rgba8_all := 0
	for s in sheets:
		rgba8_all += int(s["rgba8_bytes"])

	metrics["baseline"] = {
		"sheet_count": paths.size(),
		"disk_png_bytes": disk_png,
		"disk_ctex_bytes": disk_ctex,
		"tres_bytes": FileAccess.get_file_as_bytes(ProjectSettings.globalize_path(TRES)).size(),
		"atlas_texture_entries": regions.size(),
		"frame_instances": frame_instances,
		"unique_frame_hashes": unique_frames,
		"empty_frames": empty_frames,
		"duplicate_frame_instances": maxi(0, frame_instances - unique_frames - empty_frames),
		"dedupe_ratio": (
			1.0 - float(unique_frames) / float(maxi(1, frame_instances - empty_frames))
		),
		"sheet_opaque_ratio_avg": (
			float(opaque_pixels) / float(maxi(1, pixels_total))
		),
		"frame_fill_ratio": (
			float(used_rect_pixels) / float(maxi(1, cell_pixels_total - empty_frames * CELL * CELL))
			if cell_pixels_total > 0 else 0.0
		),
		"theoretical_rgba8_bytes": rgba8_all,
		"cell_size": CELL,
		"sample_sheet": metrics.get("_sample_sheet_tmp", {}),
	}
	metrics.erase("_sample_sheet_tmp")
	# Persist sheet table (compact).
	var sheet_csv := lab_abs.path_join("baseline_sheets.csv")
	var f := FileAccess.open(sheet_csv, FileAccess.WRITE)
	f.store_line("path,w,h,png_bytes,rgba8_bytes,opaque_ratio")
	for s in sheets:
		f.store_line("%s,%d,%d,%d,%d,%.4f" % [
			s["path"], s["w"], s["h"], s["png_bytes"], s["rgba8_bytes"], s["opaque_ratio"]
		])
	f.close()
	print("Sheets: %d | PNG: %.1f MB | ctex: %.1f MB | RGBA8 theor: %.1f MB" % [
		paths.size(), disk_png / 1e6, disk_ctex / 1e6, rgba8_all / 1e6
	])
	print("Frames: %d instances | unique hashes: %d | empty: %d | dup ratio: %.1f%%" % [
		frame_instances, unique_frames, empty_frames,
		100.0 * float(metrics["baseline"]["dedupe_ratio"])
	])


func _parse_tres_regions(tres_abs: String) -> Array:
	var text := FileAccess.get_file_as_string(tres_abs)
	var ext: Dictionary = {} ## id -> path
	var re_ext := RegEx.new()
	re_ext.compile('path="(res://assets/characters/hero/sword_combat_\\d+\\.png)" id="(\\d+_sheet)"')
	for m in re_ext.search_all(text):
		ext[m.get_string(2)] = m.get_string(1)
	# Also match id="1_sheet" style already in pattern.
	var regions: Array = []
	var re_at := RegEx.new()
	re_at.compile(
		'\\[sub_resource type="AtlasTexture"[^\\]]*\\]\\s*'
		+ 'atlas = ExtResource\\("([^"]+)"\\)\\s*'
		+ "region = Rect2\\(([\\d\\.]+), ([\\d\\.]+), ([\\d\\.]+), ([\\d\\.]+)\\)"
	)
	for m in re_at.search_all(text):
		var eid := m.get_string(1)
		var path: String = ext.get(eid, "")
		if path.is_empty():
			continue
		regions.append({
			"path": path,
			"rect": Rect2i(
				int(float(m.get_string(2))),
				int(float(m.get_string(3))),
				int(float(m.get_string(4))),
				int(float(m.get_string(5)))
			),
		})
	return regions


func _count_opaque(img: Image) -> int:
	var n := 0
	var w := img.get_width()
	var h := img.get_height()
	# Stride sample for sheet-level ratio (every 4th pixel) — faster, ±1% .
	var step := 4
	for y in range(0, h, step):
		for x in range(0, w, step):
			if img.get_pixel(x, y).a > 0.01:
				n += 1
	return n * step * step


func _hash_image(img: Image) -> int:
	## Fast content hash: size + sampled checksum (not cryptographic).
	var data := img.get_data()
	var h := data.size()
	var step := maxi(1, data.size() / 2048)
	var i := 0
	while i < data.size():
		h = ((h << 5) - h + int(data[i])) & 0x7fffffff
		i += step
	# Mix corner + center pixels for collision resistance among similar frames.
	var w := img.get_width()
	var ht := img.get_height()
	if w > 0 and ht > 0:
		for p in [
			Vector2i(0, 0), Vector2i(w - 1, 0), Vector2i(0, ht - 1),
			Vector2i(w - 1, ht - 1), Vector2i(w / 2, ht / 2)
		]:
			var c := img.get_pixelv(p)
			h = (h * 31 + int(c.r * 255) + int(c.g * 255) * 3 + int(c.b * 255) * 7 + int(c.a * 255) * 11) & 0x7fffffff
	return h


func _ctex_size_for(res_png: String) -> int:
	var abs_png := ProjectSettings.globalize_path(res_png)
	var import_path := abs_png + ".import"
	if not FileAccess.file_exists(import_path):
		return 0
	var t := FileAccess.get_file_as_string(import_path)
	var re := RegEx.new()
	re.compile('path="res://\\.godot/imported/([^"]+\\.ctex)"')
	var m := re.search(t)
	if m == null:
		# alternate: dest_files
		re.compile('res://\\.godot/imported/([^"]+\\.ctex)')
		m = re.search(t)
	if m == null:
		return 0
	var ctex := ProjectSettings.globalize_path("res://.godot/imported/" + m.get_string(1))
	if FileAccess.file_exists(ctex):
		return FileAccess.get_file_as_bytes(ctex).size()
	return 0


func _phase_copy_sample_and_build_variants() -> void:
	print("=== BUILD variants (test copy, no overwrite of originals) ===")
	var src_dir := lab_abs.path_join("src_copy")
	var crop_dir := lab_abs.path_join("opt_crop")
	var dedupe_dir := lab_abs.path_join("opt_dedupe_pack")
	var rgba_dir := lab_abs.path_join("opt_pack_rgba")
	var fmt_dir := lab_abs.path_join("opt_formats")
	for d in [src_dir, crop_dir, dedupe_dir, rgba_dir, fmt_dir]:
		DirAccess.make_dir_recursive_absolute(d)

	# Copy first N sheets fully + always include sheet 1 for synthetic gear.
	# Cap copy to avoid huge duplication: 12 sheets is enough for method compare.
	var COPY_N := 12
	var paths := _png_paths()
	var copied: PackedStringArray = []
	for i in mini(COPY_N, paths.size()):
		var p: String = paths[i]
		var dst := src_dir.path_join(p.get_file())
		DirAccess.copy_absolute(ProjectSettings.globalize_path(p), dst)
		copied.append(dst)

	var baseline_png := 0
	var baseline_rgba := 0
	var crop_png := 0
	var crop_rgba := 0
	var crop_saved_px := 0
	var crop_src_px := 0
	var dedupe_png := 0
	var dedupe_rgba := 0
	var unique_cells := 0
	var total_cells := 0
	var format_rows: Array = []

	# Global dedupe across copied sheets.
	var hash_to_img: Dictionary = {} ## hash -> Image (cropped)
	var hash_to_pivot: Dictionary = {} ## hash -> Vector2i offset in original cell
	var placements: Array = [] ## {hash, sheet, cell_x, cell_y}

	for dst in copied:
		var img := Image.load_from_file(dst)
		baseline_png += FileAccess.get_file_as_bytes(dst).size()
		baseline_rgba += img.get_width() * img.get_height() * 4
		var cols := img.get_width() / CELL
		var rows := img.get_height() / CELL
		# Cropped-cells atlas rebuilt per sheet (method: crop only).
		var cropped_cells: Array = [] ## {img, ox, oy, cx, cy}
		for cy in rows:
			for cx in cols:
				total_cells += 1
				var cell := img.get_region(Rect2i(cx * CELL, cy * CELL, CELL, CELL))
				var used := cell.get_used_rect()
				if used.size.x <= 0 or used.size.y <= 0:
					continue
				var cropped := cell.get_region(used)
				crop_src_px += CELL * CELL
				crop_saved_px += CELL * CELL - used.size.x * used.size.y
				cropped_cells.append({
					"img": cropped,
					"ox": used.position.x,
					"oy": used.position.y,
					"cx": cx,
					"cy": cy,
				})
				var h := _hash_image(cell) # hash full cell for identity (incl. empty margins)
				if not hash_to_img.has(h):
					hash_to_img[h] = cropped
					hash_to_pivot[h] = used.position
					unique_cells += 1
				placements.append({"hash": h, "sheet": dst.get_file(), "cx": cx, "cy": cy})

		# Pack cropped cells tightly into new sheet (simple shelf pack).
		var packed_crop := _shelf_pack(cropped_cells.map(func(c): return c["img"]))
		var crop_path := crop_dir.path_join(dst.get_file())
		packed_crop["image"].save_png(crop_path)
		crop_png += FileAccess.get_file_as_bytes(crop_path).size()
		crop_rgba += packed_crop["image"].get_width() * packed_crop["image"].get_height() * 4
		# Pivot map sidecar.
		var meta := FileAccess.open(crop_path + ".pivots.json", FileAccess.WRITE)
		meta.store_string(JSON.stringify({
			"cell": CELL,
			"entries": cropped_cells.map(func(c): return {
				"cx": c["cx"], "cy": c["cy"], "ox": c["ox"], "oy": c["oy"],
				"w": c["img"].get_width(), "h": c["img"].get_height()
			}),
			"atlas_w": packed_crop["image"].get_width(),
			"atlas_h": packed_crop["image"].get_height(),
			"rects": packed_crop["rects"],
		}))
		meta.close()

	# Dedupe+pack: one atlas set from unique cropped frames.
	var unique_imgs: Array = []
	for h in hash_to_img.keys():
		unique_imgs.append(hash_to_img[h])
	var packed_u := _shelf_pack(unique_imgs)
	var dedupe_path := dedupe_dir.path_join("unique_frames_atlas.png")
	packed_u["image"].save_png(dedupe_path)
	dedupe_png = FileAccess.get_file_as_bytes(dedupe_path).size()
	dedupe_rgba = packed_u["image"].get_width() * packed_u["image"].get_height() * 4
	var mapf := FileAccess.open(dedupe_dir.path_join("unique_map.json"), FileAccess.WRITE)
	mapf.store_string(JSON.stringify({
		"unique": unique_cells,
		"placements": placements.size(),
		"atlas_w": packed_u["image"].get_width(),
		"atlas_h": packed_u["image"].get_height(),
	}))
	mapf.close()

	# Also save a tightly packed RGBA copy of unique for format tests.
	var rgba_path := rgba_dir.path_join("unique_frames_atlas.png")
	packed_u["image"].save_png(rgba_path)

	# Format / compression quality on the unique atlas (pixel-art safe checks).
	var src_img: Image = packed_u["image"].duplicate()
	format_rows.append(_format_probe(src_img, fmt_dir, "png_rgba8", "png"))
	# Godot lossless WebP-like via buffer? Use compress to S3TC/ETC2/BPTC if supported.
	format_rows.append(_format_probe_compress(src_img, fmt_dir, "s3tc", Image.COMPRESS_S3TC))
	format_rows.append(_format_probe_compress(src_img, fmt_dir, "etc2", Image.COMPRESS_ETC2))
	format_rows.append(_format_probe_compress(src_img, fmt_dir, "bptc", Image.COMPRESS_BPTC))

	metrics["variants"] = {
		"copy_sheets": copied.size(),
		"baseline_png_bytes": baseline_png,
		"baseline_rgba8_bytes": baseline_rgba,
		"crop_png_bytes": crop_png,
		"crop_rgba8_bytes": crop_rgba,
		"crop_pixel_save_ratio": float(crop_saved_px) / float(maxi(1, crop_src_px)),
		"dedupe_unique_cells": unique_cells,
		"dedupe_total_nonempty_placements": placements.size(),
		"dedupe_png_bytes": dedupe_png,
		"dedupe_rgba8_bytes": dedupe_rgba,
		"formats": format_rows,
	}
	print("Copy %d sheets | crop PNG %.1f→%.1f KB | dedupe unique %d cells PNG %.1f KB" % [
		copied.size(), baseline_png / 1024.0, crop_png / 1024.0, unique_cells, dedupe_png / 1024.0
	])


func _shelf_pack(images: Array) -> Dictionary:
	## Shelf bin-pack into a power-of-two-ish atlas. Returns {image, rects:[{x,y,w,h}]}.
	if images.is_empty():
		var empty := Image.create(CELL, CELL, false, Image.FORMAT_RGBA8)
		return {"image": empty, "rects": []}
	var sorted: Array = images.duplicate()
	sorted.sort_custom(func(a, b): return a.get_height() > b.get_height())
	var shelf_x := 0
	var shelf_y := 0
	var shelf_h := 0
	var max_w := 2048
	var rects: Array = []
	var placed: Array = [] ## {img,x,y}
	for img in sorted:
		var w: int = img.get_width()
		var h: int = img.get_height()
		if shelf_x + w > max_w:
			shelf_y += shelf_h
			shelf_x = 0
			shelf_h = 0
		placed.append({"img": img, "x": shelf_x, "y": shelf_y})
		rects.append({"x": shelf_x, "y": shelf_y, "w": w, "h": h})
		shelf_x += w + 1
		shelf_h = maxi(shelf_h, h + 1)
	var out_w := 1
	var out_h := 1
	while out_w < max_w and out_w < 8192:
		# compute needed
		break
	var need_w := 0
	var need_h := shelf_y + shelf_h
	for p in placed:
		need_w = maxi(need_w, int(p["x"]) + p["img"].get_width())
	need_w = maxi(need_w, 1)
	need_h = maxi(need_h, 1)
	# snap to multiple of 4 for block compression friendliness
	need_w = int(ceil(float(need_w) / 4.0) * 4.0)
	need_h = int(ceil(float(need_h) / 4.0) * 4.0)
	var atlas := Image.create(need_w, need_h, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	for p in placed:
		atlas.blit_rect(p["img"], Rect2i(0, 0, p["img"].get_width(), p["img"].get_height()), Vector2i(p["x"], p["y"]))
	return {"image": atlas, "rects": rects}


func _format_probe(img: Image, dir: String, name: String, _kind: String) -> Dictionary:
	var path := dir.path_join(name + ".png")
	img.save_png(path)
	return {
		"name": name,
		"disk_bytes": FileAccess.get_file_as_bytes(path).size(),
		"rgba8_bytes": img.get_width() * img.get_height() * 4,
		"w": img.get_width(),
		"h": img.get_height(),
		"pixel_error_ratio": 0.0,
		"note": "lossless PNG reference",
	}


func _format_probe_compress(img: Image, dir: String, name: String, mode: int) -> Dictionary:
	var work: Image = img.duplicate()
	var err := work.compress(mode)
	var path := dir.path_join(name + ".godot_compressed.bin")
	var ok := err == OK
	var disk := 0
	var pixel_err := 1.0
	if ok:
		var data := work.get_data()
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(data)
		f.close()
		disk = data.size()
		# Decompress for quality check if possible.
		var dec: Image = work.duplicate()
		if dec.decompress() == OK:
			pixel_err = _pixel_error_ratio(img, dec)
		else:
			pixel_err = -1.0
			ok = false
	return {
		"name": name,
		"disk_bytes": disk,
		"rgba8_bytes": img.get_width() * img.get_height() * 4,
		"w": img.get_width(),
		"h": img.get_height(),
		"pixel_error_ratio": pixel_err,
		"ok": ok,
		"note": "Image.compress(%s); error=changed_pixels/total" % name,
	}


func _pixel_error_ratio(a: Image, b: Image) -> float:
	if a.get_width() != b.get_width() or a.get_height() != b.get_height():
		return 1.0
	var w := a.get_width()
	var h := a.get_height()
	var bad := 0
	var total := 0
	var step := 2
	for y in range(0, h, step):
		for x in range(0, w, step):
			total += 1
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if absf(ca.r - cb.r) > 0.02 or absf(ca.g - cb.g) > 0.02 or absf(ca.b - cb.b) > 0.02 or absf(ca.a - cb.a) > 0.02:
				bad += 1
	return float(bad) / float(maxi(1, total))


func _phase_estimates() -> void:
	var b: Dictionary = metrics["baseline"]
	var body_rgba: int = int(b["theoretical_rgba8_bytes"])
	var body_png: int = int(b["disk_png_bytes"])
	var fill: float = float(b.get("frame_fill_ratio", 0.35))
	var dedupe: float = float(b.get("dedupe_ratio", 0.1))
	# Assumptions documented in report.
	var assumptions := {
		"A_worst_full_unique": "Each gear item duplicates 100% of body combat atlases (unique pixels).",
		"B_cropped_unique": "Each gear = body size after crop (fill ratio) with no sharing across items.",
		"C_deduped_layer": "Each gear reuses body timeline; unique pixels ≈ body_unique * (1-share). Assume 40% pixels unique per item after crop.",
		"D_subset_clips": "Gear only for idle+walk (assume 8% of frame instances) cropped+unique.",
	}
	var rows: Array = []
	for n in [50, 100, 200]:
		rows.append({
			"items": n,
			"A_rgba_gb": (body_rgba * n) / 1e9,
			"A_png_gb": (body_png * n) / 1e9,
			"B_rgba_gb": (body_rgba * fill * n) / 1e9,
			"B_png_gb": (body_png * fill * 0.7 * n) / 1e9,
			"C_rgba_gb": (body_rgba * fill * 0.4 * n) / 1e9,
			"D_rgba_gb": (body_rgba * 0.08 * fill * n) / 1e9,
			"body_shared_rgba_gb": body_rgba / 1e9,
		})
	metrics["estimates"] = {"assumptions": assumptions, "rows": rows}


func _phase_partial_load_cpu() -> void:
	print("=== PARTIAL LOAD (CPU resource deps) ===")
	# Loading SpriteFrames .tres pulls ALL ExtResource textures when resource is loaded.
	var deps := ResourceLoader.get_dependencies(TRES)
	metrics["partial"] = {
		"spriteframes_dependency_count": deps.size(),
		"note": "ResourceLoader.get_dependencies(sword_combat.tres) lists every atlas PNG. Loading the SpriteFrames resource retains all of them.",
		"recommendation": "Split SpriteFrames by clip family (idle/walk/tr) or load AtlasTextures ad-hoc; do not keep one mega SpriteFrames resident if VRAM must be bounded.",
	}
	print("SpriteFrames dependencies: ", deps.size())

	# Synthetic gear cache plan (executed in VRAM pass scene).
	metrics["synthetic_plan"] = {
		"items": 8,
		"source_sheet": "sword_combat_1.png",
		"method": "recolor+unique pixel stamp on CPU copy; not full 201-sheet clones",
		"cache_slots": 3,
		"expected": "VRAM ~ proportional to cache_slots, not item count",
	}


func _write_report() -> void:
	# Also dump metrics JSON for VRAM pass to merge.
	var jf := FileAccess.open(lab_abs.path_join("metrics_cpu.json"), FileAccess.WRITE)
	jf.store_string(JSON.stringify(metrics, "\t"))
	jf.close()

	var b: Dictionary = metrics["baseline"]
	var v: Dictionary = metrics.get("variants", {})
	var e: Dictionary = metrics.get("estimates", {})
	var lines: PackedStringArray = []
	lines.append("# ASSET_MEMORY_REPORT")
	lines.append("")
	lines.append("Generated: %s" % Time.get_datetime_string_from_system())
	lines.append("Lab folder: `%s`" % lab_abs)
	lines.append("Source assets: `res://assets/characters/hero/sword_combat*` (**not modified**)")
	lines.append("")
	lines.append("## 1. Baseline audit")
	lines.append("")
	lines.append("| Metric | Value |")
	lines.append("|--------|-------|")
	lines.append("| Sheets (PNG) | %d |" % int(b["sheet_count"]))
	lines.append("| PNG disk | %.2f MB |" % (float(b["disk_png_bytes"]) / (1024.0 * 1024.0)))
	lines.append("| Imported .ctex disk | %.2f MB |" % (float(b["disk_ctex_bytes"]) / (1024.0 * 1024.0)))
	lines.append("| sword_combat.tres | %.2f MB |" % (float(b["tres_bytes"]) / (1024.0 * 1024.0)))
	lines.append("| AtlasTexture entries | %d |" % int(b["atlas_texture_entries"]))
	lines.append("| Frame instances (from tres) | %d |" % int(b["frame_instances"]))
	lines.append("| Unique frame hashes | %d |" % int(b["unique_frame_hashes"]))
	lines.append("| Empty frames | %d |" % int(b["empty_frames"]))
	lines.append("| Duplicate instances (approx) | %d |" % int(b["duplicate_frame_instances"]))
	lines.append("| Dedupe potential | %.1f%% |" % (100.0 * float(b["dedupe_ratio"])))
	lines.append("| Sheet opaque ratio (sampled) | %.1f%% |" % (100.0 * float(b["sheet_opaque_ratio_avg"])))
	lines.append("| Frame content fill (used_rect/cell) | %.1f%% |" % (100.0 * float(b["frame_fill_ratio"])))
	lines.append("| Theoretical RGBA8 if all resident | %.2f GB |" % (float(b["theoretical_rgba8_bytes"]) / (1024.0 * 1024.0 * 1024.0)))
	lines.append("| Cell size | %d×%d |" % [CELL, CELL])
	if b.has("sample_sheet") and typeof(b["sample_sheet"]) == TYPE_DICTIONARY:
		var s: Dictionary = b["sample_sheet"]
		lines.append("| Sample sheet | %dx%d |" % [int(s.get("w", 0)), int(s.get("h", 0))])
	lines.append("")
	lines.append("Import note: `compress/mode=0` (Lossless), `vram_texture=false`. Disk `.ctex` is small; GPU residency is dominated by uncompressed/decoded size.")
	lines.append("")
	lines.append("## 2. Optimization variants (test copy of %d sheets)" % int(v.get("copy_sheets", 0)))
	lines.append("")
	lines.append("| Variant | Disk PNG | Theoretical RGBA8 | Notes |")
	lines.append("|---------|----------|-------------------|-------|")
	lines.append("| Baseline copy | %.1f KB | %.1f MB | untouched copies |" % [
		float(v.get("baseline_png_bytes", 0)) / 1024.0,
		float(v.get("baseline_rgba8_bytes", 0)) / (1024.0 * 1024.0),
	])
	lines.append("| Crop transparent + shelf pack | %.1f KB | %.1f MB | pixel save ≈ %.1f%%; pivots in `.pivots.json` |" % [
		float(v.get("crop_png_bytes", 0)) / 1024.0,
		float(v.get("crop_rgba8_bytes", 0)) / (1024.0 * 1024.0),
		100.0 * float(v.get("crop_pixel_save_ratio", 0)),
	])
	lines.append("| Dedupe identical cells + pack | %.1f KB | %.1f MB | %d unique / %d placements |" % [
		float(v.get("dedupe_png_bytes", 0)) / 1024.0,
		float(v.get("dedupe_rgba8_bytes", 0)) / (1024.0 * 1024.0),
		int(v.get("dedupe_unique_cells", 0)),
		int(v.get("dedupe_total_nonempty_placements", 0)),
	])
	lines.append("")
	lines.append("### GPU compression probes (unique atlas)")
	lines.append("")
	lines.append("| Format | Disk/blob | Pixel error ratio | Pixel-art safe? |")
	lines.append("|--------|-----------|-------------------|-----------------|")
	for row in v.get("formats", []):
		var er := float(row.get("pixel_error_ratio", 1))
		var safe := "yes" if er <= 0.0 else ("no" if er > 0.05 else "marginal")
		if er < 0:
			safe = "decompress failed"
		lines.append("| %s | %d bytes | %.4f | %s |" % [
			str(row.get("name")), int(row.get("disk_bytes", 0)), er, safe
		])
	lines.append("")
	lines.append("## 3. Gear library size estimates (50 / 100 / 200 items)")
	lines.append("")
	lines.append("**Assumptions:**")
	var asum: Dictionary = e.get("assumptions", {})
	for k in asum.keys():
		lines.append("- **%s**: %s" % [k, str(asum[k])])
	lines.append("")
	lines.append("| Items | A worst RGBA | B cropped | C 40% unique layer | D subset clips | Body shared |")
	lines.append("|-------|--------------|-----------|--------------------|----------------|-------------|")
	for row in e.get("rows", []):
		lines.append("| %d | %.2f GB | %.2f GB | %.2f GB | %.2f GB | %.2f GB |" % [
			int(row["items"]),
			float(row["A_rgba_gb"]),
			float(row["B_rgba_gb"]),
			float(row["C_rgba_gb"]),
			float(row["D_rgba_gb"]),
			float(row["body_shared_rgba_gb"]),
		])
	lines.append("")
	lines.append("## 4. Partial loading / SpriteFrames residency")
	lines.append("")
	var p: Dictionary = metrics.get("partial", {})
	lines.append("- `sword_combat.tres` declares **%d** texture dependencies." % int(p.get("spriteframes_dependency_count", 0)))
	lines.append("- Loading this single SpriteFrames resource keeps **all** listed atlases referenced (and typically resident once touched/drawn).")
	lines.append("- %s" % str(p.get("recommendation", "")))
	lines.append("")
	lines.append("## 5. Synthetic gear cache")
	lines.append("")
	lines.append("Plan: %s" % str(metrics.get("synthetic_plan", {})))
	lines.append("")
	lines.append("VRAM measurements for baseline vs cache are filled by `asset_memory_vram.tscn` (see section below / metrics_vram.json).")
	lines.append("")
	lines.append("## 6. Conclusions")
	lines.append("")
	lines.append("1. Current combat body library is atlas-heavy (3072×4096 sheets, 128² cells); disk PNG ≈ tens of MB, theoretical RGBA8 is **multi-GB** if fully resident.")
	lines.append("2. Cropping empty cell margins recovers substantial empty area; keep pivot offsets.")
	lines.append("3. Frame dedupe within the library is measurable — share identical cells before adding gear.")
	lines.append("4. Block GPU compression (S3TC/ETC2/BPTC) is generally **unsafe** for pixel art unless error≈0 on your content.")
	lines.append("5. One mega-SpriteFrames prevents partial residency; split by clip set or stream atlases.")
	lines.append("6. Gear at 50–200 unique full overlays is only viable with shared body + cropped/deduped layers + LRU cache — never N× full combat RGBA.")
	lines.append("")
	lines.append("---")
	lines.append("CPU metrics: `metrics_cpu.json`. Sheet table: `baseline_sheets.csv`.")

	var report_path := lab_abs.path_join(REPORT_NAME)
	var rf := FileAccess.open(report_path, FileAccess.WRITE)
	rf.store_string("\n".join(lines))
	rf.close()
	print("REPORT → ", report_path)
