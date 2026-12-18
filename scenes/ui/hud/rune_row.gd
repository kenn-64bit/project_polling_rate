class_name RuneRow
extends Control
## The five rune chips, centred in a row. Display only, no cooldowns.
## * highlight(rune): a cast lights its chip for a moment.
## * show_counter(rune): an incoming spell lights the counter rune and dims the
##   others until clear_counter().

var u: float = 1.0:
	set(value):
		u = value
		_layout()

var _chips: Dictionary = {} # rune -> RuneChip
var _cast_rune: StringName = &""
var _counter_rune: StringName = &""
var _cast_timer: SceneTreeTimer


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for rune: StringName in HudTheme.CHIP_RUNES:
		var chip := RuneChip.new()
		chip.name = "Chip_%s" % rune
		chip.rune = rune
		add_child(chip)
		_chips[rune] = chip


func chip(rune: StringName) -> RuneChip:
	return _chips.get(rune)


func highlight(rune: StringName) -> void:
	_cast_rune = rune
	var timer: SceneTreeTimer = get_tree().create_timer(HudTheme.CHIP_HIGHLIGHT_TIME)
	_cast_timer = timer
	timer.timeout.connect(func() -> void:
		if _cast_timer == timer:
			_cast_rune = &""
			_refresh())
	_refresh()


func show_counter(rune: StringName) -> void:
	_counter_rune = rune
	_refresh()


func clear_counter() -> void:
	_counter_rune = &""
	_refresh()


func _refresh() -> void:
	for key: Variant in _chips:
		var rune: StringName = key
		var c: RuneChip = _chips[rune]
		if _counter_rune != &"":
			c.state = RuneChip.State.HIGHLIGHTED if rune == _counter_rune else RuneChip.State.DIMMED
		else:
			c.state = RuneChip.State.HIGHLIGHTED if rune == _cast_rune else RuneChip.State.NORMAL


func _layout() -> void:
	var n: int = HudTheme.CHIP_RUNES.size()
	var chip_w: float = HudTheme.CHIP_WIDTH * u
	var gap: float = HudTheme.CHIP_GAP * u
	size = Vector2(chip_w * n + gap * (n - 1), HudTheme.CHIP_SIZE * u)
	var i: int = 0
	for rune: StringName in HudTheme.CHIP_RUNES:
		var c: RuneChip = _chips[rune]
		c.u = u
		c.position = Vector2(float(i) * (chip_w + gap), 0.0)
		i += 1
