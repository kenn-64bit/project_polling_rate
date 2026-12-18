extends SceneTree
## Sanity floor for the CNN rune recognizer on synthetic one-stroke runes.
## (Real-finger quality is gated by test_recorded_strokes.gd; the CNN learned
## from the player's own strokes, so synthetic shapes are only a floor.)
##
## Hard checks:
## * a clean drawing of each rune (^, @ spiral, Z, infinity, O; slight tilt,
##   size and jitter) is cast as that rune;
## * non-runes (lines, scribbles, dots, loop chains, a line traced back and
##   forth) and the first bar of a Z are rejected;
## * degenerate input (one point, no strokes) is rejected without crashing;
## * average recognition time is under MAX_AVG_MS.
## Report only: accuracy and wrong casts on heavily distorted variants
## (tilt, stretch, sloppy corners, short / long spirals, ovals).
##
## Run: godot --headless --path . -s res://tests/test_rune_recognizer.gd

const CLEAN_SAMPLES: int = 20
const CLEAN_MIN_ACCURACY: float = 0.9
const DISTORTED_SAMPLES: int = 40
const MAX_AVG_MS: float = 2.0

var _rng := RandomNumberGenerator.new()
var _recognizer: RuneRecognizer
var _total_ms: float = 0.0
var _count: int = 0
var _failures: int = 0


func _initialize() -> void:
	_rng.seed = 1337
	quit(0 if _run() else 1)


func _run() -> bool:
	_recognizer = RuneRecognizer.new()
	_check("CNN model loaded", _recognizer.is_loaded(), CnnRecognizer.DEFAULT_MODEL_PATH)

	print("-- clean one-stroke runes (gated, >= %d%% each, no wrong casts)" % roundi(CLEAN_MIN_ACCURACY * 100.0))
	for rune: StringName in RuneTemplates.all_runes():
		var hits: int = 0
		var wrong: int = 0
		for i: int in CLEAN_SAMPLES:
			var r: RuneRecognizer.Result = _recognize(_stroke(_shape(rune, false), 0.08, 0.1, 1.0))
			hits += 1 if r.rune == rune else 0
			wrong += 1 if r.is_match() and r.rune != rune else 0
		_check("clean %s" % rune, float(hits) / CLEAN_SAMPLES >= CLEAN_MIN_ACCURACY and wrong == 0, "%d/%d, %d wrong" % [hits, CLEAN_SAMPLES, wrong])

	print("-- non-runes and edge cases (gated)")
	var scribble := PackedVector2Array()
	for i: int in 40:
		scribble.append(Vector2(_rng.randf_range(0, 250), _rng.randf_range(0, 250)))
	var chain := PackedVector2Array()
	for i: int in 121:
		var t: float = float(i) / 120.0
		chain.append(Vector2(40.0 + t * 260.0 + cos(-t * 4.0 * TAU) * 40.0, 150.0 + sin(-t * 4.0 * TAU) * 50.0))
	var dots: Array[PackedVector2Array] = []
	for i: int in 4:
		var c := Vector2(_rng.randf_range(0, 250), _rng.randf_range(0, 250))
		dots.append(PackedVector2Array([c, c + Vector2(4, 3)]))
	var non_runes: Dictionary = {
		"straight line": _one(_densify(PackedVector2Array([Vector2(0, 0), Vector2(260, 10)]))),
		"vertical line": _one(_densify(PackedVector2Array([Vector2(100, 0), Vector2(110, 240)]))),
		"random scribble": _one(scribble),
		"loop chain (eeee)": _one(chain),
		"line back and forth": _one(_densify(PackedVector2Array([Vector2(0, 0), Vector2(240, 20), Vector2(5, 8), Vector2(236, 30)]))),
		"first bar of a Z": _one(_densify(PackedVector2Array([Vector2(0, 0), Vector2(200, 5)]))),
		"four dots": dots,
	}
	for label: String in non_runes:
		var r: RuneRecognizer.Result = _recognize(non_runes[label])
		_check("rejects %s" % label, not r.is_match(), "%s best %s %.2f" % [r.reject_reason, r.best_guess, r.score])
	var r1: RuneRecognizer.Result = _recognize(_one(PackedVector2Array([Vector2(5, 5)])))
	_check("single point is too short", r1.reject_reason == RuneRecognizer.REJECT_TOO_SHORT, str(r1.reject_reason))
	var none: Array[PackedVector2Array] = []
	var r2: RuneRecognizer.Result = _recognize(none)
	_check("no strokes is too short", r2.reject_reason == RuneRecognizer.REJECT_TOO_SHORT, str(r2.reject_reason))
	var tiny: Array[PackedVector2Array] = _stroke(_shape(&"fire", false), 0.0, 0.0, 0.25)
	var r3: RuneRecognizer.Result = _recognize(tiny)
	_check("tiny ^ (60 px) is Fire", r3.rune == &"fire", "%s %.2f" % [r3.rune, r3.score])

	print("-- distorted variants (report only)")
	for rune: StringName in RuneTemplates.all_runes():
		var hits: int = 0
		var misses: Dictionary = {}
		for i: int in DISTORTED_SAMPLES:
			var r: RuneRecognizer.Result = _recognize(_stroke(_shape(rune, true), 0.26, 0.35, 1.0))
			if r.rune == rune:
				hits += 1
			else:
				var key: String = "%s/%s" % [r.rune, r.best_guess]
				misses[key] = int(misses.get(key, 0)) + 1
		print("  %-10s %2d/%d  misses: %s" % [rune, hits, DISTORTED_SAMPLES, str(misses) if not misses.is_empty() else "-"])

	var avg_ms: float = _total_ms / float(maxi(_count, 1))
	_check("average recognition under %.1f ms" % MAX_AVG_MS, avg_ms <= MAX_AVG_MS, "%.3f ms over %d glyphs" % [avg_ms, _count])
	print("[test_rune_recognizer] %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	return _failures == 0


func _recognize(strokes: Array[PackedVector2Array]) -> RuneRecognizer.Result:
	var r: RuneRecognizer.Result = _recognizer.recognize(strokes)
	_total_ms += r.time_ms
	_count += 1
	return r


func _check(what: String, ok: bool, detail: String) -> void:
	print("  %s %-40s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failures += 1
		push_error("Check failed: %s (%s)" % [what, detail])


# --- Shapes (unit space, y down) -----------------------------------------------

## One-stroke rune shape; `variant` widens the shape variation.
func _shape(rune: StringName, variant: bool) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match rune:
		&"fire":
			var peak: float = _rng.randf_range(0.35, 0.65) if variant else _rng.randf_range(0.45, 0.55)
			pts = PackedVector2Array([Vector2(0.0, 1.0), Vector2(peak, 0.0), Vector2(1.0, _rng.randf_range(0.85, 1.0))])
		&"lightning":
			pts = PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.0, _rng.randf_range(-0.05, 0.05)),
				Vector2(_rng.randf_range(-0.05, 0.08), 1.0), Vector2(1.0, 1.0)])
		&"water":
			var turns: float = _rng.randf_range(1.5, 2.6) if variant else _rng.randf_range(1.8, 2.3)
			var dir: float = 1.0 if _rng.randf() < 0.5 else -1.0
			var phase: float = _rng.randf_range(-PI, PI)
			for i: int in 97:
				var t: float = float(i) / 96.0
				pts.append(Vector2.from_angle(phase - dir * t * turns * TAU) * (0.12 + 0.88 * t))
			if _rng.randf() < 0.5:
				pts.reverse()
		&"earth":
			var lobe: float = _rng.randf_range(0.85, 1.15)
			for i: int in 81:
				var a: float = TAU * float(i) / 80.0
				var d: float = 1.0 + sin(a) * sin(a)
				var x: float = cos(a) / d
				pts.append(Vector2(x * (lobe if x > 0.0 else 1.0), sin(a) * cos(a) / d * 1.4))
		_:
			var aspect: float = _rng.randf_range(0.6, 1.6) if variant else _rng.randf_range(0.9, 1.1)
			var start: float = _rng.randf_range(-PI, PI)
			var sweep: float = TAU * _rng.randf_range(0.95, 1.05)
			for i: int in 61:
				var a: float = start - sweep * float(i) / 60.0
				pts.append(Vector2(cos(a) * aspect, sin(a)))
	return pts


## Unit shape -> screen stroke: size ~240 px (x scale), tilt, stretch, jitter.
func _stroke(unit: PackedVector2Array, tilt: float, stretch: float, size_scale: float) -> Array[PackedVector2Array]:
	var size: float = _rng.randf_range(180.0, 280.0) * size_scale
	var sx: float = size * _rng.randf_range(1.0 - stretch, 1.0 + stretch)
	var sy: float = size * _rng.randf_range(1.0 - stretch, 1.0 + stretch)
	var xf := Transform2D(_rng.randf_range(-tilt, tilt), Vector2(300, 300)) * Transform2D(Vector2(sx, 0), Vector2(0, sy), Vector2.ZERO)
	var pts: PackedVector2Array = _densify(xf * unit)
	for i: int in pts.size():
		pts[i] += Vector2(_rng.randfn(0.0, 1.2), _rng.randfn(0.0, 1.2))
	return _one(pts)


func _one(points: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = [points]
	return out


## Touch-like sampling: points every 2-11 px along the polyline.
func _densify(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([poly[0]])
	for s: int in range(1, poly.size()):
		var a: Vector2 = poly[s - 1]
		var b: Vector2 = poly[s]
		var seg: float = a.distance_to(b)
		var travelled: float = _rng.randf_range(2.0, 11.0)
		while travelled < seg:
			out.append(a.lerp(b, travelled / seg))
			travelled += _rng.randf_range(2.0, 11.0)
		out.append(b)
	return out
