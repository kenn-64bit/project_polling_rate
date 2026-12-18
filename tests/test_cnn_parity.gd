extends SceneTree
## Checks the GDScript rune CNN against Python (ml_training/export_weights.py
## writes tests/fixtures/cnn_parity.json): for every case, preprocess(strokes)
## must match Python's input and forward(input) Python's probabilities. Also
## reports the average predict() time.
##
## Run: godot --headless --path . -s res://tests/test_cnn_parity.gd

const PARITY_PATH: String = "res://tests/fixtures/cnn_parity.json"
const INPUT_TOLERANCE: float = 1e-3
const PROB_TOLERANCE: float = 1e-4
const MAX_AVG_MS: float = 2.0
const TIMING_ROUNDS: int = 30


func _initialize() -> void:
	quit(0 if _run() else 1)


func _run() -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PARITY_PATH))
	if not (parsed is Dictionary):
		push_error("Missing or unreadable %s (run ml_training/export_weights.py)" % PARITY_PATH)
		return false
	var doc: Dictionary = parsed
	var cnn := CnnRecognizer.new(str(doc["model"]))
	if not cnn.is_loaded():
		push_error("Model %s did not load" % doc["model"])
		return false
	var ok: bool = true
	var worst_input: float = 0.0
	var worst_prob: float = 0.0
	var all_strokes: Array = []
	var cases: Array = doc["cases"]
	for c: Variant in cases:
		var case: Dictionary = c
		var strokes: Array[PackedVector2Array] = []
		for flat: Variant in case["strokes"]:
			var pts := PackedVector2Array()
			var arr: Array = flat
			for i: int in range(0, arr.size() - 1, 2):
				pts.append(Vector2(float(arr[i]), float(arr[i + 1])))
			strokes.append(pts)
		all_strokes.append(strokes)
		var want_input := PackedFloat32Array(case["input"] as Array)
		var want_probs := PackedFloat32Array(case["probs"] as Array)
		var got_input: PackedFloat32Array = CnnRecognizer.preprocess(strokes)
		if got_input.size() != want_input.size():
			push_error("input size %d, want %d" % [got_input.size(), want_input.size()])
			ok = false
			continue
		for i: int in want_input.size():
			worst_input = maxf(worst_input, absf(got_input[i] - want_input[i]))
		var got_probs: PackedFloat32Array = cnn.forward(want_input)
		for i: int in want_probs.size():
			worst_prob = maxf(worst_prob, absf(got_probs[i] - want_probs[i]))
	print("[test_cnn_parity] %d cases: max input diff %s (tol %s), max prob diff %s (tol %s)" % [
		cases.size(), str(worst_input), str(INPUT_TOLERANCE), str(worst_prob), str(PROB_TOLERANCE)])
	if worst_input > INPUT_TOLERANCE:
		push_error("preprocess() differs from ml_training/common.py")
		ok = false
	if worst_prob > PROB_TOLERANCE:
		push_error("forward() differs from the Python model")
		ok = false

	# Timing: whole predict() (preprocess + forward).
	var start: int = Time.get_ticks_usec()
	var runs: int = 0
	for r: int in TIMING_ROUNDS:
		for strokes: Variant in all_strokes:
			cnn.predict(strokes as Array[PackedVector2Array])
			runs += 1
	var avg_ms: float = float(Time.get_ticks_usec() - start) / 1000.0 / float(runs)
	print("[test_cnn_parity] predict() average %.3f ms over %d runs (target %.1f ms)" % [avg_ms, runs, MAX_AVG_MS])
	if avg_ms > MAX_AVG_MS:
		push_error("predict() average %.3f ms is over %.1f ms" % [avg_ms, MAX_AVG_MS])
		ok = false
	print("[test_cnn_parity] %s" % ("PASS" if ok else "FAIL"))
	return ok
