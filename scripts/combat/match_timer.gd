class_name MatchTimer
extends Node
## Match clock (CLAUDE.md section 7), modeled on Clash Royale.
##
## 3:00 regulation, 2x Overdrive in the last 1:00, HP check at 0:00, 1:00
## Sudden Death Overtime, then the Tiebreaker.
##
## Tiebreaker: casting is locked and both HP values drain at the same flat rate
## until the lower one hits 0. Equal integer HP drains both to 0 together: a Draw.

signal phase_changed(phase: Phase)
## Seconds left in the current timed phase.
signal time_changed(seconds_left: float)
## Each whole second of the final 10 seconds of regulation or overtime.
signal final_tick(seconds_left: int)
signal ended(result: Result)

enum Phase { PRE_MATCH, REGULATION, OVERDRIVE, OVERTIME, TIEBREAKER, ENDED }

const REGULATION_SECONDS: float = 180.0
const OVERDRIVE_AT_SECONDS: float = 60.0
const OVERTIME_SECONDS: float = 60.0
const FINAL_COUNTDOWN: int = 10
## HP per second drained from both wizards in the Tiebreaker.
const TIEBREAKER_DRAIN: float = 30.0

const REASON_KO: StringName = &"ko"
const REASON_TIME: StringName = &"time"
const REASON_TIEBREAKER: StringName = &"tiebreaker"
## LAN 1v1 only: the other phone dropped, or its player left.
const REASON_DISCONNECT: StringName = &"disconnect"
const REASON_FORFEIT: StringName = &"forfeit"


class Result extends RefCounted:
	## Winning side, or -1 for a draw.
	var winner: int = -1
	var reason: StringName = &""
	var duration: float = 0.0

	func is_draw() -> bool:
		return winner < 0


## "Overtime on any unfinished match": overtime even with an HP lead at 0:00.
var overtime_on_any_unfinished: bool = false
var wizards: Array[WizardState] = []
var phase: Phase = Phase.PRE_MATCH
var seconds_left: float = REGULATION_SECONDS
var elapsed: float = 0.0
var result: Result = null
var _last_whole_second: int = -1


func setup(p_wizards: Array[WizardState], overtime_any: bool) -> void:
	wizards = p_wizards
	overtime_on_any_unfinished = overtime_any
	phase = Phase.PRE_MATCH
	seconds_left = REGULATION_SECONDS
	elapsed = 0.0
	result = null


func start() -> void:
	_set_phase(Phase.REGULATION)
	time_changed.emit(seconds_left)


func is_running() -> bool:
	return phase == Phase.REGULATION or phase == Phase.OVERDRIVE or phase == Phase.OVERTIME


## Stability cools twice as fast in Overdrive and Overtime.
func cooldown_mult() -> float:
	return 2.0 if (phase == Phase.OVERDRIVE or phase == Phase.OVERTIME) else 1.0


func is_overtime() -> bool:
	return phase == Phase.OVERTIME


func casting_locked() -> bool:
	return not is_running()


func _process(delta: float) -> void:
	if phase == Phase.TIEBREAKER:
		_drain_tiebreaker(delta)
		return
	if not is_running():
		return
	elapsed += delta
	seconds_left = maxf(seconds_left - delta, 0.0)
	time_changed.emit(seconds_left)
	var whole: int = ceili(seconds_left)
	if whole != _last_whole_second:
		_last_whole_second = whole
		if whole <= FINAL_COUNTDOWN and whole > 0:
			final_tick.emit(whole)
	if phase == Phase.REGULATION and seconds_left <= OVERDRIVE_AT_SECONDS:
		_set_phase(Phase.OVERDRIVE)
	if seconds_left <= 0.0:
		_on_clock_zero()


## A wizard was knocked out (or both, on the same frame).
func finish_ko() -> void:
	if phase == Phase.ENDED:
		return
	var a: bool = wizards[0].is_alive()
	var b: bool = wizards[1].is_alive()
	_finish(-1 if a == b else (0 if a else 1), REASON_KO)


## Ends the match now with `winner` (LAN: disconnect / forfeit), through the
## normal result pipeline. Ignored once ended.
func finish_forced(winner: int, reason: StringName) -> void:
	if phase == Phase.ENDED:
		return
	_finish(winner, reason)


func _on_clock_zero() -> void:
	if phase == Phase.OVERTIME:
		# Snap to the shown integer HP, so equal displayed HP drains to a Draw.
		for w: WizardState in wizards:
			w.set_hp(float(w.hp_int()))
		_set_phase(Phase.TIEBREAKER)
		return
	var hp0: int = wizards[0].hp_int()
	var hp1: int = wizards[1].hp_int()
	if hp0 != hp1 and not overtime_on_any_unfinished:
		_finish(0 if hp0 > hp1 else 1, REASON_TIME)
		return
	seconds_left = OVERTIME_SECONDS
	_last_whole_second = -1
	_set_phase(Phase.OVERTIME)
	time_changed.emit(seconds_left)


func _drain_tiebreaker(delta: float) -> void:
	var before0: float = wizards[0].hp
	var before1: float = wizards[1].hp
	var amount: float = TIEBREAKER_DRAIN * delta
	for w: WizardState in wizards:
		w.set_hp(w.hp - amount)
	var a: bool = wizards[0].is_alive()
	var b: bool = wizards[1].is_alive()
	if a and b:
		return
	if a or b:
		_finish(0 if a else 1, REASON_TIEBREAKER)
		return
	# Both hit 0 on one frame (a frame hitch drained more than the lead): the
	# higher HP before the drain still wins, keeping the lead it had left.
	if is_equal_approx(before0, before1):
		_finish(-1, REASON_TIEBREAKER)
		return
	var winner: int = 0 if before0 > before1 else 1
	wizards[winner].set_hp(absf(before0 - before1))
	_finish(winner, REASON_TIEBREAKER)


func _finish(winner: int, reason: StringName) -> void:
	result = Result.new()
	result.winner = winner
	result.reason = reason
	result.duration = elapsed
	_set_phase(Phase.ENDED)
	ended.emit(result)


func _set_phase(p: Phase) -> void:
	if phase == p:
		return
	phase = p
	phase_changed.emit(p)
