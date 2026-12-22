extends SceneTree
## Headless smoke test for the duel screen. Loads duel_screen.tscn and checks the
## layout: the arena fills the screen, the full-screen stroke layer replaces the
## old pad, the drawing zone spans the arena above the rune row, the banner is
## docked at the bottom, pause sits top-right, the debug panel starts hidden.
## Then it pushes synthetic InputEventScreenTouch/Drag strokes through the real
## viewport GUI routing into the stroke layer, single- and multi-stroke, and
## checks the runes that EventBus.rune_drawn reports.
##
## Run: godot --headless --path . -s res://tests/test_duel_screen_smoke.gd

## Seconds to wait so a pending glyph's stroke window (0.3 s) has run out.
const SETTLE: float = 0.5

var _drawn: Array[StringName] = []
var _stroke_counts: Array[int] = []
var _failed: int = 0
var _requested: Array[StringName] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var ok: bool = true
	var bus: Node = root.get_node("EventBus")
	var base_started: int = bus.get("stroke_started").get_connections().size()
	var base_discarded: int = bus.get("stroke_discarded").get_connections().size()
	var duel: Control = (load("res://scenes/main/duel_screen.tscn") as PackedScene).instantiate()
	root.add_child(duel)
	for i: int in 3:
		await process_frame

	bus.connect("rune_drawn", _on_rune_drawn)
	bus.connect("rune_failed", _on_rune_failed)
	bus.connect("spell_requested", func(_side: int, spell: SpellData) -> void: _requested.append(spell.id))

	# --- Layout -------------------------------------------------------------------
	var screen: Rect2 = duel.get_global_rect()
	var arena: Control = duel.get_node("ArenaFrame")
	var hud: Control = duel.get_node("DuelHud")
	var pad: Control = hud.get_node("StrokeLayer")
	var pause_button: Control = hud.get_node("PauseButton")
	var banner: Control = hud.get_node("Dimmable/PlayerBanner")
	var rune_row: Control = hud.get_node("Dimmable/RuneRow")
	var zone: Rect2 = pad.call("zone")
	var band: Rect2 = hud.call("focus_band")
	var arena_rect: Rect2 = arena.get_global_rect()
	print("[smoke] screen %s  arena %s  zone %s  band %s  banner %s  runes %s" % [
		screen.size, arena_rect, zone, band, banner.get_global_rect(), rune_row.get_global_rect()])
	ok = _expect(arena_rect.size.is_equal_approx(screen.size), "arena fills the screen") and ok
	ok = _expect(pad.get_global_rect().size.is_equal_approx(screen.size), "stroke layer covers the whole screen (no bottom pad)") and ok
	ok = _expect(zone.size.y > screen.size.y * 0.4 and zone.end.y <= rune_row.get_global_rect().position.y, "drawing zone spans the arena above the rune row") and ok
	ok = _expect(absf(banner.get_global_rect().end.y - screen.size.y) < 1.0, "banner docked to the bottom edge") and ok
	ok = _expect(rune_row.get_global_rect().end.y <= banner.get_global_rect().position.y + 1.0, "rune row sits above the banner") and ok
	var pause_rect: Rect2 = pause_button.get_global_rect()
	ok = _expect(pause_rect.end.x > screen.size.x - 100.0 and pause_rect.position.y < 120.0, "pause button top-right (%s)" % pause_rect) and ok
	ok = _expect(duel.get_node("Overlays") is CanvasLayer and duel.get_node("Overlays/ResultOverlay") != null, "result card on the Overlays layer") and ok
	ok = _expect(not (duel.get_node("DebugOverlay") as CanvasLayer).visible, "recognizer debug panel hidden by default") and ok

	# 3D arena: SubViewport with a current camera; both wizards framed in the band.
	var viewport: SubViewport = arena.get_node("Viewport")
	var cam: Camera3D = viewport.get_camera_3d()
	if cam == null:
		push_error("Arena SubViewport has no current Camera3D")
		ok = false
	else:
		# PS1 look (INTEGRATION.md §4): fixed perspective camera at (0, 24, 18.5) -> (0, 0, -0.4)
		# replaced the lens-shifted frustum framing.
		ok = _expect(cam.projection == Camera3D.PROJECTION_PERSPECTIVE and cam.get_script() != null, "PS1 arena camera") and ok
		# The rival stands in the duel area; this player stands low, with its
		# head visible above the banner and its feet behind it.
		var rival_at: Variant = hud.call("wizard_screen_point", 1, 0.6)
		print("[smoke] rival on screen at %s" % [rival_at])
		ok = _expect(rival_at != null and band.has_point(rival_at as Vector2), "rival inside the duel band") and ok
		var head_at: Variant = hud.call("wizard_screen_point", 0, 1.6)
		var feet_at: Variant = hud.call("wizard_screen_point", 0, 0.0)
		var banner_top: float = banner.get_global_rect().position.y
		print("[smoke] my head at %s, feet at %s, banner top %.0f" % [head_at, feet_at, banner_top])
		ok = _expect(head_at != null and (head_at as Vector2).y < banner_top and (head_at as Vector2).y > screen.size.y * 0.4,
			"my wizard's head shows above the banner, low on the screen") and ok

	# --- Single-stroke runes -------------------------------------------------------
	var c: Vector2 = zone.get_center() - Vector2(0.0, 60.0)
	var cases: Array[Dictionary] = [
		{"rune": &"aegis", "points": _circle(c, 90.0)},
		{"rune": &"fire", "points": PackedVector2Array([c + Vector2(-110, 70), c + Vector2(0, -80), c + Vector2(110, 70)])},
		{"rune": &"lightning", "points": PackedVector2Array([c + Vector2(-100, -70), c + Vector2(100, -70), c + Vector2(-100, 70), c + Vector2(100, 70)])},
		{"rune": &"earth", "points": _infinity(c, 120.0, 90.0)},
		{"rune": &"water", "points": _spiral(c, 90.0, 2.25)},
		{"rune": &"aegis", "points": _ellipse(c, Vector2(150, 70))},
	]
	for case: Dictionary in cases:
		await _draw_stroke(pad, _densify(case["points"]))
		await create_timer(SETTLE).timeout
	print("[smoke] drawn runes: %s  failed glyphs: %d" % [_drawn, _failed])
	for i: int in cases.size():
		var expected: StringName = cases[i]["rune"]
		if i >= _drawn.size() or _drawn[i] != expected:
			push_error("Stroke %d: expected %s" % [i, expected])
			ok = false

	# --- One stroke per rune --------------------------------------------------------
	# Every rune is a single stroke, recognized on finger-up: a Z drawn as three
	# separate lines is three glyphs (single bars), never Lightning.
	_drawn.clear()
	_stroke_counts.clear()
	_requested.clear()
	for bar: PackedVector2Array in _z_strokes(c):
		await _draw_stroke(pad, _densify(bar))
	await create_timer(SETTLE).timeout
	print("[smoke] Z as 3 separate lines: %s" % [_drawn])
	ok = _expect(not _drawn.has(&"lightning"), "a Z in three lines does not cast Lightning") and ok

	# Two one-stroke runes in quick succession are two casts, each on finger-up.
	_drawn.clear()
	_stroke_counts.clear()
	_requested.clear()
	await _draw_stroke(pad, _densify(PackedVector2Array([c + Vector2(-110, 70), c + Vector2(0, -80), c + Vector2(110, 70)])))
	await _draw_stroke(pad, _densify(PackedVector2Array([c + Vector2(-100, -70), c + Vector2(100, -70), c + Vector2(-100, 70), c + Vector2(100, 70)])))
	print("[smoke] ^ then Z, no pause: %s (strokes %s)" % [_drawn, _stroke_counts])
	ok = _expect(_drawn == [&"fire", &"lightning"] and _stroke_counts == [1, 1], "two quick one-stroke runes are two casts") and ok

	# A drawn rune casts its spell straight away (no weaving).
	ok = _expect(_requested.size() >= 1 and _requested[0] == &"fire", "rune casts its spell (%s)" % [_requested]) and ok

	# A second finger landing mid-stroke must be ignored.
	_drawn.clear()
	await _draw_stroke(pad, _densify(_circle(c, 90.0)), true)
	await create_timer(SETTLE).timeout
	print("[smoke] with second finger mid-stroke: %s" % [_drawn])
	if _drawn != [&"aegis"]:
		push_error("Second finger disturbed the stroke: %s" % [_drawn])
		ok = false

	# Red Zone tremble follows the player's stability only.
	bus.emit_signal("stability_changed", 1, 80.0, StabilitySystem.Zone.UNSTABLE)
	var rival_tremble: float = pad.get("_tremble")
	bus.emit_signal("stability_changed", 0, 80.0, StabilitySystem.Zone.UNSTABLE)
	var player_tremble: float = pad.get("_tremble")
	bus.emit_signal("stability_changed", 0, 0.0, StabilitySystem.Zone.FOCUSED)
	ok = _expect(rival_tremble == 0.0 and player_tremble > 0.0, "tremble follows the player's Red Zone (%.1f / %.1f)" % [rival_tremble, player_tremble]) and ok

	# Pausing mid-stroke drops the finger-up (the pad is paused): the pad must not
	# stay stuck waiting for it. Escape then resumes from the pause menu.
	_drawn.clear()
	var xf: Transform2D = pad.get_global_transform_with_canvas()
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = xf * (c + Vector2(-80, 0))
	root.push_input(press, true)
	await process_frame
	duel.call("_open_pause")
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.pressed = false
	up.position = xf * (c + Vector2(80, 0))
	root.push_input(up, true)
	await process_frame
	var touch_after_pause: int = (pad.get("_capture") as Object).get("active_touch")
	print("[smoke] pad touch after a finger-up lost to pause: %d" % touch_after_pause)
	if touch_after_pause != -1:
		push_error("Pad still holds touch %d after pausing mid-stroke" % touch_after_pause)
		ok = false
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc)
	await process_frame
	print("[smoke] paused after Escape in pause menu: %s" % paused)
	if paused:
		push_error("Escape did not close the pause menu")
		ok = false
		duel.call("_close_pause")
	await _draw_stroke(pad, _densify(_circle(c, 90.0)))
	await create_timer(SETTLE).timeout
	print("[smoke] stroke after pause mid-stroke: %s" % [_drawn])
	if _drawn != [&"aegis"]:
		push_error("Pad stuck after pausing mid-stroke: %s" % [_drawn])
		ok = false

	# Android Back (quit_on_go_back is off): opens the pause menu, then resumes.
	var pause_menu: Control = duel.get_node("Overlays/PauseMenu")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	var paused_by_back: bool = paused and pause_menu.visible
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	print("[smoke] back: paused %s, back again: paused %s" % [paused_by_back, paused])
	ok = _expect(paused_by_back, "Back opens the pause menu") and ok
	ok = _expect(not paused and not pause_menu.visible, "Back again resumes") and ok
	if paused:
		duel.call("_close_pause")

	# Barrier pings in quick succession must settle back on the barrier's color,
	# and a finished hit flash must leave flash_amount at 0 with no per-frame work.
	var wizard: Node3D = arena.call("wizard", 0)
	wizard.call("show_barrier", SpellRegistry.for_rune(&"aegis"))
	var barrier_material: StandardMaterial3D = wizard.get("_barrier_material")
	var barrier_base: Color = barrier_material.albedo_color
	for i: int in 3:
		wizard.call("barrier_ping", i == 1)
		await process_frame
		await process_frame
	await create_timer(0.5).timeout
	print("[smoke] barrier color %s after pings (base %s)" % [barrier_material.albedo_color, barrier_base])
	ok = _expect(barrier_material.albedo_color.is_equal_approx(barrier_base), "rapid barrier pings settle on the base color") and ok
	wizard.call("hide_barrier")
	wizard.call("hit_flash", Color.RED)
	# The rival AI keeps fighting during this test and its hits re-flash the
	# wizard, so wait (up to 1.5 s) for the flash to settle back to 0.
	var body_material: ShaderMaterial = wizard.get("_body_material")
	var flash: float = 1.0
	var flash_start: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - flash_start < 1500:
		await create_timer(0.1).timeout
		flash = body_material.get_shader_parameter("flash_amount")
		if flash == 0.0:
			break
	ok = _expect(flash == 0.0, "hit flash ends at 0 (%.2f)" % flash) and ok
	# hide_barrier() fades the shield rings out (~0.4 s) and only then turns _process off,
	# which can outlast the hit flash, so wait (up to 1.5 s) for it to go idle.
	var idle_start: int = Time.get_ticks_msec()
	while wizard.is_processing() and Time.get_ticks_msec() - idle_start < 1500:
		await process_frame
	ok = _expect(not wizard.is_processing(), "wizard has no per-frame _process") and ok

	# A disabled pad ignores input.
	_drawn.clear()
	pad.call("set_enabled", false)
	await _draw_stroke(pad, _densify(_circle(c, 90.0)))
	await create_timer(SETTLE).timeout
	pad.call("set_enabled", true)
	ok = _expect(_drawn.is_empty(), "disabled pad casts nothing (%s)" % [_drawn]) and ok

	# Stroke recorder round trip (multi-stroke), in a temporary folder.
	var tmp_root: String = "user://test_tmp_samples"
	var strokes: Array[PackedVector2Array] = []
	for bar: PackedVector2Array in _z_strokes(c):
		strokes.append(_densify(bar))
	var saved_path: String = StrokeRecorder.save(&"lightning", strokes, pad.size, 123.0, tmp_root)
	var loaded: Array[Dictionary] = StrokeRecorder.load_all(tmp_root)
	var round_trip_ok: bool = saved_path != "" and loaded.size() == 1 and loaded[0]["rune"] == &"lightning"
	if round_trip_ok:
		var back: Array = loaded[0]["strokes"]
		round_trip_ok = back.size() == 3 and (back[1] as PackedVector2Array).size() == strokes[1].size()
	print("[smoke] recorder round trip: %s" % ("ok" if round_trip_ok else "FAILED"))
	if not round_trip_ok:
		push_error("StrokeRecorder save/load round trip failed")
		ok = false
	DirAccess.remove_absolute(saved_path)
	DirAccess.remove_absolute(tmp_root + "/lightning")
	DirAccess.remove_absolute(tmp_root)

	# Leaving the duel removes its EventBus connections.
	duel.queue_free()
	for i: int in 3:
		await process_frame
	var left_started: int = bus.get("stroke_started").get_connections().size()
	var left_discarded: int = bus.get("stroke_discarded").get_connections().size()
	print("[smoke] stroke_started connections %d -> %d, stroke_discarded %d -> %d" % [base_started, left_started, base_discarded, left_discarded])
	if left_started != base_started or left_discarded != base_discarded:
		push_error("Duel left EventBus connections behind")
		ok = false

	print("[smoke] %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)


func _expect(cond: bool, what: String) -> bool:
	if not cond:
		push_error("FAILED: " + what)
	return cond


## Visible backgrounds inside the pad that would hide the arena (alpha > 0.35).
func _opaque_backgrounds(node: Node) -> Array[String]:
	var out: Array[String] = []
	var rect := node as ColorRect
	if rect and rect.visible and rect.color.a > 0.35:
		out.append(String(rect.name))
	var panel := node as Control
	if panel and (node is Panel or node is PanelContainer):
		var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
		if style and style.bg_color.a > 0.35:
			out.append(String(panel.name))
	for child: Node in node.get_children():
		out.append_array(_opaque_backgrounds(child))
	return out


func _on_rune_drawn(rune: StringName, _confidence: float, _time_ms: float, stroke_count: int) -> void:
	_drawn.append(rune)
	_stroke_counts.append(stroke_count)


func _on_rune_failed(_best_guess: StringName, _confidence: float, _time_ms: float) -> void:
	_failed += 1


func _z_strokes(c: Vector2) -> Array[PackedVector2Array]:
	return [
		PackedVector2Array([c + Vector2(-100, -70), c + Vector2(100, -70)]),
		PackedVector2Array([c + Vector2(100, -70), c + Vector2(-100, 70)]),
		PackedVector2Array([c + Vector2(-100, 70), c + Vector2(100, 70)]),
	]


func _ellipse(center: Vector2, radii: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i: int in 49:
		var a: float = -PI * 0.5 + TAU * float(i) / 48.0
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return pts


## second_finger: a 2nd touch lands mid-stroke and drags around (must be ignored).
## hold_before_release: seconds to keep the finger still before lifting.
func _draw_stroke(pad: Control, local_points: PackedVector2Array, second_finger: bool = false, hold_before_release: float = 0.0) -> void:
	var xf: Transform2D = pad.get_global_transform_with_canvas()
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = xf * local_points[0]
	root.push_input(press, true)
	for i: int in range(1, local_points.size()):
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = xf * local_points[i]
		drag.relative = local_points[i] - local_points[i - 1]
		root.push_input(drag, true)
		if second_finger and i == local_points.size() / 2:
			var other := InputEventScreenTouch.new()
			other.index = 1
			other.pressed = true
			other.position = xf * Vector2(20, 20)
			root.push_input(other, true)
			for k: int in 10:
				var other_drag := InputEventScreenDrag.new()
				other_drag.index = 1
				other_drag.position = xf * Vector2(20 + k * 15, 20 + k * 9)
				root.push_input(other_drag, true)
			var other_up := InputEventScreenTouch.new()
			other_up.index = 1
			other_up.pressed = false
			other_up.position = xf * Vector2(170, 110)
			root.push_input(other_up, true)
	if hold_before_release > 0.0:
		await create_timer(hold_before_release).timeout
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = xf * local_points[local_points.size() - 1]
	root.push_input(release, true)
	await process_frame


func _circle(center: Vector2, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i: int in 49:
		var a: float = -PI * 0.5 - TAU * float(i) / 48.0
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	return pts


func _spiral(center: Vector2, radius: float, turns: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i: int in 97:
		var t: float = float(i) / 96.0
		var a: float = -t * turns * TAU
		pts.append(center + Vector2(cos(a), sin(a)) * radius * (0.12 + 0.88 * t))
	return pts


func _infinity(center: Vector2, half_width: float, half_height: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i: int in 65:
		var a: float = TAU * float(i) / 64.0
		var d: float = 1.0 + sin(a) * sin(a)
		pts.append(center + Vector2(cos(a) / d * half_width, sin(a) * cos(a) / d * 2.0 * half_height))
	return pts


func _densify(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([poly[0]])
	for s: int in range(1, poly.size()):
		var a: Vector2 = poly[s - 1]
		var b: Vector2 = poly[s]
		var n: int = maxi(1, int(a.distance_to(b) / 6.0))
		for k: int in range(1, n + 1):
			out.append(a.lerp(b, float(k) / float(n)))
	return out
