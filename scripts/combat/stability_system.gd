class_name StabilitySystem
extends RefCounted
## Arcane Stability (CLAUDE.md section 5A): one meter per wizard.
## 0..69 Focused, 70..94 Unstable (Red Zone), 95..100 Backfire.
## Casts add instability; it cools continuously (14%/s, x2 in Overdrive and
## Overtime).

signal changed(value: float, zone: Zone)
signal zone_changed(zone: Zone)

enum Zone { FOCUSED, UNSTABLE, BACKFIRE }

const MAX_VALUE: float = 100.0
const UNSTABLE_AT: float = 70.0
const BACKFIRE_AT: float = 95.0
const DECAY_PER_SECOND: float = 14.0
const BACKFIRE_RESET: float = 50.0
const PERFECT_PARRY_DRAIN: float = 25.0

var value: float = 0.0
var _zone: Zone = Zone.FOCUSED


static func zone_for(v: float) -> Zone:
	if v >= BACKFIRE_AT:
		return Zone.BACKFIRE
	if v >= UNSTABLE_AT:
		return Zone.UNSTABLE
	return Zone.FOCUSED


static func zone_name(z: Zone) -> String:
	match z:
		Zone.UNSTABLE:
			return "Unstable"
		Zone.BACKFIRE:
			return "OVERLOAD"
	return "Focused"


func zone() -> Zone:
	return _zone


## Continuous cooldown. rate_mult is 2 during Overdrive and Overtime.
func tick(delta: float, rate_mult: float = 1.0) -> void:
	if value > 0.0:
		_set_value(value - DECAY_PER_SECOND * rate_mult * delta)


func add(amount: float) -> void:
	_set_value(value + amount)


func drain(amount: float) -> void:
	_set_value(value - amount)


func backfire_reset() -> void:
	_set_value(BACKFIRE_RESET)


func reset() -> void:
	_set_value(0.0)


## Mirrors a value from elsewhere (LAN client snapshots): keeps the zone in
## step with the value, without emitting signals or running game effects.
func sync_value(v: float) -> void:
	value = clampf(v, 0.0, MAX_VALUE)
	_zone = zone_for(value)


func _set_value(v: float) -> void:
	value = clampf(v, 0.0, MAX_VALUE)
	var z: Zone = zone_for(value)
	if z != _zone:
		_zone = z
		zone_changed.emit(z)
	changed.emit(value, _zone)
