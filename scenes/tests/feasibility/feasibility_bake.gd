extends SceneTree
## Deprecated thin wrapper. Prefer Atlas Optimizer in own-hands-assets:
##   ..\..\..\..\own-hands-assets\tools\atlas_optimizer\run_atlas_optimizer.ps1
## This script shells out to that tool → build/feasibility_lab/

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var root := ProjectSettings.globalize_path("res://").rstrip("/").rstrip("\\")
	var assets_opt := root.path_join("..").path_join("own-hands-assets").path_join("tools").path_join("atlas_optimizer").path_join("run_atlas_optimizer.ps1")
	var out_dir := root.path_join("build").path_join("feasibility_lab")
	if not FileAccess.file_exists(assets_opt):
		push_error("Atlas Optimizer not found: %s" % assets_opt)
		quit(1)
		return
	var out: Array = []
	var code := OS.execute(
		"powershell",
		[
			"-NoProfile",
			"-ExecutionPolicy", "Bypass",
			"-File", assets_opt,
			"-GameProject", root,
			"-Tres", "res://assets/characters/hero/sword_combat.tres",
			"-Out", out_dir,
			"-Groups", "presets/sword_combat.json",
		],
		out,
		true
	)
	for line in out:
		print(line)
	quit(code)
