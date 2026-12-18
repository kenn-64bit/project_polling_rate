extends CanvasLayer
## Debug HUD for the gesture engine: last rune, confidence, recognition time,
## point counts, the top-3 rune scores, the stroke count, and the stroke recorder
## (REC + rune picker: saves labeled glyphs to user:// for tuning).
## Toggle with F3 (see duel_screen.gd).

@onready var _panel: PanelContainer = $Panel
@onready var _rune: Label = $Panel/Margin/Lines/Rune
@onready var _confidence: Label = $Panel/Margin/Lines/Confidence
@onready var _time: Label = $Panel/Margin/Lines/Time
@onready var _points: Label = $Panel/Margin/Lines/Points
@onready var _ranking: Label = $Panel/Margin/Lines/Ranking
@onready var _timing: Label = $Panel/Margin/Lines/Timing
@onready var _record: CheckButton = $Panel/Margin/Lines/Recorder/Record
@onready var _rune_picker: OptionButton = $Panel/Margin/Lines/Recorder/RunePicker
@onready var _count: Label = $Panel/Margin/Lines/Recorder/Count


func _ready() -> void:
	# Developer tool only: no EventBus hookups or sample scans in release builds.
	if not OS.is_debug_build():
		queue_free()
		return
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.1, 0.08, 0.12, 0.72)
	box.set_corner_radius_all(10)
	_panel.add_theme_stylebox_override("panel", box)
	for label: Label in [$Panel/Margin/Lines/Title, _rune, _confidence, _time, _points, _ranking, _timing, _count]:
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_font_size_override("font_size", 14)
	EventBus.stroke_started.connect(_on_stroke_started)
	EventBus.recognition_completed.connect(_on_recognition_completed)
	EventBus.sample_recorded.connect(_on_sample_recorded)
	for rune: StringName in RuneTemplates.all_runes():
		_rune_picker.add_item("%s %s" % [RuneTemplates.glyph(rune), RuneTemplates.display_name(rune)])
	_record.add_theme_font_size_override("font_size", 14)
	_rune_picker.add_theme_font_size_override("font_size", 14)
	_record.toggled.connect(_on_record_toggled)
	_rune_picker.item_selected.connect(_on_rune_picked)
	_update_count()


func _selected_rune() -> StringName:
	return RuneTemplates.all_runes()[maxi(_rune_picker.selected, 0)]


func _on_record_toggled(on: bool) -> void:
	GameState.recording_label = _selected_rune() if on else &""
	_update_count()


func _on_rune_picked(_index: int) -> void:
	if _record.button_pressed:
		GameState.recording_label = _selected_rune()
	_update_count()


func _on_sample_recorded(_rune: StringName, _total: int) -> void:
	_update_count()


func _update_count() -> void:
	var counts: Dictionary = StrokeRecorder.count_by_rune()
	_count.text = "%d saved" % int(counts.get(_selected_rune(), 0))


func _on_stroke_started() -> void:
	_rune.text = "Rune: drawing..."
	_rune.add_theme_color_override("font_color", Color.WHITE)


func _on_recognition_completed(result: RuneRecognizer.Result) -> void:
	var name_text: String = RuneTemplates.display_name(result.rune)
	if result.is_match():
		_rune.text = "Rune: %s  %s" % [name_text.to_upper(), RuneTemplates.glyph(result.rune)]
	else:
		_rune.text = "Rune: FIZZLE %s (best: %s)" % [result.reject_reason, RuneTemplates.display_name(result.best_guess)]
	_rune.add_theme_color_override("font_color", Palette.rune_color(result.rune).lightened(0.35))
	_confidence.text = "Confidence: %.3f (min %.2f)\nMargin: %.3f (min %.2f)" % [
		result.score, RuneRecognizer.DEFAULT_MIN_CONFIDENCE, result.margin, RuneRecognizer.DEFAULT_AMBIGUITY_MARGIN,
	]
	_timing.text = "Strokes: %d" % result.stroke_count
	_time.text = "Recognition: %.3f ms" % result.time_ms
	_points.text = "Points: %d raw -> %d resampled" % [result.raw_point_count, result.resampled_point_count]
	var parts: PackedStringArray = PackedStringArray()
	for i: int in mini(3, result.ranking.size()):
		var entry: Dictionary = result.ranking[i]
		var rune_id: StringName = entry["rune"]
		parts.append("%s %.2f" % ["noise" if rune_id == RuneRecognizer.NOISE else RuneTemplates.glyph(rune_id), float(entry["score"])])
	_ranking.text = "Top: " + "  |  ".join(parts)
