class_name RuneRecognizer
extends RefCounted
## Rune recognition for the game: a glyph (one or more strokes) -> a rune or a
## fizzle. The classifier is a small 1D CNN (CnnRecognizer, trained on real
## finger strokes in ml_training/); this class adds the game's gates:
## * the top class is NOISE (scribbles, lines, partial strokes) -> rejected;
## * its probability is under min_confidence -> rejected (low confidence);
## * it leads the runner-up by less than ambiguity_margin -> rejected
##   (ambiguous). In a duel a fizzle is better than casting the wrong spell.
## The gates' defaults come from the model file (picked on the validation set
## for <= 1% wrong casts). It replaced the $Q point-cloud matcher on
## 2026-12-16.

const NOISE: StringName = &"noise"
## Used when the model file has no gates.
const DEFAULT_MIN_CONFIDENCE: float = 0.75
const DEFAULT_AMBIGUITY_MARGIN: float = 0.15
## A single stroke this confident (and this clear of the runner-up) is cast at
## once on finger-up, without waiting for more strokes (see GlyphCapture). The
## noise class covers partial strokes, so a Z's first bar still waits.
const EARLY_ACCEPT_CONFIDENCE: float = 0.85
const EARLY_ACCEPT_MARGIN: float = 0.3

## Result.reject_reason values.
const REJECT_NONE: StringName = &""
const REJECT_LOW_CONFIDENCE: StringName = &"low_confidence"
const REJECT_AMBIGUOUS: StringName = &"ambiguous"
const REJECT_TOO_SHORT: StringName = &"too_short"


class Result extends RefCounted:
	## Recognized rune, or &"unknown" when the glyph was rejected.
	var rune: StringName = &"unknown"
	## Most likely class even when rejected (a rune id, or &"noise").
	var best_guess: StringName = &"unknown"
	var template_name: String = "cnn"
	## Probability of the best class, in [0, 1].
	var score: float = 0.0
	var time_ms: float = 0.0
	var stroke_count: int = 0
	var raw_point_count: int = 0
	var resampled_point_count: int = 0
	## Best probability minus the runner-up's.
	var margin: float = 0.0
	## Why the glyph was rejected (REJECT_*), empty when it matched.
	var reject_reason: StringName = &""
	## Every class, most likely first: [{ "rune", "template", "score" }].
	var ranking: Array[Dictionary] = []

	func is_match() -> bool:
		return rune != &"unknown"


var min_confidence: float = DEFAULT_MIN_CONFIDENCE
var ambiguity_margin: float = DEFAULT_AMBIGUITY_MARGIN
var early_confidence: float = EARLY_ACCEPT_CONFIDENCE
var early_margin: float = EARLY_ACCEPT_MARGIN
var _cnn: CnnRecognizer


func _init(model_path: String = CnnRecognizer.DEFAULT_MODEL_PATH) -> void:
	_cnn = CnnRecognizer.new(model_path)
	if _cnn.is_loaded():
		min_confidence = _cnn.gate("min_confidence", DEFAULT_MIN_CONFIDENCE)
		ambiguity_margin = _cnn.gate("margin", DEFAULT_AMBIGUITY_MARGIN)
		early_confidence = _cnn.gate("early_confidence", EARLY_ACCEPT_CONFIDENCE)
		early_margin = _cnn.gate("early_margin", EARLY_ACCEPT_MARGIN)


func is_loaded() -> bool:
	return _cnn.is_loaded()


## True if a one-stroke result is clear enough to cast without waiting for more
## strokes.
func is_early_accept(result: Result) -> bool:
	return result.is_match() and result.score >= maxf(early_confidence, min_confidence) \
		and result.margin >= maxf(early_margin, ambiguity_margin)


func recognize(strokes: Array[PackedVector2Array]) -> Result:
	var start_usec: int = Time.get_ticks_usec()
	var result := Result.new()
	var raw: int = 0
	for s: PackedVector2Array in strokes:
		raw += s.size()
	result.raw_point_count = raw
	result.stroke_count = strokes.size()
	var probs := PackedFloat32Array()
	if raw >= 2 and total_length(strokes) > 0.0:
		probs = _cnn.predict(strokes)
	if probs.is_empty():
		result.reject_reason = REJECT_TOO_SHORT if _cnn.is_loaded() else REJECT_LOW_CONFIDENCE
		result.time_ms = float(Time.get_ticks_usec() - start_usec) / 1000.0
		return result
	var classes: Array[StringName] = _cnn.classes()
	result.resampled_point_count = _cnn.points()
	var order: Array[int] = []
	for i: int in probs.size():
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return probs[a] > probs[b])
	for i: int in order:
		result.ranking.append({"rune": classes[i], "template": "cnn", "score": probs[i]})
	var top: int = order[0]
	result.best_guess = classes[top]
	result.score = probs[top]
	result.margin = probs[top] - (probs[order[1]] if order.size() > 1 else 0.0)
	if result.best_guess == NOISE or result.score < min_confidence:
		result.reject_reason = REJECT_LOW_CONFIDENCE
	elif result.margin < ambiguity_margin:
		result.reject_reason = REJECT_AMBIGUOUS
	else:
		result.rune = result.best_guess
	result.time_ms = float(Time.get_ticks_usec() - start_usec) / 1000.0
	return result


# --- Geometry helpers -----------------------------------------------------------

static func path_length(points: PackedVector2Array) -> float:
	var d: float = 0.0
	for i: int in range(1, points.size()):
		d += points[i - 1].distance_to(points[i])
	return d


static func total_length(strokes: Array[PackedVector2Array]) -> float:
	var d: float = 0.0
	for s: PackedVector2Array in strokes:
		d += path_length(s)
	return d
