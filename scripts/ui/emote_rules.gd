class_name EmoteRules
extends RefCounted
## Emote rate limit: one emote per `cooldown` seconds per side, so emotes cannot
## be spammed. Pure (no scene tree): the caller passes the current time.

var cooldown: float
var _last_sent: Dictionary = {} # side -> seconds


func _init(p_cooldown: float = HudTheme.EMOTE_COOLDOWN) -> void:
	cooldown = p_cooldown


## True if `side` may send an emote at time `now` (seconds).
func can_send(side: int, now: float) -> bool:
	return not _last_sent.has(side) or now - float(_last_sent[side]) >= cooldown


## Records a send. Returns false (and records nothing) if it is too soon.
func try_send(side: int, now: float) -> bool:
	if not can_send(side, now):
		return false
	_last_sent[side] = now
	return true


## Seconds until `side` may send again (0 when it may).
func wait_left(side: int, now: float) -> float:
	if not _last_sent.has(side):
		return 0.0
	return maxf(0.0, cooldown - (now - float(_last_sent[side])))
