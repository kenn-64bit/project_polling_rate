class_name GlyphCapture
extends RefCounted
## Turns raw touches into recognized glyphs. Shared by the Grimoire practice pad
## (DrawingPad) and the duel's full-screen StrokeLayer, so both recognize runes
## the same way. It owns no visuals: the owner draws the ink from the signals.
##
## Every rune is drawn in ONE stroke, so a glyph is a single stroke and it is
## recognized the moment the finger lifts (MAX_STROKES = 1: no waiting for more
## strokes). The multi-stroke grouping (STROKE_WINDOW) stays in the code for a
## future rune set but is not reached. Strokes shorter than MIN_STROKE_LENGTH
## are taps and are dropped. One finger draws at a time.
##
## The owner calls press / drag / release from its input handler and tick()
## every frame. Results go out on EventBus (stroke_started, recognition_completed,
## rune_drawn, rune_failed, stroke_discarded) and on this object's signals.

## A stroke began at `point` (owner coordinates).
signal stroke_begun(point: Vector2)
## A raw point was added to the stroke being drawn.
signal point_added(point: Vector2)
## The finger lifted at `point` (before the stroke is judged a tap or not).
signal stroke_ended(point: Vector2)
## The stroke just lifted was a tap: drop its ink. The glyph goes on if it has
## other strokes.
signal tap_dropped()
## The glyph was recognized (match or fizzle).
signal glyph_finished(result: RuneRecognizer.Result, strokes: Array[PackedVector2Array])
## The glyph ended without being evaluated (too short, canceled, disabled).
signal glyph_discarded()

const MIN_POINT_SPACING: float = 2.0
## A stroke shorter than this is a tap, not part of a glyph.
const MIN_STROKE_LENGTH: float = 18.0
## A whole glyph shorter than this is not evaluated.
const MIN_GLYPH_LENGTH: float = 40.0
## Seconds the finger may stay up before the glyph is recognized. Short: the
## CNN's noise class keeps a lone first stroke from casting early, so clean
## one-stroke runes cast on finger-up and multi-stroke ones need only a brief
## pause.
const STROKE_WINDOW: float = 0.2
## One stroke per rune (see the header): the glyph ends on finger-up.
const MAX_STROKES: int = 1
const NO_TOUCH: int = -1

var recognizer: RuneRecognizer = RuneRecognizer.new()
var enabled: bool = true
## Touch index of the finger drawing, or NO_TOUCH.
var active_touch: int = NO_TOUCH
## Size saved with recorded samples (debug stroke recorder).
var record_size: Vector2 = Vector2.ZERO

## Raw points of the stroke being drawn.
var _raw: PackedVector2Array = PackedVector2Array()
## Finished strokes of the current glyph.
var _strokes: Array[PackedVector2Array] = []
## Seconds left before the glyph is recognized; < 0 while no glyph is waiting.
var _window_left: float = -1.0
var _glyph_start_usec: int = 0


func is_drawing() -> bool:
	return active_touch != NO_TOUCH


## True while a glyph is in progress (finger down, or waiting for more strokes).
func has_glyph() -> bool:
	return active_touch != NO_TOUCH or not _strokes.is_empty()


func current_points() -> PackedVector2Array:
	return _raw


## Starts a stroke. Returns false if ignored (disabled, or another finger draws).
func press(index: int, point: Vector2) -> bool:
	if not enabled or active_touch != NO_TOUCH:
		return false
	active_touch = index
	_window_left = -1.0
	if _strokes.is_empty():
		_glyph_start_usec = Time.get_ticks_usec()
	_raw = PackedVector2Array([point])
	stroke_begun.emit(point)
	EventBus.stroke_started.emit()
	return true


func drag(index: int, point: Vector2) -> void:
	if index != active_touch:
		return
	if point.distance_to(_raw[_raw.size() - 1]) < MIN_POINT_SPACING:
		return
	_raw.append(point)
	point_added.emit(point)


## Ends the stroke of `index` (finger up). canceled: the OS took the touch.
func release(index: int, point: Vector2, canceled: bool = false) -> void:
	if index != active_touch:
		return
	if canceled:
		cancel()
		return
	drag(index, point)
	active_touch = NO_TOUCH
	stroke_ended.emit(_raw[_raw.size() - 1])
	if RuneRecognizer.path_length(_raw) < MIN_STROKE_LENGTH:
		_raw = PackedVector2Array()
		if _strokes.is_empty():
			_discard()
		else:
			tap_dropped.emit()
			_window_left = STROKE_WINDOW
		return
	_strokes.append(_raw)
	_raw = PackedVector2Array()
	if _strokes.size() >= MAX_STROKES:
		_finish(null)
		return
	if _strokes.size() == 1:
		var first: RuneRecognizer.Result = recognizer.recognize(_strokes)
		if recognizer.is_early_accept(first):
			_finish(first)
			return
	_window_left = STROKE_WINDOW


## Drops the glyph in progress, if any (pause, app switch, stroke canceled).
func cancel() -> void:
	if has_glyph():
		_discard()


## Call every frame: recognizes a waiting glyph once its window runs out.
func tick(delta: float) -> void:
	if _window_left >= 0.0 and active_touch == NO_TOUCH:
		_window_left -= delta
		if _window_left < 0.0:
			_finish(null)


func _discard() -> void:
	active_touch = NO_TOUCH
	_window_left = -1.0
	_raw = PackedVector2Array()
	_strokes = []
	glyph_discarded.emit()
	EventBus.stroke_discarded.emit()


## Recognizes the glyph (unless `result` already holds it) and reports it.
func _finish(result: RuneRecognizer.Result) -> void:
	_window_left = -1.0
	var strokes: Array[PackedVector2Array] = _strokes
	_strokes = []
	if RuneRecognizer.total_length(strokes) < MIN_GLYPH_LENGTH:
		glyph_discarded.emit()
		EventBus.stroke_discarded.emit()
		return
	if result == null:
		result = recognizer.recognize(strokes)
	_record_if_enabled(strokes, float(Time.get_ticks_usec() - _glyph_start_usec) / 1000.0)
	EventBus.recognition_completed.emit(result)
	glyph_finished.emit(result, strokes)
	if result.is_match():
		EventBus.rune_drawn.emit(result.rune, result.score, result.time_ms, result.stroke_count)
	else:
		EventBus.rune_failed.emit(result.best_guess, result.score, result.time_ms)


## Debug builds only: save the glyph with the label picked in the debug overlay.
func _record_if_enabled(strokes: Array[PackedVector2Array], draw_ms: float) -> void:
	if not OS.is_debug_build() or GameState.recording_label == &"":
		return
	var label: StringName = GameState.recording_label
	if StrokeRecorder.save(label, strokes, record_size, draw_ms) != "":
		EventBus.sample_recorded.emit(label, int(StrokeRecorder.count_by_rune().get(label, 0)))
