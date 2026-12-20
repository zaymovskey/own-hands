class_name FeasibilityAnimLibrary
extends RefCounted
## Independently loadable animation groups (idle/walk/spot/walk_tr). No mega SpriteFrames.
## Frame textures resolve through the cache with an explicit gear-set id.

var lab_abs: String = ""
var cache ## FeasibilityTextureCache
var groups: Dictionary = {} ## name -> {animations:{}, atlas_ids:[]}
var loaded_groups: Dictionary = {} ## "group:set" -> true


func setup(p_lab: String, p_cache) -> void:
	lab_abs = p_lab
	cache = p_cache
	var ga_path := lab_abs.path_join("group_atlases.json")
	var ga: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ga_path))
	for g in ["idle", "walk", "spot", "walk_tr"]:
		var path := lab_abs.path_join("groups").path_join("%s.json" % g)
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		groups[g] = {
			"animations": data.get("animations", {}),
			"atlas_ids": ga.get(g, []),
		}


func group_key(group: String, set_id: int) -> String:
	return "%s:%d" % [group, set_id]


func ensure_group(group: String, set_id: int = 0, do_prefetch: bool = true) -> void:
	var gk := group_key(group, set_id)
	if loaded_groups.has(gk):
		if do_prefetch:
			cache.prefetch(groups[group]["atlas_ids"], set_id)
		return
	var t0 := Time.get_ticks_msec()
	if do_prefetch:
		cache.pin(groups[group]["atlas_ids"], set_id, true)
		print("Loaded group %s set=%d atlases=%s in %d ms" % [
			group, set_id, str(groups[group]["atlas_ids"]), Time.get_ticks_msec() - t0
		])
	else:
		print("Opened group %s set=%d (on-demand atlases, no pin)" % [group, set_id])
	loaded_groups[gk] = true


func unload_group(group: String, set_id: int = 0) -> void:
	loaded_groups.erase(group_key(group, set_id))


func has_animation(anim: String) -> bool:
	for g in groups.keys():
		if groups[g]["animations"].has(anim):
			return true
	return false


func group_for_anim(anim: String) -> String:
	for g in groups.keys():
		if groups[g]["animations"].has(anim):
			return g
	return ""


func get_anim(anim: String) -> Dictionary:
	var g := group_for_anim(anim)
	if g.is_empty():
		return {}
	return groups[g]["animations"][anim]


func make_frame_texture(frame: Dictionary, set_id: int = 0) -> Texture2D:
	var atlas_id := int(frame["atlas"])
	var atlas_tex: Texture2D = cache.request(atlas_id, set_id, true)
	if atlas_tex == null:
		return null
	var at := AtlasTexture.new()
	at.atlas = atlas_tex
	at.region = Rect2(frame["x"], frame["y"], frame["w"], frame["h"])
	return at
