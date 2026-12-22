extends SceneTree
## Loads every GDScript (or the res:// paths given after --) so parse and type errors surface
## headless. Runs in the scratch copy only. Prints "BAD res://x.gd" for scripts that do not compile.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var paths: Array[String] = []
	for a: String in OS.get_cmdline_user_args():
		if a.ends_with(".gd"):
			paths.append(a)
	if paths.is_empty():
		_collect("res://", paths)
	var bad: int = 0
	for p: String in paths:
		var s: Variant = load(p)
		if not (s is GDScript) or not (s as GDScript).can_instantiate():
			print("BAD ", p)
			bad += 1
	print("godot_check: %d scripts, %d bad" % [paths.size(), bad])
	quit(1 if bad > 0 else 0)


func _collect(dir: String, out: Array[String]) -> void:
	for d: String in DirAccess.get_directories_at(dir):
		if d.begins_with(".") or d == "addons":
			continue
		_collect(dir.path_join(d), out)
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") and f != "_verify_check.gd":
			out.append(dir.path_join(f))
