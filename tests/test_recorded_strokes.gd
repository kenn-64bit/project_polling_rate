extends SceneTree
## The recognizer's quality gate on REAL finger strokes: the held-out test
## split that ml_training/export_weights.py copies to
## tests/fixtures/gesture_samples (never seen in training), plus any new
## samples recorded on this machine (user://gesture_samples).
##
## Correct = the labeled rune is cast, or a "noise" sample is rejected. Also
## reports clean vs fast strokes (draw time under the per-rune median) and
## timing.
##
## Run: godot --headless --path . -s res://tests/test_recorded_strokes.gd
## Exit code: 0 = pass (or no samples), 1 = under the targets.

const MIN_ACCURACY: float = 0.95
## Wrong spell cast (a rune read as another rune, or noise cast as a rune).
const MAX_WRONG_CASTS: float = 0.02
const MAX_AVG_MS: float = 2.0


func _initialize() -> void:
	quit(0 if _run() else 1)


func _run() -> bool:
	var samples: Array[Dictionary] = StrokeRecorder.load_all(StrokeRecorder.FIXTURE_DIR)
	samples.append_array(StrokeRecorder.load_all(StrokeRecorder.USER_DIR))
	if samples.is_empty():
		print("[test_recorded_strokes] no samples yet. Record some in the Grimoire (debug build: Record samples + pin a card), see ml_training/README.md. SKIPPED")
		return true

	var recognizer := RuneRecognizer.new()
	var times_by_label: Dictionary = {}
	for sample: Dictionary in samples:
		var label: StringName = sample["rune"]
		if not times_by_label.has(label):
			times_by_label[label] = []
		(times_by_label[label] as Array).append(float(sample.get("draw_ms", 0.0)))
	var medians: Dictionary = {}
	for label: Variant in times_by_label:
		var times: Array = times_by_label[label]
		times.sort()
		medians[label] = times[times.size() / 2]

	var per_label: Dictionary = {}
	var totals: Dictionary = {"all": [0, 0], "clean": [0, 0], "fast": [0, 0]} # [correct, n]
	var wrong: int = 0
	var total_ms: float = 0.0
	for sample: Dictionary in samples:
		var label: StringName = sample["rune"]
		var strokes: Array[PackedVector2Array] = sample["strokes"]
		var result: RuneRecognizer.Result = recognizer.recognize(strokes)
		total_ms += result.time_ms
		var ok: bool = (not result.is_match()) if label == RuneRecognizer.NOISE else result.rune == label
		if result.is_match() and result.rune != label:
			wrong += 1
			print("  WRONG CAST %s -> %s (%.2f)  %s" % [label, result.rune, result.score, String(sample["path"]).get_file()])
		if not per_label.has(label):
			per_label[label] = {"n": 0, "correct": 0, "misses": {}}
		var stats: Dictionary = per_label[label]
		stats["n"] = int(stats["n"]) + 1
		if ok:
			stats["correct"] = int(stats["correct"]) + 1
		else:
			var key: String = "%s(%.2f)" % [result.best_guess, result.score]
			var misses: Dictionary = stats["misses"]
			misses[key] = int(misses.get(key, 0)) + 1
		var speed: String = "fast" if float(sample.get("draw_ms", 0.0)) < float(medians[label]) else "clean"
		for bucket: String in ["all", speed]:
			var t: Array = totals[bucket]
			t[0] = int(t[0]) + (1 if ok else 0)
			t[1] = int(t[1]) + 1

	print("[test_recorded_strokes] %d real samples" % samples.size())
	for label: Variant in per_label:
		var stats: Dictionary = per_label[label]
		print("  %-10s %3d/%-3d  misses: %s" % [label, int(stats["correct"]), int(stats["n"]),
			str(stats["misses"]) if not (stats["misses"] as Dictionary).is_empty() else "-"])
	var acc: float = _rate(totals["all"])
	var wrong_rate: float = float(wrong) / float(samples.size())
	var avg_ms: float = total_ms / float(samples.size())
	print("[test_recorded_strokes] correct %.1f%%  (clean %.1f%%, fast %.1f%%)  wrong casts %.1f%%  avg %.3f ms" % [
		acc * 100.0, _rate(totals["clean"]) * 100.0, _rate(totals["fast"]) * 100.0, wrong_rate * 100.0, avg_ms])
	var passed: bool = true
	if acc < MIN_ACCURACY:
		push_error("Recorded-stroke accuracy %.1f%% is under %.0f%%" % [acc * 100.0, MIN_ACCURACY * 100.0])
		passed = false
	if wrong_rate > MAX_WRONG_CASTS:
		push_error("Wrong casts %.1f%% are over %.0f%%" % [wrong_rate * 100.0, MAX_WRONG_CASTS * 100.0])
		passed = false
	if avg_ms > MAX_AVG_MS:
		push_error("Average recognition %.3f ms is over %.1f ms" % [avg_ms, MAX_AVG_MS])
		passed = false
	print("[test_recorded_strokes] %s" % ("PASS" if passed else "FAIL"))
	return passed


func _rate(pair: Array) -> float:
	return float(pair[0]) / maxf(float(pair[1]), 1.0)
