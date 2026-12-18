class_name StrokeRecorder
extends RefCounted
## Saves and loads labeled rune glyphs as JSON: the training data for the rune
## CNN (ml_training/) and the held-out test set (tests/fixtures). Debug builds
## only: glyphs are recorded while GameState.recording_label is set (the
## Grimoire's Record toggle, or the duel's debug overlay). Labels are rune ids
## plus NOISE (scribbles, lines, partial strokes: things that must not cast).
##
## File: <root>/<rune>/<unix_ms>_<n>.json
## { "rune": "fire", "strokes": [[x0, y0, x1, y1, ...], ...], "pad_size": [w, h],
##   "draw_ms": 412.0, "created": "2026-12-13T04:10:00" }
## Files from earlier builds hold one stroke as "points": [x0, y0, ...]; they
## still load, as a one-stroke glyph.

const USER_DIR: String = "user://gesture_samples"
const FIXTURE_DIR: String = "res://tests/fixtures/gesture_samples"
## Label for glyphs that are not a rune.
const NOISE: StringName = &"noise"

static var _counter: int = 0
## Path of the last saved sample ("" if none), so it can be discarded.
static var last_saved_path: String = ""


## Saves one labeled glyph. Returns the file path, or "" on failure.
static func save(rune: StringName, strokes: Array[PackedVector2Array], pad_size: Vector2, draw_ms: float, root: String = USER_DIR) -> String:
	var dir_path: String = "%s/%s" % [root, rune]
	if DirAccess.make_dir_recursive_absolute(dir_path) != OK:
		push_error("StrokeRecorder: cannot create %s" % dir_path)
		return ""
	var flat_strokes: Array = []
	for points: PackedVector2Array in strokes:
		var flat: Array[float] = []
		for p: Vector2 in points:
			flat.append(snappedf(p.x, 0.01))
			flat.append(snappedf(p.y, 0.01))
		flat_strokes.append(flat)
	var data: Dictionary = {
		"rune": String(rune),
		"strokes": flat_strokes,
		"pad_size": [pad_size.x, pad_size.y],
		"draw_ms": snappedf(draw_ms, 0.1),
		"created": Time.get_datetime_string_from_system(),
	}
	_counter += 1
	var path: String = "%s/%d_%d.json" % [dir_path, int(Time.get_unix_time_from_system() * 1000.0), _counter]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("StrokeRecorder: cannot write %s" % path)
		return ""
	file.store_string(JSON.stringify(data))
	last_saved_path = path
	return path


## Deletes the last saved sample (a bad drawing). Returns true if one was.
static func discard_last() -> bool:
	if last_saved_path == "" or not FileAccess.file_exists(last_saved_path):
		return false
	var ok: bool = DirAccess.remove_absolute(last_saved_path) == OK
	last_saved_path = ""
	return ok


## Loads every sample under root. Each entry: { "rune": StringName,
## "strokes": Array[PackedVector2Array], "path": String }.
static func load_all(root: String = USER_DIR) -> Array[Dictionary]:
	var samples: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(root):
		return samples
	for rune_dir: String in DirAccess.get_directories_at(root):
		var dir_path: String = "%s/%s" % [root, rune_dir]
		for file_name: String in DirAccess.get_files_at(dir_path):
			if not file_name.ends_with(".json"):
				continue
			var path: String = "%s/%s" % [dir_path, file_name]
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if not (parsed is Dictionary):
				push_warning("StrokeRecorder: skipping unreadable %s" % path)
				continue
			var data: Dictionary = parsed
			var flat_strokes: Array = []
			if data.get("strokes") is Array:
				flat_strokes = data["strokes"]
			elif data.get("points") is Array:
				flat_strokes = [data["points"]]
			var strokes: Array[PackedVector2Array] = []
			for flat: Variant in flat_strokes:
				if flat is Array:
					strokes.append(_unflatten(flat))
			samples.append({"rune": StringName(str(data.get("rune", rune_dir))), "strokes": strokes, "path": path,
				"draw_ms": float(data.get("draw_ms", 0.0))})
	return samples


static func _unflatten(flat: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i: int in range(0, flat.size() - 1, 2):
		points.append(Vector2(float(flat[i]), float(flat[i + 1])))
	return points


## Number of saved samples per rune under root.
static func count_by_rune(root: String = USER_DIR) -> Dictionary:
	var counts: Dictionary = {}
	if not DirAccess.dir_exists_absolute(root):
		return counts
	for rune_dir: String in DirAccess.get_directories_at(root):
		var n: int = 0
		for file_name: String in DirAccess.get_files_at("%s/%s" % [root, rune_dir]):
			if file_name.ends_with(".json"):
				n += 1
		counts[StringName(rune_dir)] = n
	return counts
