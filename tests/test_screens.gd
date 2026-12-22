extends SceneTree
## Headless test for the menu screens on mobile:
## * The Android Back button must not quit the app by itself
##   (application/config/quit_on_go_back is off); each screen handles it.
## * Grimoire: safe-area insets keep the header clear of notches and the
##   practice pad clear of the gesture bar; Back returns to Home.
## * Grimoire practice: opens practising Fire; in free practice the card of the
##   last recognized rune is highlighted and a fizzle clears it; a pinned card
##   shows its ghost on the pad and stays lit through other casts until
##   unpinned. The pad hint lists the real glyphs.
## * Home (GUI v2): DUEL / 1V1 / GRIMOIRE stack and the rival picker; Settings
##   is its own screen with the casting / match toggles; Back returns Home.
##
## Run: godot --headless --path . -s res://tests/test_screens.gd

const HOME_SCENE: String = "res://scenes/main/home_screen.tscn"
const GRIMOIRE_SCENE: String = "res://scenes/main/grimoire_screen.tscn"
const SETTINGS_SCENE: String = "res://scenes/main/settings_screen.tscn"
const TOP_INSET: float = 60.0
const BOTTOM_INSET: float = 40.0

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(ProjectSettings.get_setting("application/config/quit_on_go_back", true) == false, "quit_on_go_back is off")

	# Grimoire: safe area.
	var grim: Control = (load(GRIMOIRE_SCENE) as PackedScene).instantiate()
	root.add_child(grim)
	current_scene = grim
	await _frames(3)
	var back_button: Button = grim.get("_back")
	var pad: Control = grim.get("_pad")
	_check(back_button != null and pad != null, "grimoire has its Home button and practice pad")
	if back_button and pad:
		var screen_h: float = grim.get_global_rect().size.y
		grim.call("apply_safe_area", Vector4(0.0, TOP_INSET, 0.0, BOTTOM_INSET))
		await _frames(3)
		var button_rect: Rect2 = back_button.get_global_rect()
		var pad_rect: Rect2 = pad.get_global_rect()
		print("[test_screens] with insets: Home button %s, pad %s, screen height %.0f" % [button_rect, pad_rect, screen_h])
		_check(button_rect.position.y >= TOP_INSET, "Home button below the top inset")
		_check(pad_rect.end.y <= screen_h - BOTTOM_INSET, "practice pad above the bottom inset")

	await _grimoire_practice(grim)

	# Grimoire: Back returns to Home.
	grim.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _nav()
	var home: Node = current_scene
	print("[test_screens] after Back in the Grimoire: %s" % (home.scene_file_path if home else "<none>"))
	_check(home != null and home.scene_file_path == HOME_SCENE, "Back in the Grimoire goes Home")

	# Home (GUI v2): the menu stack, then Settings is its own screen; Back
	# saves and returns Home.
	if home and home.scene_file_path == HOME_SCENE:
		var stack: Control = home.get("_stack")
		var labels: Array[String] = []
		for b: Node in stack.get_children():
			if b is Button:
				labels.append((b as Button).text)
		print("[test_screens] home stack: %s" % [labels])
		_check(labels.has("DUEL") and labels.has("1 VS 1 HOTSPOT / WI-FI") and labels.has("GRIMOIRE"), "home has DUEL, 1V1 and GRIMOIRE")
		var picker: Node = home.get("_picker")
		var before: int = home.call("selected_tier")
		picker.call("_step", 1)
		_check(int(home.call("selected_tier")) == (before + 1) % 3, "rival picker steps to the next AI tier")
		picker.call("_step", -1)
		home.call("open_settings")
		await _nav()
		var settings: Node = current_scene
		_check(settings != null and settings.scene_file_path == SETTINGS_SCENE, "the Settings button opens the Settings screen")
		if settings and settings.scene_file_path == SETTINGS_SCENE:
			var toggles: Array[String] = []
			for t: Node in settings.find_children("*", "CheckButton", true, false):
				toggles.append((t as CheckButton).text)
			_check(toggles.has("Overtime on any unfinished match") and toggles.has("Haptics (vibration)"), "Settings has the match toggles (%s)" % [toggles])
			_check(settings.find_children("*", "HSlider", true, false).is_empty(), "Settings has no sliders")
			for key: String in ["sfx_level", "spell_sfx_level", "music_level", "trail_level"]:
				var row: Control = settings.call("level_row", key)
				_check(row != null and row.get_child_count() >= 3, "Settings has a stepped row for %s" % key)
			# Layout: every stepped row sits inside its section box and overlaps no sibling label or row.
			await _frames(3)
			for key: String in ["sfx_level", "spell_sfx_level", "music_level", "trail_level"]:
				var seg: Control = settings.call("level_row", key)
				var box: Control = seg.get_parent()
				var seg_rect := Rect2(seg.position, seg.size)
				_check(
					seg.size.x > 100.0 and Rect2(Vector2.ZERO, box.size).encloses(seg_rect),
					"row %s lies inside its section (%s in %s)" % [key, seg_rect, box.size]
				)
				for sib: Node in box.get_children():
					if sib != seg and sib is Control and (sib as Control).visible:
						var other := Rect2((sib as Control).position, (sib as Control).size)
						_check(not other.intersects(seg_rect), "row %s overlaps a sibling control %s" % [key, sib.name])
			var all_text: Array[String] = []
			for l: Node in settings.find_children("*", "Label", true, false):
				all_text.append((l as Label).text)
			_check(not all_text.has("Retro (PS1)") and not all_text.has("Graphics"), "no Retro (PS1) page or Graphics row")
			# A level tap saves through SaveManager and announces it.
			var music_row: Control = settings.call("level_row", "music_level")
			(music_row.get_child(3) as Button).pressed.emit()
			_check((root.get_node("SaveManager").get("profile") as ProfileData).music_level == 3, "tapping High sets the music level")
			settings.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
			await _nav()
			_check(current_scene != null and current_scene.scene_file_path == HOME_SCENE, "Back in Settings returns Home")

	# LAN lobby: the rival waits in greyscale, then sweeps into colour on join.
	change_scene_to_file("res://scenes/main/lan_lobby_screen.tscn")
	await _frames(6)
	var lobby: Node = current_scene
	var lobby_arena: Node = lobby.get("_arena")
	var rival: Node = lobby_arena.call("wizard", 1)
	_check(float(rival.call("gray_amount")) > 0.9 and not bool(lobby.call("rival_shown")), "the lobby rival waits in greyscale")
	lobby.call("_show_rival_joined", "Test")
	await create_timer(2.4).timeout
	_check(
		bool(lobby.call("rival_shown")) and float(rival.call("gray_amount")) < 0.05,
		"the rival sweeps into colour when they join (gray %.2f)" % float(rival.call("gray_amount"))
	)

	print("[test_screens] %d checks, %d failed -> %s" % [_checks, _failures, "PASS" if _failures == 0 else "FAIL"])
	quit(0 if _failures == 0 else 1)


func _grimoire_practice(grim: Control) -> void:
	var bus: Node = root.get_node("EventBus")
	var ghost: Control = grim.get("_ghost")
	# The Grimoire opens practising the first rune (design: a card is always
	# picked); tapping it again switches to free practice.
	_check(grim.call("pinned_rune") == &"fire", "the Grimoire opens practising Fire")
	grim.call("toggle_pin", &"fire")
	bus.emit_signal("recognition_completed", _result(&"fire"))
	_check(grim.call("highlighted_rune") == &"fire", "Fire cast highlights the Fire card")
	bus.emit_signal("recognition_completed", _result(&"lightning"))
	_check(grim.call("highlighted_rune") == &"lightning", "a Lightning cast moves the highlight to Lightning")
	bus.emit_signal("recognition_completed", _result(&""))
	_check(grim.call("highlighted_rune") == &"", "a fizzle clears the highlight")

	grim.call("toggle_pin", &"water")
	await _frames(1)
	_check(grim.call("pinned_rune") == &"water" and ghost.visible and ghost.get("rune") == &"water", "pinning Water shows the Water ghost on the pad")
	bus.emit_signal("recognition_completed", _result(&"fire"))
	var card_title: Label = grim.get("_card_title")
	print("[test_screens] pinned Water, cast Fire: card says '%s'" % card_title.text)
	_check(grim.call("pinned_rune") == &"water" and grim.call("highlighted_rune") == &"", "Water stays pinned through a Fire cast")
	_check(
		card_title.text.contains("Fire") and (grim.get("_card_body") as Label).text.contains("Wanted Water"), "the card reports Fire against the Water target"
	)
	grim.call("toggle_pin", &"earth")
	_check(grim.call("pinned_rune") == &"earth" and ghost.get("rune") == &"earth", "tapping another card switches the target")
	grim.call("toggle_pin", &"earth")
	_check(grim.call("pinned_rune") == &"" and not ghost.visible, "tapping the pinned card again unpins it")

	var hint: Label = grim.get("_pad").get_node("Surface/Hint")
	_check(hint.text.contains(RuneTemplates.glyph_hint()) and hint.text.contains("∞"), "pad hint lists ^ @ Z ∞ O (got %s)" % hint.text.c_escape())


## A recognition result for `rune` (&"" = a fizzle).
func _result(rune: StringName) -> RuneRecognizer.Result:
	var r := RuneRecognizer.Result.new()
	r.stroke_count = 1
	if rune == &"":
		r.best_guess = &"earth"
		r.score = 0.6
		r.reject_reason = RuneRecognizer.REJECT_LOW_CONFIDENCE
	else:
		r.rune = rune
		r.best_guess = rune
		r.score = 0.95
		r.margin = 0.3
	return r


## Screen changes play the parchment scroll (ScrollTransition): wait until it has rolled up.
func _nav() -> void:
	var st: Node = root.get_node("ScrollTransition")
	var t0: int = Time.get_ticks_msec()
	await _frames(2)
	while bool(st.get("busy")) and Time.get_ticks_msec() - t0 < 6000:
		await process_frame
	await _frames(2)


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAILED: " + what)
