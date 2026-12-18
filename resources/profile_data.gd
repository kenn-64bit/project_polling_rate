class_name ProfileData
extends Resource
## Everything saved on the device (user://profile.json, see SaveManager):
## settings, lifetime stats, per-tier AI records and recent match history.
## Saved as plain JSON through to_dict() / from_dict(). Keys from earlier builds
## (discovered_weaves, weaves_cast, pvp_matches) are ignored when loading.

const HISTORY_LIMIT: int = 20

@export_group("Settings")
@export var overtime_on_any_unfinished: bool = false
@export var haptics_enabled: bool = true
@export_range(0.0, 1.0) var sfx_volume: float = 0.8
@export_range(0.0, 1.0) var music_volume: float = 0.5
## Spell casting / wind-up / hit sounds, on top of sfx_volume (Settings > Spell sounds).
@export_range(0.0, 1.0) var spell_sfx_volume: float = 1.0
@export_range(0.0, 1.0) var ambience_volume: float = 0.6
## Brightness of the glowing stroke trail in the duel.
@export_range(0.0, 1.0) var trail_brightness: float = 0.7
## Index into HudTheme.STROKE_COLORS (0 = sky blue).
@export var stroke_color: int = 0
## Hide the rival's emote bubbles.
@export var mute_rival_emotes: bool = false
## Show the recognizer debug panel in duels (debug builds; F3 still toggles).
@export var debug_panel: bool = false
## Caps the game at 30 fps instead of 60 (cooler, longer battery on weak phones).
@export var battery_saver: bool = false ## unused since 0.11 (Graphics owns the FPS cap); kept for old saves
## Lighter 3D for weak phones: half-resolution 3D, no real-time shadows,
## fewer particles, static Home background. Auto-enabled on first boot on
## low-end devices (SaveManager.detect_low_end).
@export var low_graphics: bool = false
@export var last_ai_tier: int = 1

@export_group("Stats")
@export var matches_played: int = 0
@export var spells_cast: int = 0
@export var perfect_parries: int = 0
@export var backfires: int = 0
## Index = GameState.AiTier.
@export var ai_wins: Array[int] = [0, 0, 0]
@export var ai_losses: Array[int] = [0, 0, 0]
@export var ai_draws: Array[int] = [0, 0, 0]
## Local 1v1 (hotspot / Wi-Fi) record.
@export var lan_wins: int = 0
@export var lan_losses: int = 0
@export var lan_draws: int = 0

@export_group("History")
## Newest first: {"tier", "outcome", "reason", "duration", "unix_time"}.
@export var history: Array[Dictionary] = []


## Rank thresholds in rank points (wins weighted by AI tier: 1 / 2 / 4).
const RANK_STEPS: Array[int] = [0, 2, 8, 20, 40]


func rank_points() -> int:
	return ai_wins[0] + ai_wins[1] * 2 + ai_wins[2] * 4 + lan_wins * 2


## Progress toward the next rank, 0..1 (1 at the top rank).
func rank_progress() -> float:
	var pts: int = rank_points()
	for i: int in range(1, RANK_STEPS.size()):
		if pts < RANK_STEPS[i]:
			return float(pts - RANK_STEPS[i - 1]) / float(RANK_STEPS[i] - RANK_STEPS[i - 1])
	return 1.0


## Title of the rank after the current one ("" at the top).
func next_rank_title() -> String:
	var titles: Array[String] = ["Novice", "Apprentice", "Adept", "Archmage", "Grand Archmage"]
	var pts: int = rank_points()
	for i: int in range(1, RANK_STEPS.size()):
		if pts < RANK_STEPS[i]:
			return titles[mini(i, titles.size() - 1)]
	return ""


## [points into the current rank, points the current rank spans] ([0, 0] at the top).
func rank_step_progress() -> Array[int]:
	var pts: int = rank_points()
	for i: int in range(1, RANK_STEPS.size()):
		if pts < RANK_STEPS[i]:
			return [pts - RANK_STEPS[i - 1], RANK_STEPS[i] - RANK_STEPS[i - 1]]
	return [0, 0]


func record_rank_title() -> String:
	var wins: int = rank_points()
	if wins >= 40:
		return "Grand Archmage"
	if wins >= 20:
		return "Archmage"
	if wins >= 8:
		return "Adept"
	if wins >= 2:
		return "Apprentice"
	return "Novice"


# --- JSON -------------------------------------------------------------------------------

const AI_TIERS: int = 3
const _BOOLS: Array[String] = ["overtime_on_any_unfinished", "haptics_enabled", "mute_rival_emotes", "debug_panel", "battery_saver",
	"low_graphics"]
const _FLOATS: Array[String] = ["sfx_volume", "spell_sfx_volume", "music_volume", "ambience_volume", "trail_brightness"]
const _INTS: Array[String] = ["stroke_color", "last_ai_tier", "matches_played", "spells_cast", "perfect_parries", "backfires",
	"lan_wins", "lan_losses", "lan_draws"]
const _INT_ARRAYS: Array[String] = ["ai_wins", "ai_losses", "ai_draws"]
const _HISTORY_INTS: Array[String] = ["tier", "unix_time"]


func to_dict() -> Dictionary:
	var d: Dictionary = {"version": 1}
	for key: String in _BOOLS + _FLOATS + _INTS + _INT_ARRAYS:
		d[key] = get(key)
	d["history"] = history.duplicate(true)
	return d


## Builds a profile from parsed JSON. Missing or wrongly typed values keep their
## defaults, so an old, partial or hand-edited file still loads.
static func from_dict(d: Dictionary) -> ProfileData:
	var p := ProfileData.new()
	for key: String in _BOOLS:
		if d.get(key) is bool:
			p.set(key, d[key])
	for key: String in _FLOATS:
		if _is_number(d.get(key)):
			p.set(key, clampf(float(d[key]), 0.0, 1.0))
	for key: String in _INTS:
		if _is_number(d.get(key)):
			p.set(key, int(d[key]))
	p.last_ai_tier = clampi(p.last_ai_tier, 0, AI_TIERS - 1)
	p.stroke_color = clampi(p.stroke_color, 0, HudTheme.STROKE_COLORS.size() - 1)
	for key: String in _INT_ARRAYS:
		var arr: Array[int] = []
		var src: Variant = d.get(key)
		if src is Array:
			for v: Variant in src:
				arr.append(int(v) if _is_number(v) else 0)
		arr.resize(AI_TIERS)
		p.set(key, arr)
	var src_history: Variant = d.get("history")
	if src_history is Array:
		for v: Variant in src_history:
			if not (v is Dictionary):
				continue
			var entry: Dictionary = (v as Dictionary).duplicate()
			for key: String in _HISTORY_INTS:
				if _is_number(entry.get(key)):
					entry[key] = int(entry[key])
			p.history.append(entry)
			if p.history.size() >= HISTORY_LIMIT:
				break
	return p


## Pads the per-tier arrays (a profile loaded from an older file).
func normalize() -> void:
	for arr: Array[int] in [ai_wins, ai_losses, ai_draws]:
		while arr.size() < AI_TIERS:
			arr.append(0)


static func _is_number(v: Variant) -> bool:
	return v is int or v is float
