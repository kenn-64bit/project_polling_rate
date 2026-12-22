extends SceneTree
## Headless tests for MatchTimer: regulation -> 2x Overdrive -> HP check ->
## Sudden Death Overtime -> Tiebreaker on the real-time clock.
## The clock is stepped by calling _process directly, so no real time passes.
##
## Run: godot --headless --path . -s res://tests/test_match_timer.gd

var _failures: int = 0
var _checks: int = 0
var _timers: Array[MatchTimer] = []


func _initialize() -> void:
	_test_regulation_win()
	_test_overtime_and_tiebreaker()
	_test_tiebreaker_draw()
	_test_tiebreaker_hitch()
	_test_overtime_any_setting()
	_test_ko()
	for t: MatchTimer in _timers:
		t.free()
	print("[test_match_timer] %d checks, %d failed -> %s" % [_checks, _failures, "PASS" if _failures == 0 else "FAIL"])
	quit(0 if _failures == 0 else 1)


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAILED: " + what)


func _make(overtime_any: bool = false) -> MatchTimer:
	var t := MatchTimer.new()
	var w: Array[WizardState] = [WizardState.new(0), WizardState.new(1)]
	t.setup(w, overtime_any)
	t.start()
	_timers.append(t)
	return t


## Steps the clock in 0.1 s ticks; stops early once the match has ended.
func _run(t: MatchTimer, seconds: float) -> void:
	var steps: int = roundi(seconds / 0.1)
	for i: int in steps:
		if t.phase == MatchTimer.Phase.ENDED:
			return
		t._process(0.1)


func _test_regulation_win() -> void:
	var t := _make()
	var ticks: Array[int] = []
	t.final_tick.connect(func(s: int) -> void: ticks.append(s))
	_check(t.phase == MatchTimer.Phase.REGULATION and t.cooldown_mult() == 1.0, "starts in regulation, 1x cooldown")
	_run(t, 59.0)
	_check(t.phase == MatchTimer.Phase.REGULATION, "still regulation at 0:31")
	_run(t, 1.5)
	_check(t.phase == MatchTimer.Phase.OVERDRIVE and t.cooldown_mult() == 2.0, "overdrive at 0:30 with 2x cooldown")
	t.wizards[1].set_hp(90.0)
	_run(t, 31.0)
	_check(t.phase == MatchTimer.Phase.ENDED and t.result.winner == 0, "HP lead wins at 0:00")
	_check(t.result.reason == MatchTimer.REASON_TIME, "reason: time")
	_check(ticks == [10, 9, 8, 7, 6, 5, 4, 3, 2, 1], "final 10 s ticks %s" % [ticks])


func _test_overtime_and_tiebreaker() -> void:
	var t := _make()
	_run(t, 90.5)
	_check(t.phase == MatchTimer.Phase.OVERTIME, "equal HP -> overtime")
	_check(t.is_overtime() and t.cooldown_mult() == 2.0 and not t.casting_locked(), "overtime: 2x cooldown, casting open")
	t.wizards[0].set_hp(50.0)
	t.wizards[1].set_hp(40.0)
	_run(t, 30.5)
	_check(t.phase == MatchTimer.Phase.TIEBREAKER and t.casting_locked(), "tiebreaker locks casting")
	_run(t, 5.0)
	_check(t.phase == MatchTimer.Phase.ENDED and t.result.winner == 0 and t.result.reason == MatchTimer.REASON_TIEBREAKER, "higher HP wins tiebreaker")
	_check(t.wizards[1].hp == 0.0 and t.wizards[0].hp > 0.0, "loser drained to 0 first")


func _test_tiebreaker_draw() -> void:
	var t := _make()
	_run(t, 90.5)
	t.wizards[0].set_hp(30.2)
	t.wizards[1].set_hp(30.9)  # both show 31 HP
	_run(t, 30.5)
	_run(t, 5.0)
	_check(t.phase == MatchTimer.Phase.ENDED and t.result.is_draw(), "equal integer HP = draw")


## A frame hitch that drains more than the HP lead in one step must not turn
## the lead into a Draw.
func _test_tiebreaker_hitch() -> void:
	var t := _make()
	_run(t, 90.5)
	t.wizards[0].set_hp(10.0)
	t.wizards[1].set_hp(9.0)
	_run_until_tiebreaker(t)
	_check(t.phase == MatchTimer.Phase.TIEBREAKER, "hitch: in tiebreaker")
	t._process(1.0)  # 30 HP drained in one frame
	_check(
		t.phase == MatchTimer.Phase.ENDED and t.result.winner == 0 and t.result.reason == MatchTimer.REASON_TIEBREAKER,
		"hitch: 1 HP lead still wins (winner %d)" % (t.result.winner if t.result else -2)
	)
	_check(is_equal_approx(t.wizards[0].hp, 1.0) and t.wizards[1].hp == 0.0, "hitch: winner keeps the 1 HP lead (%.2f)" % t.wizards[0].hp)
	var d := _make()
	_run(d, 90.5)
	d.wizards[0].set_hp(12.0)
	d.wizards[1].set_hp(12.0)
	_run_until_tiebreaker(d)
	d._process(1.0)
	_check(d.phase == MatchTimer.Phase.ENDED and d.result.is_draw(), "hitch: equal HP is still a draw")


## Steps Overtime in small ticks until the Tiebreaker starts (no drain yet).
func _run_until_tiebreaker(t: MatchTimer) -> void:
	for i: int in 10000:
		if t.phase != MatchTimer.Phase.OVERTIME:
			return
		t._process(0.01)


func _test_overtime_any_setting() -> void:
	var t := _make(true)
	t.wizards[1].set_hp(80.0)
	_run(t, 90.5)
	_check(t.phase == MatchTimer.Phase.OVERTIME, "setting: overtime even with an HP lead")


func _test_ko() -> void:
	var t := _make()
	t.wizards[0].set_hp(0.0)
	t.finish_ko()
	_check(t.phase == MatchTimer.Phase.ENDED and t.result.winner == 1 and t.result.reason == MatchTimer.REASON_KO, "KO win")
	var d := _make()
	d.wizards[0].set_hp(0.0)
	d.wizards[1].set_hp(0.0)
	d.finish_ko()
	_check(d.result.is_draw(), "double KO = draw")
