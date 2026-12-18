extends Node
## Global match state: AI tier, match settings and both wizards' combat state
## (HP, Arcane Stability, Echo Decay, statuses). DuelController drives the
## wizards during a match (Solo, or the LAN host); on a LAN client
## LanDuelClient mirrors the host into them. The HUD and pad read them.
## On every phone side 0 (PLAYER) is the local player at the bottom.

enum AiTier { APPRENTICE, ADEPT, ARCHMAGE }
## Solo vs the AI, or a local 1v1 over hotspot / Wi-Fi (host or client).
enum MatchMode { SOLO_AI, LAN_HOST, LAN_CLIENT }

const PLAYER: int = 0
const RIVAL: int = 1

var match_mode: MatchMode = MatchMode.SOLO_AI
## The LAN rival's name (from the lobby handshake).
var rival_name: String = ""
## Difficulty of the AI opponent. The home screen sets it when a tier is picked.
var ai_tier: AiTier = AiTier.ADEPT
## Debug / tests: when >= 0, an AI of this tier also plays side 0 (AI vs AI).
var debug_player_ai_tier: int = -1
## 0 = player (bottom), 1 = AI rival (top).
var wizards: Array[WizardState] = [WizardState.new(PLAYER), WizardState.new(RIVAL)]
## Recognizer debug panel in the duel: hidden by default, F3 toggles it (debug
## builds only).
var debug_overlay_enabled: bool = false
## Debug stroke recorder: rune label for the next glyphs, or &"" when off.
var recording_label: StringName = &""


func _ready() -> void:
	# Deliver every raw touch/drag sample instead of one merged event per frame,
	# so rune strokes keep their sharp corners and curves.
	Input.set_use_accumulated_input(false)


## Fresh wizard state for a new match.
func reset_match() -> void:
	wizards = [WizardState.new(PLAYER), WizardState.new(RIVAL)]


func is_lan() -> bool:
	return match_mode != MatchMode.SOLO_AI


func wizard(side: int) -> WizardState:
	return wizards[side]


static func tier_name(tier: int) -> String:
	match tier:
		AiTier.APPRENTICE:
			return "Apprentice"
		AiTier.ARCHMAGE:
			return "Archmage"
	return "Adept"


## One line about how a tier plays (home screen difficulty selector).
static func tier_description(tier: int) -> String:
	match tier:
		AiTier.APPRENTICE:
			return "Easy: slow, random runes and rarely defends."
		AiTier.ARCHMAGE:
			return "Hard: fast, sets up reactions, times perfect parries."
	return "Medium: picks good spells, watches its stability, blocks heavy hits."


## HUD name for a side.
func side_name(side: int) -> String:
	if side == PLAYER:
		return "YOU"
	if is_lan():
		return rival_name.to_upper() if not rival_name.is_empty() else "RIVAL"
	return "%s AI" % tier_name(ai_tier).to_upper()
