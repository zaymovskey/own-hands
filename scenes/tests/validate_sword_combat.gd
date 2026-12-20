extends SceneTree

func _initialize() -> void:
	var err := OK
	var frames: SpriteFrames = load("res://assets/characters/hero/sword_combat.tres")
	if frames == null:
		push_error("Failed to load sword_combat.tres")
		quit(1)
		return
	var names := frames.get_animation_names()
	print("ANIM_COUNT ", names.size())
	var required := PackedStringArray([
		"sword_idle_top_South",
		"sword_idle_left_East",
		"sword_idle_right_West",
		"sword_walk_forward_top_South",
		"sword_walk_forward_left_left_Northeast",
		"sword_left_to_top_South",
		"sword_top_to_right_North",
		"sword_walk_forward_tr_left_to_top_p01_South",
		"sword_walk_back_tr_right_to_left_p00_West",
	])
	for n in required:
		if not frames.has_animation(n):
			push_error("Missing animation: %s" % n)
			err = FAILED
		else:
			print("OK ", n, " frames=", frames.get_frame_count(n), " speed=", frames.get_animation_speed(n))

	var packed: PackedScene = load("res://scenes/tests/sword_combat_prototype.tscn")
	if packed == null:
		push_error("Failed to load sword_combat_prototype.tscn")
		quit(1)
		return
	var scene := packed.instantiate()
	root.add_child(scene)
	print("SCENE_OK")
	await create_timer(0.25).timeout
	print("VALIDATE_EXIT ", err)
	quit(0 if err == OK else 2)
