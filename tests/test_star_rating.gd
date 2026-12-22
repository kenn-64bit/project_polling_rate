extends SceneTree
## Headless unit test of the 3-star performance rating (StarRating, pure): the exact
## thresholds, the goal checklist the result card shows, and the guarantee that a loss
## or a draw never earns a star.
##
## Run: godot --headless --path . -s res://tests/test_star_rating.gd

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	# [won, hp, backfires, variety, reactions, parries] -> stars
	var cases: Array = [
		[false, 90.0, 0, 5, 3, 2, 0, "a loss earns nothing, however well played"],
		[true, 5.0, 3, 1, 0, 0, 1, "a scrappy win is 1 star"],
		[true, 39.0, 0, 2, 0, 0, 1, "39 HP and only 2 spells: still 1 star"],
		[true, 40.0, 5, 1, 0, 0, 2, "40 HP is solid: 2 stars"],
		[true, 10.0, 0, 3, 0, 0, 2, "clean play with 3 spells is solid even at 10 HP"],
		[true, 10.0, 1, 3, 0, 0, 1, "one backfire spoils the clean-play route"],
		[true, 59.0, 0, 5, 3, 2, 2, "59 HP: no mastery however flashy"],
		[true, 60.0, 0, 2, 0, 0, 2, "60 HP clean but no flair: 2 stars"],
		[true, 60.0, 0, 4, 0, 0, 3, "60 HP, clean, 4 spells: 3 stars"],
		[true, 75.0, 0, 2, 2, 0, 3, "60+ HP, clean, 2 reactions: 3 stars"],
		[true, 100.0, 0, 1, 0, 1, 3, "60+ HP, clean, a perfect parry: 3 stars"],
		[true, 100.0, 1, 5, 5, 5, 2, "a backfire caps it at 2 stars"],
	]
	for c: Array in cases:
		var stats: Dictionary = {"backfires": c[2], "variety": c[3], "reactions": c[4], "perfect_parries": c[5]}
		var r: Dictionary = StarRating.rate(c[0], c[1], stats)
		_check(int(r["stars"]) == int(c[6]), "%s (got %d, want %d)" % [c[7], r["stars"], c[6]])
		var goals: Array = r["goals"]
		_check(goals.size() == 3, "always three goals")
		# The stars never exceed the number of goals met, and goals unlock in order.
		var met: int = 0
		for g: Dictionary in goals:
			met += 1 if bool(g["met"]) else 0
			_check(String(g["text"]).length() > 4, "goal text is readable")
		_check(met == int(r["stars"]), "the goal checklist matches the stars (%d met, %d stars)" % [met, r["stars"]])
	_check(int(StarRating.rate(true, 100.0, {})["stars"]) == 2, "missing stats count as zero: a full-HP win is 2 stars, never 3")
	_check(int(StarRating.rate(true, 10.0, {})["stars"]) == 1, "missing stats: a scrappy win is 1 star")
	var draw: Dictionary = StarRating.rate(false, 100.0, {"variety": 5})
	_check(int(draw["stars"]) == 0 and not bool(draw["goals"][0]["met"]), "a draw or loss reports every goal unmet")
	print("[test_star_rating] %d checks, %d failed -> %s" % [_checks, _failures, "PASS" if _failures == 0 else "FAIL"])
	quit(0 if _failures == 0 else 1)


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAILED: " + what)
