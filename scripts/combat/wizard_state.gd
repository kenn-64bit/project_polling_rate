class_name WizardState
extends RefCounted
## Combat state of one wizard: HP, Arcane Stability, Echo Decay, timed statuses
## and the active barrier. Side 0 = player (bottom), side 1 = AI rival (top).
## Pure data plus small helpers; DuelController drives it.

signal hp_changed(hp: float, change: float)
signal statuses_changed()
## spell is null when the barrier goes down.
signal barrier_changed(spell: SpellData)
## The barrier ran out on its own (not dropped by a shield break or a reset).
signal barrier_expired()

const MAX_HP: float = CombatRules.MAX_HP

const BURNED: StringName = &"burned"
const SOAKED: StringName = &"soaked"
const STAGGERED: StringName = &"staggered"
## Display-only tag while a barrier is up (not a timed status).
const SHIELDED: StringName = &"shielded"

var side: int = 0
var hp: float = MAX_HP
var stability := StabilitySystem.new()
var echo := EchoDecay.new()
## status id -> seconds left
var statuses: Dictionary = {}
var barrier: SpellData = null
var barrier_left: float = 0.0
## Seconds since the barrier went up (Perfect Parry window).
var barrier_age: float = 0.0


func _init(p_side: int = 0) -> void:
	side = p_side


func is_alive() -> bool:
	return hp > 0.0


## HP as the integer shown on screen (used for time-out and tiebreaker checks).
func hp_int() -> int:
	return ceili(hp)


func set_hp(value: float) -> void:
	var old: float = hp
	hp = clampf(value, 0.0, MAX_HP)
	if not is_equal_approx(old, hp):
		hp_changed.emit(hp, hp - old)


func take_damage(amount: float) -> void:
	if amount > 0.0:
		set_hp(hp - amount)


func has_status(id: StringName) -> bool:
	return statuses.has(id)


func add_status(id: StringName, duration: float) -> void:
	if duration <= 0.0:
		return
	statuses[id] = maxf(float(statuses.get(id, 0.0)), duration)
	statuses_changed.emit()


func remove_status(id: StringName) -> void:
	if statuses.erase(id):
		statuses_changed.emit()


## Staggered wizards cannot start a cast.
func is_cast_locked() -> bool:
	return has_status(STAGGERED)


func raise_barrier(spell: SpellData, duration: float) -> void:
	barrier = spell
	barrier_left = duration
	barrier_age = 0.0
	barrier_changed.emit(spell)


func drop_barrier() -> void:
	if barrier == null:
		return
	barrier = null
	barrier_left = 0.0
	barrier_changed.emit(null)


func has_barrier() -> bool:
	return barrier != null


## Statuses plus the display-only SHIELDED tag, for the billboard icons.
func display_statuses() -> Dictionary:
	var out: Dictionary = statuses.duplicate()
	if barrier != null:
		out[SHIELDED] = barrier_left
	return out


## Advances statuses and the barrier by delta seconds.
func tick(delta: float) -> void:
	if not statuses.is_empty():
		var expired: Array[StringName] = []
		for id: StringName in statuses.keys():
			var left: float = float(statuses[id]) - delta
			if left <= 0.0:
				expired.append(id)
			else:
				statuses[id] = left
		for id: StringName in expired:
			statuses.erase(id)
		if not expired.is_empty():
			statuses_changed.emit()
	if barrier != null:
		barrier_age += delta
		barrier_left -= delta
		if barrier_left <= 0.0:
			drop_barrier()
			barrier_expired.emit()


func reset() -> void:
	set_hp(MAX_HP)
	stability.reset()
	echo.reset()
	statuses.clear()
	statuses_changed.emit()
	drop_barrier()
