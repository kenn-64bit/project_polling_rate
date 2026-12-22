class_name ProfileData
extends Resource
## Everything saved on the device (user://profile.json, see SaveManager):
## settings, lifetime stats, per-tier AI records and recent match history.
## Saved as plain JSON through to_dict() / from_dict(). Keys from earlier builds
## (see _DEAD_KEYS) are ignored when loading; v1 slider values migrate to stepped levels.

const HISTORY_LIMIT: int = 20
const FORMAT_VERSION: int = 2

## Linear gain per audio level (Off / Low / Med / High) and per trail level (Dim / Normal / Bright).
const VOLUME_LEVELS: Array[float] = [0.0, 0.35, 0.7, 1.0]
const TRAIL_LEVELS: Array[float] = [0.4, 0.7, 1.0]
const ARENA_MAPS: Array[String] = ["clearing", "town"]
## One schema drives every settings row (Settings screen and pause menu):
## key -> [label, option names]. Booleans are toggles and are not listed here.
const LEVEL_SETTINGS: Dictionary = {
	"music_level": ["Music", ["Off", "Low", "Med", "High"]],
	"sfx_level": ["Sound effects", ["Off", "Low", "Med", "High"]],
	"spell_sfx_level": ["Spell sounds", ["Off", "Low", "Med", "High"]],
	"trail_level": ["Stroke trail", ["Dim", "Normal", "Bright"]],
}
## Every key SaveManager.set_setting() accepts.
const SETTING_KEYS: Array[String] = [
	"overtime_on_any_unfinished",
	"haptics_enabled",
	"mute_rival_emotes",
	"debug_panel",
	"music_level",
	"sfx_level",
	"spell_sfx_level",
	"trail_level",
	"stroke_color",
	"arena_map",
	"last_ai_tier"
]

## Linear gains (read by AudioManager and the duel HUD).
var music_volume: float:
	get:
		return VOLUME_LEVELS[clampi(music_level, 0, VOLUME_LEVELS.size() - 1)]
var sfx_volume: float:
	get:
		return VOLUME_LEVELS[clampi(sfx_level, 0, VOLUME_LEVELS.size() - 1)]
var spell_sfx_volume: float:
	get:
		return VOLUME_LEVELS[clampi(spell_sfx_level, 0, VOLUME_LEVELS.size() - 1)]
## Nature ambience follows the music: silent when music is Off, else a constant bed.
var ambience_volume: float:
	get:
		return 0.0 if music_level == 0 else 0.6
var trail_brightness: float:
	get:
		return TRAIL_LEVELS[clampi(trail_level, 0, TRAIL_LEVELS.size() - 1)]


## Nearest level index for a legacy 0..1 slider value (profile v1).
static func level_for_volume(v: float, levels: Array[float]) -> int:
	var best: int = 0
	for i: int in levels.size():
		if absf(levels[i] - v) < absf(levels[best] - v):
			best = i
	return best


@export_group("Settings")
@export var overtime_on_any_unfinished: bool = false
@export var haptics_enabled: bool = true
## Stepped levels (no sliders): 0 Off, 1 Low, 2 Med, 3 High (see VOLUME_LEVELS). Read the
## linear gain through music_volume / sfx_volume / spell_sfx_volume.
@export_range(0, 3) var music_level: int = 1
@export_range(0, 3) var sfx_level: int = 2
## Spell casting / wind-up / hit sounds, on top of sfx (Settings > Spell sounds).
@export_range(0, 3) var spell_sfx_level: int = 3
## Brightness of the glowing stroke trail in the duel: 0 Dim, 1 Normal, 2 Bright (TRAIL_LEVELS).
@export_range(0, 2) var trail_level: int = 1
## Index into HudTheme.STROKE_COLORS (0 = sky blue).
@export var stroke_color: int = 0
## Hide the rival's emote bubbles.
@export var mute_rival_emotes: bool = false
## Show the recognizer debug panel in duels (debug builds; F3 still toggles).
@export var debug_panel: bool = false
## The arena map picked on the home screen (a LAN client plays the host's pick instead).
@export var arena_map: String = "clearing"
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
const _BOOLS: Array[String] = ["overtime_on_any_unfinished", "haptics_enabled", "mute_rival_emotes", "debug_panel"]
const _LEVELS: Array[String] = ["music_level", "sfx_level", "spell_sfx_level", "trail_level"]
const _INTS: Array[String] = [
	"stroke_color", "last_ai_tier", "matches_played", "spells_cast", "perfect_parries", "backfires", "lan_wins", "lan_losses", "lan_draws"
]
const _INT_ARRAYS: Array[String] = ["ai_wins", "ai_losses", "ai_draws"]
const _HISTORY_INTS: Array[String] = ["tier", "unix_time"]
## Profile v1 slider keys -> the stepped level that replaces them (migrated on load).
const _LEGACY_VOLUMES: Dictionary = {"music_level": "music_volume", "sfx_level": "sfx_volume", "spell_sfx_level": "spell_sfx_volume"}
## Dropped keys (never written again; ignored when found in an old file).
const _DEAD_KEYS: Array[String] = ["battery_saver", "low_graphics", "ambience_volume", "discovered_weaves", "weaves_cast", "pvp_matches"]


func to_dict() -> Dictionary:
	var d: Dictionary = {"version": FORMAT_VERSION}
	for key: String in _BOOLS + _LEVELS + _INTS + _INT_ARRAYS:
		d[key] = get(key)
	d["arena_map"] = arena_map
	d["history"] = history.duplicate(true)
	return d


## Builds a profile from parsed JSON. Missing or wrongly typed values keep their
## defaults, so an old, partial or hand-edited file still loads. Profile v1 stored the
## volumes and trail brightness as 0..1 floats: they snap to the nearest level.
static func from_dict(d: Dictionary) -> ProfileData:
	var p := ProfileData.new()
	for key: String in _BOOLS:
		if d.get(key) is bool:
			p.set(key, d[key])
	for key: String in _INTS:
		if _is_number(d.get(key)):
			p.set(key, int(d[key]))
	for key: String in _LEVELS:
		var max_level: int = (TRAIL_LEVELS.size() if key == "trail_level" else VOLUME_LEVELS.size()) - 1
		if _is_number(d.get(key)):
			p.set(key, clampi(int(d[key]), 0, max_level))
		elif key == "trail_level" and _is_number(d.get("trail_brightness")):
			p.trail_level = level_for_volume(clampf(float(d["trail_brightness"]), 0.0, 1.0), TRAIL_LEVELS)
		elif _LEGACY_VOLUMES.has(key) and _is_number(d.get(_LEGACY_VOLUMES[key])):
			p.set(key, level_for_volume(clampf(float(d[_LEGACY_VOLUMES[key]]), 0.0, 1.0), VOLUME_LEVELS))
	if d.get("arena_map") is String and ARENA_MAPS.has(d["arena_map"]):
		p.arena_map = d["arena_map"]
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
