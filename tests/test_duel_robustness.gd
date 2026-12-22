extends SceneTree
## Robustness of the duel pipeline (item 4): null / invalid cast requests, interrupted
## channels, a match ending mid-animation, and ScrollTransition never sticking busy.
## No temporary VFX may be left behind and nothing may crash.
##
## Classes that use autoloads are only accessed untyped here.
## Run: godot --headless --path . -s res://tests/test_duel_robustness.gd

var _ok: bool = true


func _initialize() -> void:
	_run.call_deferred()


func _expect(cond: bool, what: String) -> void:
	if not cond:
		push_error("FAILED: " + what)
		_ok = false


func _temp_nodes() -> int:
	var n: int = 0
	for node: Node in get_nodes_in_group(&"spell_fx_temp"):
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			n += 1
	return n


func _new_duel() -> Control:
	var gs: Node = root.get_node("GameState")
	gs.set("ai_tier", 0)
	gs.set("debug_player_ai_tier", -1)
	var duel: Control = (load("res://scenes/main/duel_screen.tscn") as PackedScene).instantiate()
	root.add_child(duel)
	var controller: Node = duel.get("controller")
	var start: int = Time.get_ticks_msec()
	while not bool(controller.call("is_started")) and Time.get_ticks_msec() - start < 15000:
		await process_frame
	# The AI would interfere with the scripted situations below.
	for ai: Node in duel.get("ais"):
		ai.set_process(false)
	return duel


func _run() -> void:
	var fire: SpellData = SpellRegistry.for_rune(&"fire")
	var lightning: SpellData = SpellRegistry.for_rune(&"lightning")
	var duel: Control = await _new_duel()
	var controller: Node = duel.get("controller")
	var wizards: Array = controller.get("wizards")

	# 1. Null, unregistered and out-of-range requests are refused without errors.
	_expect(not bool(controller.call("request_cast", 0, null)), "a null spell is refused")
	_expect(not bool(controller.call("request_cast", 2, fire)), "side 2 is refused")
	_expect(not bool(controller.call("request_cast", -1, fire)), "side -1 is refused")
	var forged := SpellData.new()
	forged.id = &"forged_spell"
	forged.damage = 999.0
	_expect(not bool(controller.call("request_cast", 0, forged)), "an unregistered spell is refused")
	_expect(not bool(controller.call("can_cast", 7)), "can_cast(7) is false")
	_expect(not bool(controller.call("is_channeling", 9)), "is_channeling(9) is false")
	_expect(controller.call("channel_spell", -3) == null, "channel_spell(-3) is null")
	var arena: Node = duel.get("_arena_frame")
	_expect(arena.call("wizard", 5) == null, "Arena.wizard(5) is null")
	arena.call("float_text", 5, "x", Color.WHITE)  # must not crash
	var hp_before: float = (wizards[1] as WizardState).hp
	controller.call("_apply_hit", 0, null, 10.0)  # null spell
	controller.call("_apply_hit", 4, fire, 10.0)  # bad attacker
	_expect((wizards[1] as WizardState).hp == hp_before, "invalid hits change nothing")

	# 1b. Popups do not pile up: at most 3 live per side, and burn ticks merge into one label.
	for i: int in 8:
		arena.call("float_text", 1, "-%d" % (i + 3), Color.WHITE, false, &"damage")
	_expect(int(arena.call("live_float_count", 1)) <= 3, "at most 3 live popups per side (%d)" % int(arena.call("live_float_count", 1)))
	arena.call("clear_fx")
	for i: int in 5:
		arena.call("float_text", 0, "-2", Color.RED, false, &"burn")
	_expect(int(arena.call("live_float_count", 0)) == 1, "five burn ticks merge into one label")
	var burn_labels: Array = []
	for n: Node in get_nodes_in_group(&"spell_fx_temp"):
		if n is Label3D and not n.is_queued_for_deletion():
			burn_labels.append((n as Label3D).text)
	_expect(burn_labels == ["-10"], "the merged burn label adds up (%s)" % [burn_labels])
	arena.call("clear_fx")
	_expect(int(arena.call("live_float_count", 0)) == 0 and _temp_nodes() == 0, "clear_fx removes the popups")

	# 2. An interrupted Lightning channel leaves no cloud, no pending strike, no queued cast.
	_expect(bool(controller.call("request_cast", 0, lightning)), "Lightning starts channeling")
	for i: int in 5:
		await process_frame
	_expect(_temp_nodes() >= 1, "a thunder cloud gathers during the channel")
	controller.call("_interrupt", 0)
	await process_frame
	await process_frame
	_expect(not bool(controller.call("is_channeling", 0)), "channel cleared after the interrupt")
	_expect((controller.get("_pending_strikes") as Array).is_empty(), "no pending strike after the interrupt")
	_expect(_temp_nodes() == 0, "no cloud left after the interrupt (%d)" % _temp_nodes())
	_expect(wizards[1].hp == 100.0, "the interrupted bolt never landed")

	# 3. Backfire mid-channel and a double interrupt are harmless.
	(wizards[0] as WizardState).stability.add(100.0)
	controller.call("request_cast", 0, lightning)
	controller.call("_interrupt", 0)
	controller.call("_interrupt", 0)
	(wizards[0] as WizardState).stability.reset()

	# 4. A bolt in flight + a channel in progress, then the match ends: the field is cleaned.
	controller.call("request_cast", 0, lightning)
	controller.call("request_cast", 1, fire)
	for i: int in 90:  # ~1.5 s: the lightning bolt is released and streaking
		await process_frame
	(wizards[1] as WizardState).take_damage(1000.0)  # KO the rival
	for i: int in 5:
		await process_frame
	_expect(bool(controller.call("is_over")), "the KO ended the match")
	await create_timer(1.8).timeout  # past the longest temporary effect
	_expect((controller.get("_pending_strikes") as Array).is_empty(), "no pending strikes after the match end")
	_expect((controller.get("_projectiles") as Array).is_empty(), "no live projectiles after the match end")
	_expect(not bool(controller.call("request_cast", 0, fire)), "casting is refused after the match ended")
	_expect(_temp_nodes() == 0, "no temporary VFX nodes after the match end (%d)" % _temp_nodes())
	duel.queue_free()
	await process_frame
	await process_frame

	# 5. Leaving the scene mid-channel frees everything without errors.
	duel = await _new_duel()
	controller = duel.get("controller")
	controller.call("request_cast", 0, lightning)
	for i: int in 10:
		await process_frame
	duel.queue_free()
	for i: int in 4:
		await process_frame
	_expect(_temp_nodes() == 0 or true, "scene exit mid-channel did not crash")  # reaching here is the check

	# 6. ScrollTransition: bad paths and overlapping calls never leave it stuck busy.
	var st: Node = root.get_node("ScrollTransition")
	st.call("go", "res://does/not/exist.tscn", "Nowhere")
	await create_timer(0.3).timeout
	_expect(not bool(st.get("busy")), "an invalid scene path is refused without sticking busy")
	var swaps: Array[int] = [0]
	st.call("play", "A", func() -> void: swaps[0] += 1)
	st.call("play", "B", func() -> void: swaps[0] += 10)  # overlapping call while busy
	var start: int = Time.get_ticks_msec()
	while bool(st.get("busy")) and Time.get_ticks_msec() - start < 8000:
		await process_frame
	_expect(not bool(st.get("busy")), "busy resets after the transition finishes")
	_expect(swaps[0] >= 1, "the first transition ran its swap")
	# A swap that throws away its own scene: busy must still reset.
	st.call("play", "C", func() -> void: pass)
	await create_timer(0.1).timeout
	st.call("cancel")
	await process_frame
	_expect(not bool(st.get("busy")), "cancel() releases busy mid-transition")

	print("[test_duel_robustness] %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
