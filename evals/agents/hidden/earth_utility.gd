extends SceneTree
## Hidden acceptance test (never shown to the agent): spammed Earth loses its stagger on the 3rd cast
## and the 4th attack in a row backfires. Drives the real duel through DuelController.request_cast.

var _ok: bool = true


func _initialize() -> void:
	_run.call_deferred()


func _fail(what: String) -> void:
	push_error("FAILED: " + what)
	_ok = false


func _run() -> void:
	var gs: Node = root.get_node("GameState")
	gs.set("ai_tier", 0)
	gs.set("debug_player_ai_tier", -1)
	var duel: Control = (load("res://scenes/main/duel_screen.tscn") as PackedScene).instantiate()
	root.add_child(duel)
	var controller: Node = duel.get("controller")
	while not bool(controller.call("is_started")):
		await process_frame
	for ai: Node in duel.get("ais"):
		ai.set_process(false)
	var earth: SpellData = SpellRegistry.for_rune(&"earth")
	var me: WizardState = controller.get("wizards")[0]
	var rival: WizardState = controller.get("wizards")[1]
	var staggered: Array[bool] = []
	for i: int in 3:
		me.stability.reset()
		rival.statuses.clear()
		rival.set_hp(100.0)
		controller.call("request_cast", 0, earth)
		var waited: float = 0.0
		while rival.hp >= 100.0 and waited < 6.0:
			await create_timer(0.1).timeout
			waited += 0.1
		staggered.append(rival.has_status(&"staggered"))
	if staggered != [true, true, false]:
		_fail("Earth casts 1-3 should stagger [true, true, false], got %s" % [staggered])
	me.stability.reset()
	var before: int = int((controller.get("stats") as Array)[0]["backfires"])
	controller.call("request_cast", 0, earth)
	await create_timer(0.3).timeout
	if int((controller.get("stats") as Array)[0]["backfires"]) != before + 1:
		_fail("the 4th Earth in a row should backfire")
	print("[hidden earth_utility] %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
