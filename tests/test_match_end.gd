extends SceneTree
## Regression test: the result screen must appear when a duel ends.
##
## Loads the real duel screen with a human player, waits for the countdown, then
## ends the match four ways (rival KO, player KO, time-out with an HP lead, and
## a player burned out on the frame their Lightning would release). Each time:
## the match is recorded in the profile before the result card shows, the card
## becomes visible with the right title, the drawing pad stops taking input, and
## the pause menu stays closed. Also checks the end-of-match jingle choice.
## The real profile is restored at the end.
##
## Classes that use autoloads (DuelController, ResultOverlay, ...) are only
## accessed untyped here: naming them in a -s script would compile them before
## the autoloads exist.
## Run: godot --headless --path . -s res://tests/test_match_end.gd

const COUNTDOWN_WAIT: float = 3.4
const OVERLAY_TIMEOUT: float = 3.5
## Well inside the 1.6 s KO beat before the result card.
const RECORD_WAIT: float = 0.3

var _ok: bool = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var gs: Node = root.get_node("GameState")
	var save_manager: Node = root.get_node("SaveManager")
	var saved_profile: Dictionary = (save_manager.get("profile") as ProfileData).to_dict()
	_check_jingles()
	gs.set("debug_player_ai_tier", -1)
	gs.set("ai_tier", 0)
	await _case("rival KO", "VICTORY", func(duel: Node) -> void: (gs.call("wizard", 1) as WizardState).take_damage(999.0))
	await _case("player KO", "DEFEAT", func(duel: Node) -> void: (gs.call("wizard", 0) as WizardState).take_damage(999.0))
	await _case(
		"time-out with HP lead",
		"VICTORY",
		func(duel: Node) -> void:
			(gs.call("wizard", 1) as WizardState).take_damage(10.0)
			var timer: Node = duel.get("controller").get("timer")
			timer.set("seconds_left", 0.05)
	)
	# Burn takes the player's last HP on the same frame their Lightning channel
	# completes: the dead wizard must not release it (it would KO the rival too
	# and turn a defeat into a Draw).
	await _case(
		"burn KO before release",
		"DEFEAT",
		func(duel: Node) -> void:
			for ai: Node in duel.get("ais"):
				ai.set_process(false)
			var player: WizardState = gs.call("wizard", 0)
			var rival: WizardState = gs.call("wizard", 1)
			rival.set_hp(1.0)
			player.set_hp(0.01)
			player.add_status(WizardState.BURNED, 3.0)
			var channels: Array = duel.get("controller").get("_channels")
			channels[0] = {"spell": SpellRegistry.for_rune(&"lightning"), "left": 0.0, "power": 1.0, "speed": 1.0}
	)
	if not (gs.call("wizard", 1) as WizardState).is_alive():
		_fail("burn KO before release: the burned-out wizard's Lightning still hit the rival")

	await _lightning_after_tiebreaker()

	save_manager.set("profile", ProfileData.from_dict(saved_profile))
	save_manager.call("save")
	print("[test_match_end] %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)


func _case(label: String, expected_title: String, end_match: Callable) -> void:
	var duel: Control = (load("res://scenes/main/duel_screen.tscn") as PackedScene).instantiate()
	root.add_child(duel)
	await create_timer(COUNTDOWN_WAIT).timeout
	var controller: Node = duel.get("controller")
	if not bool(controller.call("is_started")):
		_fail("%s: the duel did not start after the countdown" % label)
	var save_manager: Node = root.get_node("SaveManager")
	var played_before: int = (save_manager.get("profile") as ProfileData).matches_played
	end_match.call(duel)
	var overlay: Control = duel.find_child("ResultOverlay", true, false)
	# The match is recorded right away, not after the KO beat.
	await create_timer(RECORD_WAIT).timeout
	var played_now: int = (save_manager.get("profile") as ProfileData).matches_played
	if played_now != played_before + 1:
		_fail("%s: match not recorded %.1f s after it ended (%d -> %d)" % [label, RECORD_WAIT, played_before, played_now])
	if overlay.visible:
		_fail("%s: expected the record check to run before the result card" % label)
	var start: int = Time.get_ticks_msec()
	while not overlay.visible and Time.get_ticks_msec() - start < OVERLAY_TIMEOUT * 1000.0:
		await process_frame
	var title: String = ""
	var title_label: Label = overlay.get("_title")
	if title_label:
		title = title_label.text
	print("[test_match_end] %s: over=%s overlay visible=%s title=%s paused=%s" % [label, controller.call("is_over"), overlay.visible, title, paused])
	if not overlay.visible:
		_fail("%s: the result overlay did not appear" % label)
	elif not title.begins_with(expected_title):
		_fail("%s: title %s, expected %s" % [label, title, expected_title])
	# The card shows the star goals, not the old spells-used stats board.
	if overlay.get("_table") != null or overlay.get("_goals") == null:
		_fail("%s: the result card still has the stats table or lacks the star goals" % label)
	elif (overlay.call("goal_rows") as Array).size() != 3:
		_fail("%s: the result card should list 3 star goals" % label)
	var lit: int = 0
	for star: Object in overlay.get("_stars"):
		lit += 1 if bool(star.get("lit")) else 0
	var won: bool = title.begins_with("VICTORY")
	var goals_met: int = 0
	for g: Dictionary in overlay.call("goal_rows"):
		goals_met += 1 if bool(g["met"]) else 0
	if lit != goals_met or (not won and lit != 0) or (won and lit < 1):
		_fail("%s: %d lit stars vs %d goals met (title %s)" % [label, lit, goals_met, title])
	var pad: Node = duel.find_child("StrokeLayer", true, false)
	if pad == null or bool(pad.call("is_enabled")):
		_fail("%s: the stroke layer still takes input after the match" % label)
	duel.call("_open_pause")
	if paused:
		_fail("%s: the pause menu opened after the match ended" % label)
	paused = false
	duel.queue_free()
	await process_frame
	await process_frame


## A Lightning bolt released just before the Tiebreaker must not land in it
## (casting is locked there; the pending strike is cancelled).
func _lightning_after_tiebreaker() -> void:
	var gs: Node = root.get_node("GameState")
	var duel: Control = (load("res://scenes/main/duel_screen.tscn") as PackedScene).instantiate()
	root.add_child(duel)
	await create_timer(COUNTDOWN_WAIT).timeout
	for ai: Node in duel.get("ais"):
		ai.set_process(false)
	var controller: Node = duel.get("controller")
	var player: WizardState = gs.call("wizard", 0)
	var rival: WizardState = gs.call("wizard", 1)
	player.set_hp(50.0)
	rival.set_hp(50.0)
	var strikes: Array = controller.get("_pending_strikes")
	strikes.append({"side": 0, "spell": SpellRegistry.for_rune(&"lightning"), "dmg": 20.0, "left": 0.2})
	var timer: Node = controller.get("timer")
	timer.call("_set_phase", MatchTimer.Phase.TIEBREAKER)
	if not (controller.get("_pending_strikes") as Array).is_empty():
		_fail("lightning: pending strikes not cancelled when the Tiebreaker began")
	await create_timer(0.5).timeout
	if not is_equal_approx(player.hp, rival.hp):
		_fail("lightning: a strike landed in the Tiebreaker (player %.1f, rival %.1f)" % [player.hp, rival.hp])
	else:
		print("[test_match_end] lightning after tiebreaker: cancelled")
	paused = false
	duel.queue_free()
	await process_frame
	await process_frame


## A Draw gets its own jingle, not the defeat one.
func _check_jingles() -> void:
	var audio: Node = root.get_node("AudioManager")
	var expected: Dictionary = {-1: &"draw", 0: &"win", 1: &"lose"}
	for winner: int in expected:
		var r := MatchTimer.Result.new()
		r.winner = winner
		var got: StringName = audio.call("jingle_for", r)
		print("[test_match_end] jingle for winner %d: %s" % [winner, got])
		if got != expected[winner]:
			_fail("jingle for winner %d is %s, expected %s" % [winner, got, expected[winner]])


func _fail(message: String) -> void:
	push_error(message)
	_ok = false
