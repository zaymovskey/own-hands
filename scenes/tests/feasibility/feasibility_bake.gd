extends SceneTree
## Lossless crop + dedupe + pack for full sword_combat library into grouped catalogs.
## Does not modify res://assets. Output: build/feasibility_lab/
## Godot --headless --path <project> -s res://scenes/tests/feasibility/feasibility_bake.gd

const SRC_TRES := "res://assets/characters/hero/sword_combat.tres"
const CELL := 128
const ATLAS_MAX_W := 2048
const ATLAS_MAX_H := 4096

var lab: String
var stats: Dictionary = {}


func _init() -> void:
	var root := ProjectSettings.globalize_path("res://").rstrip("/").rstrip("\\")
	lab = root.path_join("build").path_join("feasibility_lab")
	DirAccess.make_dir_recursive_absolute(lab.path_join("atlases"))
	DirAccess.make_dir_recursive_absolute(lab.path_join("groups"))
	call_deferred("_run")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	print("FEASIBILITY BAKE → ", lab)
	print("Loading SpriteFrames (CPU decode; may take a bit)…")
	var sf: SpriteFrames = load(SRC_TRES) as SpriteFrames
	if sf == null:
		push_error("Failed to load %s" % SRC_TRES)
		quit(1)
		return

	var anim_names: PackedStringArray = sf.get_animation_names()
	anim_names.sort()
	print("Animations: ", anim_names.size())

	## Cache source PNGs loaded via Image.load_from_file (exact disk pixels, not imported).
	var src_images: Dictionary = {} ## res_path -> Image

	## unique_key -> {crop:Image, ox, oy, w, h, src_path, sx, sy}
	var uniques: Dictionary = {}
	var uid_list: Array[String] = []
	var anims: Dictionary = {}
	var verify_checked := 0
	var verify_mismatch := 0
	var verify_ok := 0
	var total_frames := 0
	var empty_frames := 0

	for anim in anim_names:
		var group := _group_for(anim)
		var frames_out: Array = []
		var fc := sf.get_frame_count(anim)
		for fi in fc:
			total_frames += 1
			var tex: Texture2D = sf.get_frame_texture(anim, fi)
			var dur := sf.get_frame_duration(anim, fi)
			var cell_img: Image
			var src_path := ""
			var sx := 0
			var sy := 0
			if tex is AtlasTexture:
				var at := tex as AtlasTexture
				var atlas_tex := at.atlas
				src_path = atlas_tex.resource_path if atlas_tex else ""
				var r := at.region
				sx = int(r.position.x)
				sy = int(r.position.y)
				var full: Image = _source_image(src_path, src_images)
				if full != null:
					cell_img = full.get_region(Rect2i(sx, sy, int(r.size.x), int(r.size.y)))
				else:
					cell_img = at.get_image()
			else:
				cell_img = tex.get_image() if tex else null
			if cell_img == null:
				push_warning("Null frame %s #%d" % [anim, fi])
				continue
			if cell_img.get_format() != Image.FORMAT_RGBA8:
				cell_img.convert(Image.FORMAT_RGBA8)
			if cell_img.get_width() != CELL or cell_img.get_height() != CELL:
				var norm := Image.create(CELL, CELL, false, Image.FORMAT_RGBA8)
				norm.fill(Color(0, 0, 0, 0))
				norm.blit_rect(
					cell_img,
					Rect2i(0, 0, mini(CELL, cell_img.get_width()), mini(CELL, cell_img.get_height())),
					Vector2i.ZERO
				)
				cell_img = norm

			var used := cell_img.get_used_rect()
			var ox := 0
			var oy := 0
			var crop: Image
			if used.size.x <= 0 or used.size.y <= 0:
				empty_frames += 1
				crop = Image.create(1, 1, false, Image.FORMAT_RGBA8)
				crop.fill(Color(0, 0, 0, 0))
			else:
				ox = used.position.x
				oy = used.position.y
				crop = cell_img.get_region(used)
				if crop.get_format() != Image.FORMAT_RGBA8:
					crop.convert(Image.FORMAT_RGBA8)

			var key := _hash_bytes(cell_img.get_data())
			if not uniques.has(key):
				uniques[key] = {
					"crop": crop,
					"ox": ox,
					"oy": oy,
					"w": crop.get_width(),
					"h": crop.get_height(),
					"src_path": src_path,
					"sx": sx,
					"sy": sy,
				}
				uid_list.append(key)
				var restored := Image.create(CELL, CELL, false, Image.FORMAT_RGBA8)
				restored.fill(Color(0, 0, 0, 0))
				restored.blit_rect(
					crop, Rect2i(0, 0, crop.get_width(), crop.get_height()), Vector2i(ox, oy)
				)
				verify_checked += 1
				if _images_equal(restored, cell_img):
					verify_ok += 1
				else:
					verify_mismatch += 1

			frames_out.append({"uid": key, "duration": dur})

		anims[anim] = {
			"loop": sf.get_animation_loop(anim),
			"speed": sf.get_animation_speed(anim),
			"group": group,
			"frames": frames_out,
		}
		var ai := anim_names.find(anim)
		if ai % 200 == 0:
			print("… anim ", ai, "/", anim_names.size(), " uniques=", uid_list.size())

	print("Unique cells: %d / frames %d | verify ok=%d mismatch=%d empty=%d" % [
		uid_list.size(), total_frames, verify_ok, verify_mismatch, empty_frames
	])
	if verify_mismatch > 0:
		push_error("Pixel verify FAILED for %d uniques" % verify_mismatch)

	# Pack uniques into atlases.
	var atlas_images: Array[Image] = []
	var atlas_meta: Array = [] ## per atlas list of {uid,x,y,w,h,ox,oy}
	var current := Image.create(ATLAS_MAX_W, 4, false, Image.FORMAT_RGBA8)
	current.fill(Color(0, 0, 0, 0))
	var shelf_x := 0
	var shelf_y := 0
	var shelf_h := 0
	var need_h := 4
	var cur_entries: Array = []
	var uid_to_place: Dictionary = {} ## uid -> {atlas,x,y,w,h,ox,oy}

	for uid in uid_list:
		var u: Dictionary = uniques[uid]
		var img: Image = u["crop"]
		var w: int = img.get_width()
		var h: int = img.get_height()
		if shelf_x + w > ATLAS_MAX_W:
			shelf_y += shelf_h
			shelf_x = 0
			shelf_h = 0
		if shelf_y + h > ATLAS_MAX_H:
			_finalize_atlas(current, cur_entries, atlas_images, atlas_meta, need_h)
			current = Image.create(ATLAS_MAX_W, 256, false, Image.FORMAT_RGBA8)
			current.fill(Color(0, 0, 0, 0))
			cur_entries = []
			shelf_x = 0
			shelf_y = 0
			shelf_h = 0
			need_h = 4
		if shelf_y + h > current.get_height():
			var new_h := maxi(current.get_height() * 2, shelf_y + h + 4)
			new_h = int(ceil(float(new_h) / 4.0) * 4.0)
			new_h = mini(new_h, ATLAS_MAX_H)
			var grown := Image.create(ATLAS_MAX_W, new_h, false, Image.FORMAT_RGBA8)
			grown.fill(Color(0, 0, 0, 0))
			grown.blit_rect(current, Rect2i(0, 0, ATLAS_MAX_W, current.get_height()), Vector2i.ZERO)
			current = grown
		current.blit_rect(img, Rect2i(0, 0, w, h), Vector2i(shelf_x, shelf_y))
		var place := {
			"uid": uid,
			"atlas": atlas_images.size(),
			"x": shelf_x,
			"y": shelf_y,
			"w": w,
			"h": h,
			"ox": u["ox"],
			"oy": u["oy"],
		}
		cur_entries.append(place)
		uid_to_place[uid] = place
		shelf_x += w + 1
		shelf_h = maxi(shelf_h, h + 1)
		need_h = shelf_y + shelf_h

	_finalize_atlas(current, cur_entries, atlas_images, atlas_meta, need_h)

	# Write atlases
	var atlas_disk := 0
	var atlas_rgba := 0
	for i in atlas_images.size():
		var path := lab.path_join("atlases").path_join("atlas_%03d.png" % i)
		atlas_images[i].save_png(path)
		atlas_disk += FileAccess.get_file_as_bytes(path).size()
		atlas_rgba += atlas_images[i].get_width() * atlas_images[i].get_height() * 4
		print("Wrote ", path, " ", atlas_images[i].get_width(), "x", atlas_images[i].get_height())

	# Catalog
	var catalog := {
		"cell": CELL,
		"atlas_count": atlas_images.size(),
		"unique_count": uid_list.size(),
		"frames": uid_to_place,
	}
	_write_json(lab.path_join("catalog.json"), catalog)

	# Groups
	var groups := {"idle": {}, "walk": {}, "spot": {}, "walk_tr": {}}
	for anim in anims.keys():
		var a: Dictionary = anims[anim]
		var g: String = a["group"]
		var frames_ref: Array = []
		for fr in a["frames"]:
			var uid: String = fr["uid"]
			var pl: Dictionary = uid_to_place[uid]
			frames_ref.append({
				"atlas": pl["atlas"],
				"x": pl["x"],
				"y": pl["y"],
				"w": pl["w"],
				"h": pl["h"],
				"ox": pl["ox"],
				"oy": pl["oy"],
				"duration": fr["duration"],
			})
		groups[g][anim] = {
			"loop": a["loop"],
			"speed": a["speed"],
			"frames": frames_ref,
		}

	for g in groups.keys():
		_write_json(lab.path_join("groups").path_join("%s.json" % g), {
			"group": g,
			"animations": groups[g],
			"animation_count": groups[g].size(),
		})
		print("Group ", g, ": ", groups[g].size(), " anims")

	# Manifest of required atlases per group
	var group_atlases := {}
	for g in groups.keys():
		var set := {}
		for anim in groups[g].keys():
			for fr in groups[g][anim]["frames"]:
				set[int(fr["atlas"])] = true
		var lst: Array = set.keys()
		lst.sort()
		group_atlases[g] = lst
	_write_json(lab.path_join("group_atlases.json"), group_atlases)

	stats = {
		"animation_count": anim_names.size(),
		"total_frames": total_frames,
		"unique_cells": uid_list.size(),
		"empty_frames": empty_frames,
		"verify_checked": verify_checked,
		"verify_ok": verify_ok,
		"verify_mismatch": verify_mismatch,
		"atlas_count": atlas_images.size(),
		"atlas_disk_bytes": atlas_disk,
		"atlas_rgba8_bytes": atlas_rgba,
		"group_anim_counts": {
			"idle": groups["idle"].size(),
			"walk": groups["walk"].size(),
			"spot": groups["spot"].size(),
			"walk_tr": groups["walk_tr"].size(),
		},
		"group_atlases": group_atlases,
		"bake_ms": Time.get_ticks_msec() - t0,
	}
	_write_json(lab.path_join("bake_stats.json"), stats)
	print("BAKE DONE in %d ms | atlases=%d disk=%.1fMB rgba=%.1fMB verify_mismatch=%d" % [
		stats["bake_ms"], atlas_images.size(),
		atlas_disk / (1024.0 * 1024.0), atlas_rgba / (1024.0 * 1024.0), verify_mismatch
	])
	quit(0 if verify_mismatch == 0 else 2)


func _finalize_atlas(
	current: Image, cur_entries: Array, atlas_images: Array[Image], atlas_meta: Array, need_h: int
) -> void:
	var h := maxi(4, int(ceil(float(need_h) / 4.0) * 4.0))
	h = mini(h, current.get_height())
	var cropped := current.get_region(Rect2i(0, 0, ATLAS_MAX_W, h))
	# Update atlas index in entries
	var idx := atlas_images.size()
	for e in cur_entries:
		e["atlas"] = idx
	atlas_images.append(cropped)
	atlas_meta.append(cur_entries)


func _source_image(res_path: String, cache: Dictionary) -> Image:
	if res_path.is_empty():
		return null
	if cache.has(res_path):
		return cache[res_path]
	var abs_path := ProjectSettings.globalize_path(res_path)
	var img := Image.load_from_file(abs_path)
	if img == null:
		return null
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	cache[res_path] = img
	return img


func _images_equal(a: Image, b: Image) -> bool:
	if a.get_width() != b.get_width() or a.get_height() != b.get_height():
		return false
	if a.get_format() != Image.FORMAT_RGBA8:
		a.convert(Image.FORMAT_RGBA8)
	if b.get_format() != Image.FORMAT_RGBA8:
		b.convert(Image.FORMAT_RGBA8)
	return a.get_data() == b.get_data()


func _group_for(anim: String) -> String:
	if anim.begins_with("sword_idle_"):
		return "idle"
	if "_tr_" in anim:
		return "walk_tr"
	if anim.begins_with("sword_walk_"):
		return "walk"
	# spot: sword_left_to_top_South etc.
	return "spot"


func _hash_bytes(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()


func _write_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
