# Polling Rate: tech stack and architecture

Moved here from CLAUDE.md (2026-12-22); updated where the code changed.

## 3. Tech Stack & Architecture

* **Engine & Language:** Godot 4.3 (GDScript, Android-first)

* **PS1 layer (`res://ps1/`)**: autoloads `PS1Settings` (presets, Retro effects, fog + all `ps1_*` shader globals, selected arena map in `user://ps1_settings.cfg`) and `ScrollTransition` (`go(path, title)`). `Arena` is itself the low-res view (container sized to the retro resolution, scaled up, NEAREST); it loads `ps1/maps/<map>.tscn`, uses `ps1_camera.gd` (fixed (0,24,18.5)->(0,0,-0.4), 56 deg) and mounts the exported wizard meshes under each `Wizard`'s Body (`Wizard.use_ps1_body`), so all gameplay anims still apply. Spots: rival z -11.6, player z 7 (`place_wizards` keeps flight times via lane scale). Home uses `ps1/ps1_view.tscn`. LAN: host sends `MAP_SELECT` after WELCOME (appended message; old builds drop it). `ps1_linear_out` = false (measured: dirt path within ~5/255 of the reference).

* **One graphics configuration (2026-12-22)**: no Graphics selector, no Retro (PS1) page, no per-part toggles. World, wizards and the page transition are PS1 low-res (snap, affine warp, dither, fog always on); spells, impacts and floating text always draw in the full-resolution overlay view (`Arena` FxView on `PS1Settings.SPELL_LAYER`). The only variable is an internal device tier chosen automatically (`PS1Settings.TIERS`: `standard` 240 px / 60 fps, `low` 160 px / 30 fps for weak phones, from RAM / GPU and a frame-rate probe on Home, kept in `user://ps1_settings.cfg`).
* **Settings and saves**: `user://profile.json` (version 2) is the single source of player config: stepped ints `music_level`, `sfx_level`, `spell_sfx_level`, `trail_level` (gains via `ProfileData.VOLUME_LEVELS` / `TRAIL_LEVELS`), toggles, `stroke_color`, `arena_map`. `SaveManager.set_setting(key, value)` validates, saves, applies audio and emits `EventBus.settings_changed`. Profile v1 files (float volumes, `low_graphics`, `battery_saver`, arena in the cfg) migrate on load.

* **3D Arena Rendering (legacy, pre-PS1):** `Node3D` diorama rendered inside a `SubViewport` (shown through a `SubViewportContainer`) with a fixed `Camera3D` (3/4 top-down, pitched ~45°–55°), low-poly `MeshInstance3D` props, matte toon/wrap-lit `StandardMaterial3D` or custom spatial shaders, a warm `DirectionalLight3D` sun with soft shadows, and a `WorldEnvironment` (sky-blue ambient fill + gentle distance fog/haze). VFX use `GPUParticles3D` / `CPUParticles3D`, billboard `Sprite3D` / `Label3D`, and emissive puff meshes. Runs at 60fps on the Compatibility (OpenGL ES 3) or Mobile (Vulkan) renderer.

* **2D UI & Drawing Pad:** `Control` nodes for the HUD, Stability Bar and Rune Drawing Pad; `Line2D` + `GPUParticles2D` / CanvasItem shaders for smooth glowing ink.

* **Gestures & Animations:** Raw `InputEventScreenTouch` / `InputEventScreenDrag` (`Input.set_use_accumulated_input(false)`) + `Tween` & `AnimationPlayer`

* **State Management:** Autoload Singletons (`GameState.gd`, `EventBus.gd`) + Godot Signals (lightweight game loop state & decoupled `Control`-node UI HUD)

* **Offline Storage:** Godot `Resource` (`ResourceSaver` / `ResourceLoader`) or `ConfigFile` / JSON in `user://` (fast synchronous local storage for stats, settings, and grimoire progress)

* **Audio & Haptics:** `AudioStreamPlayer` (`max_polyphony` & `AudioServer` buses) + `Input.vibrate_handheld()` (cozy tactile audio—soft plucks, gentle daylight breeze/birdsong ambiance, crisp rune chimes, and spell impact haptics)

* **Gesture Recognition:** A small **1D CNN** (`RuneRecognizer` wrapping `CnnRecognizer`), trained offline in PyTorch (`ml_training/`) on the player's recorded strokes plus synthetic shapes, run in pure GDScript (~0.5–0.9 ms; activations packed as `Vector4`, conv taps as `Projection` matrices). Input: the stroke resampled to 32 points, box-centred, aspect kept; channels x, y, dx, dy, pen-up. Classes: the 5 runes + **noise**. Gates: reject noise, p < `0.75`, or margin < `0.15`. **Every rune is one stroke**, recognized on finger-up (`GlyphCapture.MAX_STROKES = 1`). Details: `RUNE_RECOGNITION.md`.

## 9. Folder Structure

```
res://
├── project.godot
├── autoload/
│   ├── EventBus.gd                 # Global decoupled signals (rune_drawn, spell_cast, overdrive_started)
│   ├── GameState.gd                # AI tier, the two WizardStates, debug flags
│   ├── SaveManager.gd              # user:// ResourceSaver/ResourceLoader & ConfigFile persistence
│   └── LanSession.gd               # LAN 1v1: ENetMultiplayerPeer host/client, polled directly (no RPCs)
├── scripts/
│   ├── recognizer/
│   │   ├── rune_recognizer.gd      # Game gates over the CNN (noise / confidence / margin) -> rune or fizzle
│   │   ├── rune_templates.gd       # Rune ids, names, glyphs (^ @ Z ∞ O), how-to-draw text, canonical display strokes
│   │   ├── cnn_recognizer.gd       # 1D CNN inference (Vector4/Projection-packed, ~0.7 ms); model in assets/models/rune_cnn.json
│   │   └── stroke_recorder.gd      # Saves/loads labeled stroke samples (Grimoire "Record samples", debug builds)
│   ├── combat/
│   │   ├── spell_data.gd           # Custom Resource class for the 5 spells
│   │   ├── spell_registry.gd       # rune -> spell lookup
│   │   ├── stability_system.gd     # Arcane Stability decay (1x/2x Overdrive), Red Zone, & Backfire
│   │   ├── star_rating.gd          # Pure 3-star rating + goal checklist for the result card
│   │   ├── echo_decay.gd           # Rolling queue & potency multiplier
│   │   ├── match_timer.gd          # Regulation clock, 2x Overdrive, Sudden Death Overtime, & Tiebreaker
│   │   ├── combat_rules.gd         # Pure damage / reaction / parry / clash math
│   │   ├── duel_fx.gd              # Combat presentation (anims, float text, bursts, haptics), shared with the LAN client
│   │   └── duel_controller.gd      # Runs a duel: casts, channels, projectiles, hits, match end
│   ├── ai/
│   │   ├── wizard_ai.gd            # Fair offline AI opponent: timing, defence, emotes
│   │   └── ai_policy.gd            # Pure spell choice per tier (variety, reactions); simulated in tests
│   ├── input/glyph_capture.gd      # Stroke grouping + recognition (duel StrokeLayer & Grimoire pad)
│   ├── net/                        # LAN 1v1: lan_protocol (wire format), lan_discovery (UDP), lan_duel_host / lan_duel_client
│   └── ui/                         # hud_theme.gd (HUD + menu tokens), ui_kit.gd (menu widgets), world_anchor.gd, emote_rules.gd
├── resources/
│   ├── spells/                     # .tres SpellData resources (fire, water, lightning, earth, aegis)
│   └── profile_data.gd             # Custom Resource for player stats, rank, & grimoire unlocks
├── scenes/
│   ├── main/
│   │   ├── home_screen.tscn        # Main menu (bottom-anchored: AI tier selector, Duel, Grimoire, Settings)
│   │   ├── duel_screen.tscn        # Portrait root (full-screen Arena, DuelHud, Overlays); Solo / LAN host / LAN client
│   │   ├── lan_lobby_screen.tscn   # Local 1v1 lobby: Host (Hotspot) / Join (Wi-Fi) tabs; grey rival sweeps to colour on join
│   │   ├── settings_screen.tscn    # Match / sound / casting settings (incl. recognizer debug panel toggle)
│   │   └── grimoire_screen.tscn    # Spell list with glyph icons + practice pad (tap a spell to pin it: ghost glyph)
│   ├── arena/
│   │   ├── arena.tscn              # Full-screen 3D diorama (SubViewport > Node3D, fixed Camera3D, sun + sky fill + haze)
│   │   ├── wizard.tscn             # Stationary 3D chibi wizard (AnimationPlayer, Hurtbox Area3D, Statuses)
│   │   └── projectile.tscn         # Reusable Area3D spell projectile + GPUParticles3D
│   └── ui/
│       ├── kit/                    # ui_icon (code-drawn icons), cloth_panel, rival_picker
│       ├── hud/                    # Duel GUI (code-built): duel_hud, duel_intro, stroke_layer, rival_plate, timer_pill,
│       │                           #   rune_row, player_banner, cast_banner, hurt_layer, emote_panel/bubble, hud_preview
│       ├── drawing_pad.tscn        # Grimoire practice pad (Line2D ink), shares GlyphCapture
│       ├── result_overlay.tscn     # Victory / Defeat card, stats, Rematch / Quit to Home
│       ├── pause_menu.tscn         # Pause card (Resume / Restart / Quit)
│       └── debug_overlay.tscn      # Recognizer debug panel + stroke recorder (F3)
├── assets/
│   ├── shaders/                    # Toon/wrap-lit spatial shaders, foliage wind sway, hit flash, ink glow, instability shake
│   ├── audio/                      # Cozy SFX, daylight breeze/nature ambiance, & music routed to AudioServer buses
│   ├── models/                     # Low-poly .glb chibi wizards, puffy trees, fences, logs, boulders, lanterns, wildflowers
│   └── sprites/                    # Billboard VFX sprites, status icons, & rune icons
├── ml_training/                    # Python (PyTorch) pipeline for the rune CNN: record -> pull -> train -> export (README.md); .gdignore'd
└── tests/                          # Standalone SceneTree tests (recognizer, CNN parity, combat math, duel screen, AI sim, match end)

```
