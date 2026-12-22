class_name EchoDecay
extends RefCounted
## Echo Decay (CLAUDE.md section 5B): casting the same spell back to back
## weakens it: 100% -> 60% -> 30% -> 10%. Any different spell resets the streak.
## Keys are spell ids (one spell per rune).

const HISTORY_SIZE: int = 3
const MULTIPLIERS: Array[float] = [1.0, 0.6, 0.3, 0.1]
## Instability surcharge by consecutive repeats: spamming one rune overloads the
## caster fast (Earth 45 -> 56 -> 72 -> 90), so a 1-damage spam loop is unviable.
const COST_MULTIPLIERS: Array[float] = [1.0, 1.25, 1.6, 2.0]

## Last HISTORY_SIZE spell ids cast, oldest first.
var history: Array[StringName] = []
## How many times in a row the newest id in history was cast.
var streak: int = 0


## Power multiplier the next cast of `id` would get.
func multiplier_for(id: StringName) -> float:
	return MULTIPLIERS[mini(repeats_of(id), MULTIPLIERS.size() - 1)]


## How many times in a row `id` was just cast (0 = a fresh spell).
func repeats_of(id: StringName) -> int:
	return streak if (not history.is_empty() and history.back() == id) else 0


## Instability multiplier the next cast of `id` pays.
func cost_multiplier_for(id: StringName) -> float:
	return COST_MULTIPLIERS[mini(repeats_of(id), COST_MULTIPLIERS.size() - 1)]


## Records a cast. Call after multiplier_for.
func register(id: StringName) -> void:
	if not history.is_empty() and history.back() == id:
		streak += 1
	else:
		streak = 1
	history.append(id)
	while history.size() > HISTORY_SIZE:
		history.pop_front()


func reset() -> void:
	history.clear()
	streak = 0
