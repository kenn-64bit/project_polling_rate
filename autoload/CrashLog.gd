extends Node
## Flight recorder for phones without adb. Every run writes user://last_run.log:
## a device header, then one line per checkpoint (mark()), flushed at once so
## a native crash still leaves it on disk. On the next boot the old log moves
## to prev_run.log; if it never reached "clean_exit" or "paused" the previous
## run crashed, and Settings > Diagnostics shows it with a Copy button.

const LAST_PATH: String = "user://last_run.log"
const PREV_PATH: String = "user://prev_run.log"
const LOG_DIR: String = "user://logs"

var previous_run_crashed: bool = false
var _file: FileAccess
var _t0: int = 0
var _marked: Dictionary = {}
var _scene_id: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t0 = Time.get_ticks_msec()
	if FileAccess.file_exists(LAST_PATH):
		var old: String = FileAccess.get_file_as_string(LAST_PATH)
		previous_run_crashed = old != "" and not _ended_cleanly(old)
		DirAccess.rename_absolute(LAST_PATH, PREV_PATH)
	_file = FileAccess.open(LAST_PATH, FileAccess.WRITE)
	_write(device_info())
	mark("boot")
	# EventBus is a later autoload, but every autoload node already exists
	# (not yet in the tree) when this runs, so its signals can be connected now.
	_hook_events()


func _process(_delta: float) -> void:
	# One line per scene change: "home_screen_ready", "duel_screen_ready"...
	var scene: Node = get_tree().current_scene
	var id: int = scene.get_instance_id() if scene else 0
	if id != _scene_id:
		_scene_id = id
		if scene:
			mark(scene.scene_file_path.get_file().get_basename() + "_ready")


func _hook_events() -> void:
	EventBus.duel_countdown.connect(func(n: int) -> void: mark("countdown_%d" % n))
	EventBus.stroke_started.connect(func() -> void: mark_once("first_stroke"))
	EventBus.spell_cast.connect(func(_s: int, _sp: Resource, _p: float) -> void: mark_once("first_cast"))
	EventBus.match_ended.connect(func(_r: MatchTimer.Result) -> void: mark("match_ended"))


## Appends a checkpoint line (time since boot) and flushes it to disk.
func mark(stage: String) -> void:
	_write("%7.2fs %s" % [(Time.get_ticks_msec() - _t0) / 1000.0, stage])


## Like mark(), but writes the stage only the first time in this run.
func mark_once(stage: String) -> void:
	if _marked.has(stage):
		return
	_marked[stage] = true
	mark(stage)


func device_info() -> String:
	var mem: Dictionary = OS.get_memory_info()
	return "%s | %s %s | %s | GPU %s (%s) | RAM %d MB, free %d MB | v%s" % [
		Time.get_datetime_string_from_system(), OS.get_name(), OS.get_version(),
		OS.get_model_name(), RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_vendor(),
		int(mem.get("physical", -1)) / 1048576, int(mem.get("available", -1)) / 1048576,
		ProjectSettings.get_setting("application/config/version", "?"),
	] + " | " + Engine.get_architecture_name()


## The previous run's checkpoints, plus the tail of the crashed/current engine log.
func diagnostics(engine_lines: int = 25) -> String:
	var out: String = "== previous run%s ==\n" % (" (CRASHED)" if previous_run_crashed else "")
	out += FileAccess.get_file_as_string(PREV_PATH) if FileAccess.file_exists(PREV_PATH) else "(none)\n"
	out += "\n== this run ==\n" + FileAccess.get_file_as_string(LAST_PATH)
	for log_path: String in _recent_engine_logs():
		var lines: PackedStringArray = FileAccess.get_file_as_string(log_path).split("\n")
		var from: int = maxi(0, lines.size() - engine_lines)
		out += "\n== %s (tail) ==\n%s" % [log_path.get_file(), "\n".join(lines.slice(from))]
	return out


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_PREDELETE:
			mark("clean_exit")
		NOTIFICATION_APPLICATION_PAUSED:
			mark("paused")
		NOTIFICATION_APPLICATION_RESUMED:
			mark("resumed")


func _write(line: String) -> void:
	if _file == null:
		return
	_file.store_line(line)
	_file.flush()


static func _ended_cleanly(text: String) -> bool:
	var lines: PackedStringArray = text.strip_edges().split("\n")
	var last: String = lines[lines.size() - 1]
	return last.ends_with(" clean_exit") or last.ends_with(" paused")


## Returns the newest rotated previous godot*.log (if any) plus the current godot.log.
static func _recent_engine_logs() -> Array[String]:
	var out: Array[String] = []
	var dir: DirAccess = DirAccess.open(LOG_DIR)
	if dir:
		var rotated: Array[String] = []
		for f: String in dir.get_files():
			if f.begins_with("godot") and f.ends_with(".log") and f != "godot.log":
				rotated.append(f)
		rotated.sort()
		if not rotated.is_empty():
			out.append(LOG_DIR + "/" + rotated[rotated.size() - 1])
	if FileAccess.file_exists(LOG_DIR + "/godot.log"):
		out.append(LOG_DIR + "/godot.log")
	return out
