# Polling Rate: implementation plan and commands

Moved here from CLAUDE.md (2026-12-22). The exact verify commands agents run live in `AGENTS.md`.

## 10. Implementation Plan (For Claude Code)

Follow these milestones in order:

1. **Milestone 1 — Project Setup & Split UI**: Configure `project.godot` for Android Portrait Mode (`canvas_items`, Compatibility/Mobile renderer) and disable accumulated input (`Input.set_use_accumulated_input(false)`). Set up `EventBus.gd` and `GameState.gd` autoloads, and build `duel_screen.tscn` with the full-screen `Arena` behind the HUD strip / `StabilityBar` / 38% transparent `DrawingPad`.

2. **Milestone 2 — Offline Gesture Engine**: Implement `rune_recognizer.gd` (multi-stroke point clouds) and `rune_templates.gd` in pure GDScript. Wire `InputEventScreenTouch` and `InputEventScreenDrag` in `drawing_pad.tscn` to render live glowing `Line2D` ink strokes and emit `EventBus.rune_drawn` with the recognized rune and confidence score.

3. **Milestone 3 — Anti-Spam, Spells & Match Timer**: Implement `stability_system.gd`, `echo_decay.gd`, `spell_data.gd`, `spell_registry.gd`, and `match_timer.gd`. Wire `TextureProgressBar` updates, `Tween` pad shake, `Input.vibrate_handheld()` feedback, and the `3:00` Regulation → `2x Overdrive` → `Overtime` → `Tiebreaker` lifecycle and the result screen.

4. **Milestone 4 — Static Daylight Diorama Arena & AI**: Build `arena.tscn` (3D sunlit diorama: `Node3D` in a `SubViewport`, fixed `Camera3D`, toon-shaded low-poly props, wildflowers, drifting `GPUParticles3D` pollen, wind-sway foliage), stationary 3D `wizard.tscn` (chibi squash-and-stretch animations, no movement), and `projectile.tscn` using `Area3D` collisions and elemental reactions (*Soaked*, *Burned*, *Perfect Parry*). Implement `wizard_ai.gd` with 3 difficulty tiers for real-time Solo play.

5. **Milestone 5 — Offline Polish & Android Export**: Build `grimoire_screen.tscn` (free-draw practice mode + combo reference), implement `SaveManager.gd` (`user://` persistence), wire cozy `AudioStreamPlayer` buses (daylight nature ambiance + tactile chimes), and configure Android export presets.

## 11. Development Commands

```
# Launch project in Godot 4.3 editor
godot --editor --path .

# Run the game directly on desktop (with touch emulation enabled in Project Settings)
godot --path .

# Run a headless test (standalone SceneTree scripts; exit code 0 = pass)
godot --headless --path . -s res://tests/test_combat_rules.gd
#   also: test_match_timer, test_rune_recognizer, test_cnn_parity, test_duel_screen_smoke, test_duel_hud,
#         test_lan_protocol, test_lan_loopback,
#         test_ai_sim, test_match_end, test_profile_json, test_recorded_strokes,
#         test_save_manager, test_screens

# Export Android Debug APK via CLI
godot --headless --path . --export-debug "Android" build/project-polling-rate-debug.apk
