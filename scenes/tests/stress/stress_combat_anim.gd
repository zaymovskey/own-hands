class_name StressCombatAnim
extends RefCounted
## Shared combat animation naming + phase table (same contract as sword_combat_player.gd).
## Loaded once; agents reuse this object — no per-agent manifest parse.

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

const STANCES: Array[String] = ["left", "top", "right"]

var phase_table: Dictionary = {} ## "dir|from|to" -> Array[Dictionary]


static func direction_from_vector(direction: Vector2, fallback: Direction) -> Direction:
	if direction == Vector2.ZERO:
		return fallback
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


func load_manifest(path: String) -> void:
	phase_table.clear()
	if not FileAccess.file_exists(path):
		push_warning("StressCombatAnim: missing manifest %s" % path)
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		return
	for entry in data.get("transitions", []):
		var key := "%s|%s|%s" % [entry["direction"], entry["from_stance"], entry["to_stance"]]
		if not phase_table.has(key):
			phase_table[key] = []
		phase_table[key].append(entry)
	for key in phase_table.keys():
		phase_table[key].sort_custom(
			func(a, b): return int(a["phase_index"]) < int(b["phase_index"])
		)


func relative_move_name(movement: Direction, facing: Direction) -> String:
	var relative: int = int(movement) - int(facing)
	if relative < 0:
		relative += 8
	return REL_MOVE_NAMES[relative]


func idle_name(stance: String, facing: Direction) -> String:
	return "sword_idle_%s_%s" % [stance, DIRECTION_NAMES[facing]]


func walk_name(move_dir: String, stance: String, facing: Direction) -> String:
	return "sword_walk_%s_%s_%s" % [move_dir, stance, DIRECTION_NAMES[facing]]


func spot_name(from_st: String, to_st: String, facing: Direction) -> String:
	return "sword_%s_to_%s_%s" % [from_st, to_st, DIRECTION_NAMES[facing]]


func walk_tr_name(
	move_dir: String, from_st: String, to_st: String, phase: int, facing: Direction
) -> String:
	return "sword_walk_%s_tr_%s_to_%s_p%02d_%s" % [
		move_dir, from_st, to_st, phase, DIRECTION_NAMES[facing]
	]


func pick_phase_index(move_dir: String, from_st: String, to_st: String, walk_norm: float) -> int:
	var key := "%s|%s|%s" % [move_dir, from_st, to_st]
	var rows: Array = phase_table.get(key, [])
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


func phase_end_norm(move_dir: String, from_st: String, to_st: String, phase: int) -> float:
	var key := "%s|%s|%s" % [move_dir, from_st, to_st]
	for row in phase_table.get(key, []):
		if int(row["phase_index"]) == phase:
			return float(row.get("phase_end_norm", 0.0))
	return 0.0
