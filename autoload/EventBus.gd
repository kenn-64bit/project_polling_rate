extends Node
## Global decoupled signal hub. Emitters and listeners never reference each other
## directly; they only talk through these signals.
##
## Signals are emitted from other classes, so the per-class "unused signal"
## warning is silenced on each declaration.

## A finger touched the drawing pad and a new stroke started.
@warning_ignore("unused_signal")
signal stroke_started

## A glyph (one or more strokes) was recognized as a rune with enough confidence.
## stroke_count: how many strokes the glyph was drawn with.
@warning_ignore("unused_signal")
signal rune_drawn(rune: StringName, confidence: float, time_ms: float, stroke_count: int)

## A saved setting changed through SaveManager.set_setting (key = the profile field).
@warning_ignore("unused_signal")
signal settings_changed(key: String)

## A glyph was finished but did not match any rune with enough confidence.
@warning_ignore("unused_signal")
signal rune_failed(best_guess: StringName, confidence: float, time_ms: float)

## Full recognizer output for every evaluated glyph (debug HUD, Grimoire).
@warning_ignore("unused_signal")
signal recognition_completed(result: RuneRecognizer.Result)

## Debug stroke recorder saved a labeled sample (total = samples for that rune).
@warning_ignore("unused_signal")
signal sample_recorded(rune: StringName, total: int)

## A glyph ended without being evaluated (only taps, or the touch was canceled).
@warning_ignore("unused_signal")
signal stroke_discarded

# --- Combat -----------------------------------------------------------------------
# side: 0 = player (bottom wizard), 1 = AI rival (top wizard).

## The pad produced a spell for `side` to cast.
@warning_ignore("unused_signal")
signal spell_requested(side: int, spell: SpellData)

## A cast was refused (reason: &"locked", &"staggered", &"ko").
@warning_ignore("unused_signal")
signal cast_rejected(side: int, reason: StringName)

## A wizard began channeling (the visible telegraph).
@warning_ignore("unused_signal")
signal spell_channel_started(side: int, spell: SpellData, channel_seconds: float)

@warning_ignore("unused_signal")
signal channel_interrupted(side: int)

## The channel finished and the spell was released. power = cast multiplier.
@warning_ignore("unused_signal")
signal spell_cast(side: int, spell: SpellData, power: float)

## A projectile was launched (AI reads these: they are visible in the arena).
## eta = seconds until it reaches the target wizard.
@warning_ignore("unused_signal")
signal projectile_launched(side: int, spell: SpellData, eta: float)

@warning_ignore("unused_signal")
signal projectiles_clashed(winner_side: int)

## Damage taken (reaction is &"" or a CombatRules.REACTION_* / &"burn" / &"backfire").
@warning_ignore("unused_signal")
signal wizard_damaged(side: int, amount: float, reaction: StringName)

@warning_ignore("unused_signal")
signal parried(side: int, perfect: bool)

@warning_ignore("unused_signal")
signal backfired(side: int)

@warning_ignore("unused_signal")
signal stability_changed(side: int, value: float, zone: int)

@warning_ignore("unused_signal")
signal match_phase_changed(phase: int)

@warning_ignore("unused_signal")
signal match_final_tick(seconds_left: int)

@warning_ignore("unused_signal")
signal match_ended(result: MatchTimer.Result)

## A spell hit landed on `target` (per-element hit SFX). `reaction` is &"" or a
## CombatRules.REACTION_* constant. Emitted before wizard_damaged for the same hit.
@warning_ignore("unused_signal")
signal spell_hit(target: int, spell: SpellData, damage: float, reaction: StringName, blocked: bool, perfect_parry: bool, shield_broken: bool)

## A wizard's barrier shattered from a shield-breaking hit (e.g. Earth).
@warning_ignore("unused_signal")
signal barrier_broken(side: int)

## A wizard's barrier expired naturally (not broken by a hit).
@warning_ignore("unused_signal")
signal barrier_expired(side: int)

## Generic UI button press (AudioManager plays a click).
@warning_ignore("unused_signal")
signal ui_clicked

## HP changed for any reason (hits, burn, backfire, tiebreaker drain).
@warning_ignore("unused_signal")
signal wizard_hp_changed(side: int, hp: float)

## A wizard sent an emote (a face id from HudTheme.EMOTES). The player's come
## from the emote panel; the AI rival's from WizardAI reactions.
@warning_ignore("unused_signal")
signal emote_sent(side: int, emote: StringName)

## Pre-match countdown: 3, 2, 1, then 0 = "DUEL!".
@warning_ignore("unused_signal")
signal duel_countdown(seconds_left: int)
