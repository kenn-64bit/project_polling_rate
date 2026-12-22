extends SceneTree
## End-to-end headless simulation of a real duel through the real duel screen:
## an Apprentice AI plays the bottom wizard against an Archmage, at
## Engine.time_scale 8, until the match ends (KO, time, or tiebreaker). Then the
## result card must appear.
## Before that, defense checks on a live Archmage AI: a planned parry that is due
## preempts an attack still being drawn, no attack starts that would overlap a
## planned parry, and an interrupted enemy channel cancels the planned parry.
##
## Every frame checks HP and instability stay in bounds. Fails on a timeout.
##
## Classes that use autoloads (DuelController, ResultOverlay, ...)
## are only accessed untyped here: naming them in a -s script would compile them
## before the autoloads exist.
## Run: godot --headless --path . -s res://tests/test_ai_sim.gd

const TIME_SCALE: float = 8.0
## Real seconds before a match counts as stuck.
const REAL_TIMEOUT: float = 120.0
## Real seconds to wait for the result card after the match ends.
const RESULT_TIMEOUT: float = 4.0

var _ok: bool = true
var _ended: Object = null
var _events: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var bus: Node = root.get_node("EventBus")
	bus.connect("match_ended", func(r: Object) -> void: _ended = r)
	for sig: String in ["spell_cast", "parried", "backfired", "projectiles_clashed", "channel_interrupted", "wizard_damaged"]:
		bus.connect(sig, _count.bind(sig).unbind(_arg_count(bus, sig)))
	_variety_checks()
	await _defense_checks()
	Engine.time_scale = TIME_SCALE

	await _solo_match()

	Engine.time_scale = 1.0
	print("[test_ai_sim] %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)


## Deterministic spell-choice simulation: 3 seeds x 300 decisions per tier with an evolving
## Echo history, foe statuses and instability. Higher tiers must repeat less and vary more.
const SIM_SEEDS: Array[int] = [11, 22, 33]
const SIM_STEPS: int = 300


func _simulate(tier: int) -> Dictionary:
	var repeats: int = 0
	var transitions: int = 0
	var window_distinct: float = 0.0
	var windows: int = 0
	var entropy_sum: float = 0.0
	var aegis: SpellData = SpellRegistry.for_rune(&"aegis")
	for seed_value: int in SIM_SEEDS:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var me := WizardState.new(1)
		var foe := WizardState.new(0)
		var favourite: StringName = AiPolicy.ATTACK_RUNES[rng.randi_range(0, 3)]
		var seq: Array[StringName] = []
		var counts: Dictionary = {}
		for i: int in SIM_STEPS:
			foe.statuses.clear()
			foe.barrier = null
			if rng.randf() < 0.25:
				foe.add_status(WizardState.SOAKED, 3.0)
			if rng.randf() < 0.25:
				foe.add_status(WizardState.BURNED, 3.0)
			if rng.randf() < 0.1:
				foe.raise_barrier(aegis, 1.0)
			me.stability.reset()
			me.stability.add(rng.randf_range(0.0, 40.0))
			var spell: SpellData = AiPolicy.choose(tier, me, foe, rng, favourite, 0)
			me.echo.register(spell.id)
			seq.append(spell.id)
			counts[spell.id] = int(counts.get(spell.id, 0)) + 1
		for i: int in range(1, seq.size()):
			transitions += 1
			if seq[i] == seq[i - 1]:
				repeats += 1
		for i: int in range(0, seq.size() - 3):
			var seen: Dictionary = {}
			for k: int in 4:
				seen[seq[i + k]] = true
			window_distinct += float(seen.size())
			windows += 1
		# Shannon entropy of this run's spell mix (a per-seed average: each Apprentice has its own favourite).
		var entropy: float = 0.0
		for id: Variant in counts:
			var p: float = float(counts[id]) / float(SIM_STEPS)
			entropy -= p * log(p) / log(2.0)
		entropy_sum += entropy
	return {"repeat_rate": float(repeats) / float(transitions), "distinct": window_distinct / float(windows), "entropy": entropy_sum / float(SIM_SEEDS.size())}


func _variety_checks() -> void:
	var r: Array[Dictionary] = [_simulate(0), _simulate(1), _simulate(2)]
	for t: int in 3:
		print("[test_ai_sim] tier %d: repeat %.3f  distinct/4 %.2f  entropy %.3f bits" % [t, r[t]["repeat_rate"], r[t]["distinct"], r[t]["entropy"]])
	_expect(
		float(r[0]["repeat_rate"]) > float(r[1]["repeat_rate"]) and float(r[1]["repeat_rate"]) >= float(r[2]["repeat_rate"]),
		"consecutive-repeat rate falls Apprentice > Adept >= Archmage"
	)
	_expect(float(r[2]["repeat_rate"]) < 0.05, "Archmage almost never repeats back to back")
	_expect(float(r[0]["repeat_rate"]) > 0.15, "Apprentice stays casual (still repeats now and then)")
	_expect(
		float(r[0]["distinct"]) < float(r[1]["distinct"]) and float(r[1]["distinct"]) < float(r[2]["distinct"]) + 0.001,
		"distinct spells per 4 casts rise with the tier"
	)
	_expect(float(r[2]["distinct"]) > 3.4, "Archmage uses 3.4+ different spells in every 4 casts")
	# Entropy alone is a weak signal: the Apprentice picks near-uniformly (about 1.92 of 2.0 bits), so the real
	# separation is in repeats and distinct spells per window. Still: Archmage is the most varied, and Adept
	# never collapses onto a few spells.
	_expect(
		float(r[2]["entropy"]) > float(r[0]["entropy"]) + 0.04 and float(r[2]["entropy"]) > float(r[1]["entropy"]), "Archmage has the highest spell entropy"
	)
	_expect(float(r[1]["entropy"]) > float(r[0]["entropy"]) - 0.05, "Adept's spell mix stays as varied as the Apprentice's")
	# Reactions: a Soaked foe draws Lightning from the Archmage far more than from the Apprentice.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var foe := WizardState.new(0)
	foe.add_status(WizardState.SOAKED, 3.0)
	var arch_zaps: int = 0
	for i: int in 100:
		var me := WizardState.new(1)
		me.echo.register(&"water")
		if AiPolicy.choose(2, me, foe, rng, &"", 0).rune == &"lightning":
			arch_zaps += 1
	_expect(arch_zaps >= 70, "Archmage follows Water with Lightning on a Soaked foe (%d / 100)" % arch_zaps)


func _arg_count(obj: Object, sig: String) -> int:
	for s: Dictionary in obj.get_signal_list():
		if s["name"] == sig:
			return (s["args"] as Array).size()
	return 0


func _count(sig: String) -> void:
	_events[sig] = int(_events.get(sig, 0)) + 1


func _defense_checks() -> void:
	var gs: Node = root.get_node("GameState")
	var bus: Node = root.get_node("EventBus")
	gs.set("ai_tier", 2)
	gs.set("debug_player_ai_tier", -1)
	var duel: Control = (load("res://scenes/main/duel_screen.tscn") as PackedScene).instantiate()
	root.add_child(duel)
	var controller: Node = duel.get("controller")
	var start: int = Time.get_ticks_msec()
	while not bool(controller.call("is_started")) and Time.get_ticks_msec() - start < 10000:
		await process_frame
	var ai: Node = (duel.get("ais") as Array)[0]
	var rival: WizardState = gs.call("wizard", 1)
	var aegis: SpellData = SpellRegistry.for_rune(&"aegis")
	var fire: SpellData = SpellRegistry.for_rune(&"fire")

	# A due planned parry replaces an attack that is still being drawn.
	_reset_rival(controller, rival)
	ai.set("_drawing", fire)
	ai.set("_draw_left", 5.0)
	ai.set("_planned_defense", aegis)
	ai.set("_defend_start_at", float(ai.get("_clock")))
	await process_frame
	var drawing: SpellData = ai.get("_drawing")
	print("[test_ai_sim] due parry while drawing Fire -> drawing %s" % (drawing.id if drawing else &"nothing"))
	_expect(drawing == aegis and ai.get("_planned_defense") == null, "a due planned parry preempts the attack draw")

	# With the parry far away, the AI still attacks in between...
	_reset_rival(controller, rival)
	ai.set("_drawing", null)
	ai.set("_think_left", 0.0)
	ai.set("_planned_defense", aegis)
	ai.set("_defend_start_at", float(ai.get("_clock")) + 10.0)
	await process_frame
	drawing = ai.get("_drawing")
	_expect(drawing != null and drawing.is_attack(), "attacks while a planned parry is far away")
	# ...but never starts an attack that would still be running when it is due.
	_reset_rival(controller, rival)
	ai.set("_drawing", null)
	ai.set("_think_left", 0.0)
	ai.set("_defend_start_at", float(ai.get("_clock")) + 0.3)
	await process_frame
	drawing = ai.get("_drawing")
	print("[test_ai_sim] parry due in 0.3 s -> drawing %s" % (drawing.id if drawing else &"nothing"))
	_expect(drawing == null or not drawing.is_attack(), "no attack overlapping a planned parry")

	# An interrupted enemy channel cancels the parry planned for it.
	ai.set("_planned_defense", aegis)
	ai.set("_defend_start_at", float(ai.get("_clock")) + 10.0)
	bus.emit_signal("channel_interrupted", 1)
	_expect(ai.get("_planned_defense") == aegis, "own interrupt keeps the planned parry")
	bus.emit_signal("channel_interrupted", 0)
	_expect(ai.get("_planned_defense") == null, "enemy interrupt cancels the planned parry")

	duel.queue_free()
	await process_frame
	await process_frame


## Rival ready to act: calm meter, not channeling, nothing queued.
func _reset_rival(controller: Node, rival: WizardState) -> void:
	rival.stability.reset()
	rival.statuses.clear()
	(controller.get("_channels") as Array)[1] = {}
	(controller.get("_queued") as Array)[1] = null


func _expect(cond: bool, what: String) -> void:
	if not cond:
		push_error("FAILED: " + what)
		_ok = false


func _solo_match() -> void:
	var gs: Node = root.get_node("GameState")
	gs.set("ai_tier", 2)
	gs.set("debug_player_ai_tier", 0)
	_ended = null
	_events.clear()
	var duel: Control = (load("res://scenes/main/duel_screen.tscn") as PackedScene).instantiate()
	root.add_child(duel)
	var start: int = Time.get_ticks_msec()
	while _ended == null and Time.get_ticks_msec() - start < REAL_TIMEOUT * 1000.0:
		_check_bounds(gs)
		await process_frame
	var controller: Object = duel.get("controller")
	if _ended == null:
		push_error("Solo match did not finish in %d s (phase %d)" % [REAL_TIMEOUT, controller.get("timer").get("phase")])
		_ok = false
	else:
		var w: Array = controller.get("wizards")
		print(
			(
				"[test_ai_sim] solo: winner %d by %s after %.1f s match time  hp %d / %d"
				% [_ended.get("winner"), _ended.get("reason"), _ended.get("duration"), (w[0] as WizardState).hp_int(), (w[1] as WizardState).hp_int()]
			)
		)
		print("[test_ai_sim] solo events: %s" % [_events])
		print("[test_ai_sim] solo stats: %s" % [controller.get("stats")])
		if int(_events.get("spell_cast", 0)) < 10:
			push_error("Too few casts in an AI vs AI match")
			_ok = false
		var overlay: Control = duel.get_node("Overlays/ResultOverlay")
		var wait_start: int = Time.get_ticks_msec()
		while not overlay.visible and Time.get_ticks_msec() - wait_start < RESULT_TIMEOUT * 1000.0:
			await process_frame
		if not overlay.visible:
			push_error("Result card did not appear after the match ended")
			_ok = false
		else:
			print("[test_ai_sim] result card: %s" % (overlay.get("_title") as Label).text)
	duel.queue_free()
	gs.set("debug_player_ai_tier", -1)
	await process_frame


func _check_bounds(gs: Node) -> void:
	var wizards: Array = gs.get("wizards")
	for w: WizardState in wizards:
		if w.hp < 0.0 or w.hp > WizardState.MAX_HP or w.stability.value < 0.0 or w.stability.value > 100.0:
			push_error("Out of bounds: side %d hp %.2f instability %.2f" % [w.side, w.hp, w.stability.value])
			_ok = false
