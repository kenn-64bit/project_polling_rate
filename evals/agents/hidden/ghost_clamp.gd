extends SceneTree
## Hidden acceptance test: the cast glyph popup has one compact size whatever the stroke was.

var _ok: bool = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var duel: Control = (load("res://scenes/main/duel_screen.tscn") as PackedScene).instantiate()
	root.add_child(duel)
	for i: int in 6:
		await process_frame
	var layer: Control = duel.get_node("DuelHud/StrokeLayer")
	var theme: GDScript = load("res://scripts/ui/hud_theme.gd")
	var u: float = float(layer.get("u"))
	var sizes: Array[float] = []
	for edge: float in [40.0, 200.0, 900.0]:
		layer.call("preview_ghost", &"water", Rect2(Vector2.ZERO, Vector2(edge, edge)))
		sizes.append((layer.get("_ghost") as Control).size.x)
	if sizes[0] != sizes[1] or sizes[1] != sizes[2]:
		push_error("FAILED: ghost size depends on the stroke: %s" % [sizes])
		_ok = false
	if absf(sizes[2] - float(theme.get("GHOST_SIZE")) * u) > 1.0:
		push_error("FAILED: ghost is not GHOST_SIZE points (%s)" % [sizes])
		_ok = false
	print("[hidden ghost_clamp] %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
