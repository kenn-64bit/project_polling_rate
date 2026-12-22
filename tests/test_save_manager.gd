extends SceneTree
## Headless test for SaveManager hardening:
## * It never loads Godot resources from user:// (a crafted profile.tres could
##   run embedded script code), so the legacy .tres migration must stay gone.
## * write_atomic replaces the target only after a complete write; a failed
##   write leaves the old file untouched and no temp file behind.
## Works in user://test_tmp_save/ and removes it afterwards.
##
## Run: godot --headless --path . -s res://tests/test_save_manager.gd

const DIR: String = "user://test_tmp_save"

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var save_manager: Node = root.get_node("SaveManager")

	var source: String = FileAccess.get_file_as_string("res://autoload/SaveManager.gd")
	_check(not source.is_empty(), "SaveManager source readable")
	_check(not source.contains("ResourceLoader."), "SaveManager never calls ResourceLoader")
	_check(not source.contains('"user://profile.tres"') and not source.contains("_migrate_legacy"), "no legacy profile.tres migration")

	# set_setting: validated, saved and announced; the profile is restored afterwards.
	var saved: Dictionary = (save_manager.get("profile") as ProfileData).to_dict()
	var seen: Array[String] = []
	var on_changed: Callable = func(key: String) -> void: seen.append(key)
	root.get_node("EventBus").connect("settings_changed", on_changed)
	_check(
		bool(save_manager.call("set_setting", "sfx_level", 3)) and (save_manager.get("profile") as ProfileData).sfx_level == 3, "set_setting changes a level"
	)
	_check(
		bool(save_manager.call("set_setting", "music_level", 99)) and (save_manager.get("profile") as ProfileData).music_level == 3,
		"set_setting clamps a level"
	)
	_check(not bool(save_manager.call("set_setting", "no_such_key", 1)), "unknown key refused")
	_check(not bool(save_manager.call("set_setting", "sfx_level", "loud")), "wrong type refused")
	_check(not bool(save_manager.call("set_setting", "arena_map", "moon")), "unknown arena map refused")
	_check(
		bool(save_manager.call("set_setting", "arena_map", "town")) and (save_manager.get("profile") as ProfileData).arena_map == "town",
		"arena map saved in the profile"
	)
	_check(seen == ["sfx_level", "music_level", "arena_map"], "settings_changed announced each accepted change (%s)" % [seen])
	root.get_node("EventBus").disconnect("settings_changed", on_changed)
	save_manager.set("profile", ProfileData.from_dict(saved))
	save_manager.call("save")

	DirAccess.make_dir_recursive_absolute(DIR)
	var target: String = DIR + "/profile.json"
	var temp: String = DIR + "/profile.json.tmp"

	var ok_err: int = save_manager.call("write_atomic", target, temp, '{"a": 1}')
	_check(ok_err == OK, "write_atomic succeeds (error %d)" % ok_err)
	_check(FileAccess.get_file_as_string(target) == '{"a": 1}', "target holds the new content")
	_check(not FileAccess.file_exists(temp), "temp file renamed away")

	# Unicode: the length check counts bytes, not characters.
	var text: String = '{"name": "Zauberin é✓"}'
	ok_err = save_manager.call("write_atomic", target, temp, text)
	_check(ok_err == OK and FileAccess.get_file_as_string(target) == text, "non-ASCII content written whole")

	# The temp file cannot be created: the old profile must survive untouched.
	var bad_temp: String = DIR + "/missing_folder/profile.json.tmp"
	var bad_err: int = save_manager.call("write_atomic", target, bad_temp, "{}")
	_check(bad_err != OK, "write into a missing folder reports an error")
	_check(FileAccess.get_file_as_string(target) == text, "failed write leaves the old file untouched")
	_check(not FileAccess.file_exists(bad_temp), "no temp file left behind")

	DirAccess.remove_absolute(target)
	DirAccess.remove_absolute(temp)
	DirAccess.remove_absolute(DIR)
	print("[test_save_manager] %d checks, %d failed -> %s" % [_checks, _failures, "PASS" if _failures == 0 else "FAIL"])
	quit(0 if _failures == 0 else 1)


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAILED: " + what)
