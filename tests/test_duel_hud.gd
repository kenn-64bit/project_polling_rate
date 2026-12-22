extends SceneTree
## Headless test for the in-duel GUI (DuelHud):
## * Hit-testing: a press on empty arena space inside the drawing zone starts a
##   stroke; presses on pause, on the chat button, outside the zone, or while
##   the emote panel is open (its catcher) never do. The catcher closes the
##   panel.
## * A stroke that ends on the player's wizard is dropped without casting.
## * HUD state from EventBus: HP and stability (zone pill) on the banner, the
##   rival plate HP, cast banner + chip highlight, the counter cue (Aegis lit,
##   others dimmed, ring shown), the timer text.
## * Debug panel hidden by default, F3 toggles it.
## * Emotes: one per 3 s (EmoteRules), muted rival emotes are not shown, and
##   the bubble easing curve.
## Runs during the 3 s pre-match countdown, so the AI does not interfere.
##
## Run: godot --headless --path . -s res://tests/test_duel_hud.gd

var _failures: int = 0
var _checks: int = 0
var _started: int = 0
var _drawn: Array[StringName] = []
var _discarded: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var bus: Node = root.get_node("EventBus")
	var profile: Object = root.get_node("SaveManager").get("profile")
	var was_muted: bool = profile.get("mute_rival_emotes")
	profile.set("mute_rival_emotes", false)
	var duel: Control = (load("res://scenes/main/duel_screen.tscn") as PackedScene).instantiate()
	root.add_child(duel)
	await _frames(4)
	bus.connect("stroke_started", func() -> void: _started += 1)
	bus.connect("stroke_discarded", func() -> void: _discarded += 1)
	bus.connect("rune_drawn", func(rune: StringName, _c: float, _t: float, _n: int) -> void: _drawn.append(rune))

	var hud: Control = duel.get_node("DuelHud")
	var layer: Control = hud.get_node("StrokeLayer")
	var zone: Rect2 = layer.call("zone")
	var banner: Control = hud.get_node("Dimmable/PlayerBanner")
	var chat: Control = banner.get_node("ChatButton")
	var pause: Control = hud.get_node("PauseButton")
	var panel: Control = hud.get_node("EmotePanel")

	# --- Cast glyph popup: one compact size, centred in the zone, whatever was drawn -----
	var theme: GDScript = load("res://scripts/ui/hud_theme.gd")
	var ghost_u: float = float(layer.get("u"))
	layer.call("preview_ghost", &"fire", Rect2(Vector2.ZERO, Vector2(900.0, 900.0)))
	var ghost: Control = layer.get("_ghost")
	var want: float = float(theme.get("GHOST_SIZE")) * ghost_u
	_check(
		ghost.visible and is_equal_approx(ghost.size.x, want) and is_equal_approx(ghost.size.y, want),
		"a huge stroke still gives a %.0f px ghost (got %s)" % [want, ghost.size]
	)
	_check(ghost.position.distance_to(zone.get_center() - ghost.size * 0.5) < 1.0, "the ghost is centred in the drawing zone")
	_check(ghost.size.x < zone.size.x * 0.35, "the ghost stays small next to the drawing zone")
	_check(float(theme.get("GHOST_ALPHA")) <= 0.3 and float(theme.get("GHOST_TIME")) <= 0.5, "the ghost is faint and short-lived")

	# --- Hit-testing ---------------------------------------------------------------
	var center: Vector2 = zone.get_center()
	await _tap(center)
	_check(_started == 1, "a press on empty arena space starts a stroke (%d)" % _started)
	for target: Control in [pause, chat]:
		var before: int = _started
		await _tap(target.get_global_rect().get_center())
		_check(_started == before, "a press on %s does not start a stroke" % target.name)
	if panel.visible:
		panel.call("close_panel")
	var outside := Vector2(zone.get_center().x, zone.position.y - 20.0)
	var before_outside: int = _started
	await _tap(outside)
	_check(_started == before_outside, "a press outside the drawing zone does not start a stroke")
	hud.call("toggle_emote_panel")
	await _frames(1)
	_check(panel.visible and bool(chat.get("open")), "chat button opens the emote panel")
	var before_panel: int = _started
	await _tap(center)
	_check(_started == before_panel, "with the panel open, a tap outside it does not start a stroke")
	_check(not panel.visible and not bool(chat.get("open")), "a tap outside the panel closes it")

	# --- Cancel by dragging back onto my wizard --------------------------------------
	var body: Rect2 = WorldAnchorProbe.body(hud)
	_drawn.clear()
	var discarded_before: int = _discarded
	var start := Vector2(center.x, zone.position.y + zone.size.y * 0.25)
	var pts := PackedVector2Array()
	for i: int in 30:
		pts.append(start.lerp(body.get_center(), float(i) / 29.0) + Vector2(sin(float(i) * 0.5) * 60.0, 0.0))
	await _stroke(pts)
	await create_timer(0.5).timeout
	_check(
		body.has_area() and _drawn.is_empty() and _discarded > discarded_before, "a stroke ending on my wizard is dropped (body %s, drawn %s)" % [body, _drawn]
	)
	# The same zig-zag ending elsewhere is recognized (sanity check of the gesture path).
	var z := PackedVector2Array()
	for p: Vector2 in [center + Vector2(-90, -60), center + Vector2(90, -60), center + Vector2(-90, 60), center + Vector2(90, 60)]:
		z.append(p)
	await _stroke(_densify(z))
	await create_timer(0.5).timeout
	_check(_drawn == [&"lightning"], "a Z ending in the arena casts (%s)" % [_drawn])

	# --- HUD state from events -----------------------------------------------------------
	bus.emit_signal("wizard_hp_changed", 0, 70.0)
	bus.emit_signal("stability_changed", 0, 80.0, 1)
	bus.emit_signal("wizard_hp_changed", 1, 64.0)
	await create_timer(0.4).timeout
	_check(is_equal_approx(float(banner.call("hp")), 70.0), "banner shows my HP")
	_check(int(banner.call("zone")) == 1, "stability pill follows the zone (UNSTABLE)")
	var plate: Control = hud.get_node("Dimmable/RivalPlate")
	_check(is_equal_approx(float(plate.call("hp")), 64.0), "rival plate shows the rival's HP")
	var fire: Resource = _spell(&"fire")
	bus.emit_signal("spell_channel_started", 0, fire, 0.25)
	await _frames(1)
	var cast_banner: Control = hud.get_node("Dimmable/CastBanner")
	var row: Control = hud.get_node("Dimmable/RuneRow")
	_check(String(cast_banner.call("text")) != "FIREBALL", "no cast-name pill on my own cast (design v3)")
	_check(_chip_state(row, &"fire") == 1, "the cast rune's chip is highlighted")
	bus.emit_signal("spell_channel_started", 1, _spell(&"earth"), 0.4)
	await _frames(1)
	var hurt: Control = hud.get_node("Dimmable/HurtLayer")
	var dimmed: int = 0
	for rune: StringName in [&"fire", &"water", &"lightning", &"earth"]:
		dimmed += 1 if _chip_state(row, rune) == 2 else 0
	_check(
		_chip_state(row, &"aegis") == 1 and dimmed == 4 and bool(hurt.call("is_counter_shown")),
		"an incoming rival spell lights Aegis, dims the rest and rings my wizard"
	)
	bus.emit_signal("wizard_damaged", 0, 12.0, &"")
	await _frames(2)
	_check(not bool(hurt.call("is_counter_shown")) and float(hurt.call("vignette_strength")) > 0.0, "the hit ends the counter cue and shows the red vignette")
	var timer_text: String = (hud.get_node("Dimmable/TimerPill")).call("text")
	_check(timer_text.contains(":"), "timer pill shows m:ss (%s)" % timer_text)

	# --- Debug panel ----------------------------------------------------------------------
	var debug: CanvasLayer = duel.get_node("DebugOverlay")
	_check(not debug.visible, "recognizer debug panel hidden by default")
	var f3 := InputEventKey.new()
	f3.keycode = KEY_F3
	f3.pressed = true
	root.push_input(f3)
	await _frames(1)
	_check(debug.visible, "F3 shows the debug panel")
	root.push_input(f3)
	await _frames(1)
	_check(not debug.visible, "F3 hides it again")

	# --- Emotes ---------------------------------------------------------------------------
	var rules: RefCounted = load("res://scripts/ui/emote_rules.gd").new(3.0)
	_check(
		rules.call("try_send", 0, 10.0) and not rules.call("try_send", 0, 11.0) and rules.call("try_send", 1, 11.0) and rules.call("try_send", 0, 13.0),
		"EmoteRules: one emote per 3 s per side"
	)
	var first: bool = hud.call("send_emote", &"laugh")
	var second: bool = hud.call("send_emote", &"wow")
	var mine: Control = hud.get_node("Dimmable/MyBubble")
	_check(first and not second and mine.visible, "my emote shows; a second within 3 s is refused")
	profile.set("mute_rival_emotes", true)
	bus.emit_signal("emote_sent", 1, &"cool")
	_check(not (hud.get_node("Dimmable/RivalBubble") as Control).visible, "muted rival emotes are not shown")
	profile.set("mute_rival_emotes", false)
	bus.emit_signal("emote_sent", 1, &"cool")
	_check((hud.get_node("Dimmable/RivalBubble") as Control).visible, "rival emotes show when not muted")
	var bubble_script: Script = load("res://scenes/ui/hud/emote_bubble.gd")
	var e0: float = bubble_script.call("bezier_ease", 0.0)
	var e1: float = bubble_script.call("bezier_ease", 1.0)
	var peak: float = 0.0
	for i: int in 50:
		peak = maxf(peak, bubble_script.call("bezier_ease", float(i) / 49.0))
	_check(e0 == 0.0 and e1 == 1.0 and peak > 1.0, "bubble easing is cubic-bezier(.2,.9,.3,1.2) (overshoots to %.3f)" % peak)

	profile.set("mute_rival_emotes", was_muted)
	duel.queue_free()
	await _frames(2)
	print("[test_duel_hud] %d checks, %d failed -> %s" % [_checks, _failures, "PASS" if _failures == 0 else "FAIL"])
	quit(0 if _failures == 0 else 1)


func _spell(rune: StringName) -> Resource:
	return load("res://resources/spells/%s.tres" % rune)


## RuneChip.State: 0 normal, 1 highlighted, 2 dimmed.
func _chip_state(row: Control, rune: StringName) -> int:
	return int((row.get_node("Chip_%s" % rune) as Control).get("state"))


func _tap(at: Vector2) -> void:
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = at
	root.push_input(press, true)
	await process_frame
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = at
	root.push_input(release, true)
	await process_frame
	await create_timer(0.4).timeout


func _stroke(points: PackedVector2Array) -> void:
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = points[0]
	root.push_input(press, true)
	for i: int in range(1, points.size()):
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = points[i]
		root.push_input(drag, true)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = points[points.size() - 1]
	root.push_input(release, true)
	await process_frame


func _densify(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([poly[0]])
	for s: int in range(1, poly.size()):
		var n: int = maxi(1, int(poly[s - 1].distance_to(poly[s]) / 6.0))
		for k: int in range(1, n + 1):
			out.append(poly[s - 1].lerp(poly[s], float(k) / float(n)))
	return out


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _check(cond: bool, what: String) -> void:
	_checks += 1
	print("  %s %s" % ["ok  " if cond else "FAIL", what])
	if not cond:
		_failures += 1
		push_error("FAILED: " + what)


## The player's body rect on screen, via the HUD (the test cannot name Arena).
class WorldAnchorProbe:
	static func body(hud: Control) -> Rect2:
		var layer: Object = hud.get_node("StrokeLayer")
		var cancel: Callable = layer.get("cancel_rect")
		return cancel.call() if cancel.is_valid() else Rect2()
