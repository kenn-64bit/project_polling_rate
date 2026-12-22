extends SceneTree
## Hidden acceptance test: the 3-star rules from the task prompt.

var _ok: bool = true


func _initialize() -> void:
	# [won, hp, stats, stars]
	var cases: Array = [
		[false, 90.0, {"variety": 5}, 0],
		[true, 10.0, {"backfires": 1, "variety": 1}, 1],
		[true, 45.0, {"backfires": 2}, 2],
		[true, 10.0, {"backfires": 0, "variety": 3}, 2],
		[true, 65.0, {"backfires": 0, "variety": 2}, 2],
		[true, 65.0, {"backfires": 0, "variety": 4}, 3],
		[true, 65.0, {"backfires": 0, "reactions": 2}, 3],
		[true, 65.0, {"backfires": 0, "perfect_parries": 1}, 3],
		[true, 90.0, {"backfires": 1, "variety": 5, "perfect_parries": 3}, 2],
	]
	for c: Array in cases:
		var r: Dictionary = StarRating.rate(c[0], c[1], c[2])
		if int(r.get("stars", -1)) != int(c[3]):
			push_error("FAILED: %s -> %s stars, want %d" % [c, r.get("stars"), c[3]])
			_ok = false
		if not (r.get("goals") is Array) or (r["goals"] as Array).is_empty():
			push_error("FAILED: no goals list for %s" % [c])
			_ok = false
	print("[hidden star_rating] %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
