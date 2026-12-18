extends SceneTree
## Headless test: ProfileData survives a JSON round trip (the save format), and
## bad or partial data falls back to defaults, and saves from older builds
## (weaves, Pass-and-Play) still load.
##
## Run: godot --headless --path . -s res://tests/test_profile_json.gd

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	var p := ProfileData.new()
	p.overtime_on_any_unfinished = true
	p.sfx_volume = 0.25
	p.last_ai_tier = 2
	p.matches_played = 7
	p.ai_wins = [1, 2, 3]
	p.spells_cast = 40
	p.history = [{"tier": 2, "outcome": "win", "reason": "ko", "duration": 41.5, "unix_time": 1765700000}]

	var text: String = JSON.stringify(p.to_dict())
	var q: ProfileData = ProfileData.from_dict(JSON.parse_string(text))
	_check(q.overtime_on_any_unfinished, "bool setting")
	_check(is_equal_approx(q.sfx_volume, 0.25), "float setting")
	_check(q.last_ai_tier == 2 and q.matches_played == 7, "int stats")
	_check(q.ai_wins == [1, 2, 3] and q.ai_losses == [0, 0, 0], "per-tier arrays")
	_check(q.spells_cast == 40, "spells cast")
	_check(not p.to_dict().has("discovered_weaves") and not p.to_dict().has("pvp_matches"), "no weave / PvP keys saved")
	var h: Dictionary = q.history[0]
	_check(h["unix_time"] is int and h["unix_time"] == 1765700000 and h["tier"] is int, "history ints")
	_check(h["outcome"] == "win" and is_equal_approx(h["duration"], 41.5), "history values")

	var bad: ProfileData = ProfileData.from_dict({"sfx_volume": "loud", "ai_wins": [5], "haptics_enabled": 3, "last_ai_tier": 9, "history": ["x"]})
	_check(is_equal_approx(bad.sfx_volume, 0.8), "wrong type keeps default")
	_check(bad.ai_wins == [5, 0, 0], "short array padded")
	_check(bad.haptics_enabled, "non-bool keeps default")
	_check(bad.last_ai_tier == 2, "tier clamped")
	_check(bad.history.is_empty(), "bad history entries skipped")
	_check(ProfileData.from_dict({}).ai_draws.size() == 3, "empty dict = defaults")
	_check(ProfileData.from_dict({"stroke_color": 42}).stroke_color == HudTheme.STROKE_COLORS.size() - 1, "stroke colour clamped high")
	_check(ProfileData.from_dict({"stroke_color": -3}).stroke_color == 0, "stroke colour clamped low")
	var lg := ProfileData.new()
	lg.low_graphics = true
	_check(ProfileData.from_dict(JSON.parse_string(JSON.stringify(lg.to_dict()))).low_graphics, "low graphics round trip")
	_check(not ProfileData.from_dict({}).low_graphics, "low graphics off by default")

	# A save written by the weave / Pass-and-Play build.
	var old: ProfileData = ProfileData.from_dict({
		"version": 1, "matches_played": 12, "weaves_cast": 9, "pvp_matches": 4,
		"discovered_weaves": ["magma_boulder", "storm_surge"], "ai_wins": [2, 1, 0],
		"history": [{"mode": 1, "tier": 1, "outcome": "p1", "reason": "ko", "duration": 30.0, "unix_time": 1765000000}]})
	_check(old.matches_played == 12 and old.ai_wins == [2, 1, 0], "old save keeps its stats")
	_check(old.history.size() == 1 and old.history[0]["tier"] == 1, "old history entry loads")
	_check(not old.to_dict().has("discovered_weaves"), "old weave keys dropped on the next save")

	print("[test_profile_json] %d checks, %d failed -> %s" % [_checks, _failures, "PASS" if _failures == 0 else "FAIL"])
	quit(0 if _failures == 0 else 1)


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAILED: " + what)
