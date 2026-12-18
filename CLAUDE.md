# CLAUDE.md — Project Polling Rate: 1v1 Wizard Duel (Offline-First Mobile Game)

## 1. Project Overview

**Project Polling Rate** is an offline-first, native Android-first 1v1 **static** wizard dueling game built in **Godot 4.3 (GDScript)**. Inspired by split-screen draw-to-act mobile games, the top portion of the screen renders a cozy, fixed-camera 1v1 magical forest clearing where both wizards stand their ground, while the whole arena doubles as the rune drawing surface where players sketch runes with their finger to cast spells.

### Core Design Pillars

1. **Offline-First Native Experience**: Zero internet required. Instant startup, local persistence in `user://` (profiles, spellbook unlocks, match history, AI ladder), and 60fps local gameplay in **Solo vs. AI** (three difficulty tiers) or a **local 1v1 between two phones** over one phone's Mobile Hotspot / shared Wi-Fi (no internet; `LAN_HOTSPOT_1V1_IMPLEMENTATION.md`). Pass-and-Play was removed.

2. **Strictly Static Combat (No Movement Mechanics)**: There is **no walking, strafing, or positional dodging**. Both wizards remain anchored on their opposing dueling spots throughout the entire match. Victory is decided purely by rune drawing speed, spell choice, elemental reactions, timing, parries, and managing Arcane Stability.

3. **Draw-to-Cast**: No tap-to-cast buttons. Every spell is drawn anywhere on the arena in **one stroke** and recognized on finger-up by a tiny offline 1D CNN running in pure GDScript. One glyph = one standalone spell.

4. **Anti-Spam Without Hard Limits**: Players are *never* locked out by ammo caps or hard cooldowns. Instead, spamming is naturally punished by **Arcane Instability** (heat/overload) and **Echo Decay** (diminishing returns on repeated runes).

5. **Fair Spell Interplay**: Elemental reactions and counters are the path to victory, but every spell is telegraphed, has a counter, and obeys strict fairness caps so nothing can unfairly one-shot an opponent.

6. **Fast, High-Stakes Matches**: A strict Clash Royale-style match clock with a final-minute **Overdrive** phase, **Sudden Death Overtime**, and an automatic **Tiebreaker** ensures every duel ends decisively in 2–4 minutes.

## 2. Art Direction & Visual Design (3D Stylized Diorama)

> **Current look: PS1 overhaul (2026-12-17).** Home, LAN lobby and battle render the approved PS1 prototype (`docs/polling_rate_ps1/`: INTEGRATION.md is the spec, `reference/` the target screenshots). Maps are exported meshes with baked vertex light in `res://ps1/` (`maps/{home,clearing,town}.scn`, compressed binary; baked by `ps1/tools/bake_ps1_maps_cli.gd` from `ps1/meshes/`), drawn by `ps1/shaders/ps1_*` (unshaded: vertex snap, affine warp, 15-bit dither, fog from shader globals). No real-time lights. The 3D is low-res (short side 160/240/360 by `PS1Settings` preset) and nearest-upscaled; all UI stays crisp above it. Every page change plays `ScrollTransition` (the duel countdown starts on its `revealed`). Settings > Retro (PS1) picks per part (map, wizards, spells, page transition) and per effect; a part that differs from the map is drawn by Arena's second view (`PS1Settings.second_view_layers`). The old procedural diorama, chibi wizard and `HomeDiorama` were removed (2026-12-18). Constants in the brief are the approved design: do not re-tune.

### Core Aesthetic
- **3D Miniature Diorama:** Stylized, low-to-mid-poly 3D world with chunky, tactile, toy-like proportions and soft, rounded silhouettes—avoiding photorealism or sharp, noisy geometry.
- **Camera & Framing:** Elevated 3/4 top-down 3D perspective (pitched ~45°–55° downward) with a tight, diorama-like framing that anchors both static wizards cleanly in the upper arena viewport while giving depth to the surrounding clearing.

### 3D Modeling & Proportions
- **Chibi 3D Characters:** Super-deformed proportions featuring oversized rounded heads, compact torsos, stubby limbs, large expressive eyes, and prominent silhouettes (such as oversized wizard hats, capes, or staffs) so casting animations read clearly from above.
- **Chunky Environment Props:** Softly beveled, slightly faceted 3D assets—thick wooden fence posts, cylindrical fallen logs, smooth flat-topped boulders, hanging wooden lantern posts, and small clusters of oversized wildflowers and grass tufts.
- **Layered Stylized Foliage:** Rounded, puffy tree canopies built from overlapping clusters of stylized leaf shapes atop chunky tapered trunks, punctuated by occasional bright accent details (like stylized fruit or blossoms).
- **Terrain:** Smooth, gently contoured 3D ground with soft-edged dirt paths and flat dueling clearings that keep the combat space visually uncluttered.

### Materials, Shading & Lighting (v1 Daylight Iteration)
- **Matte Painterly Surfaces:** Soft, low-gloss, hand-painted / gradient-shaded materials with minimal specular glare, relying on clean color blocking rather than high-frequency photorealistic textures.
- **Soft Stylized Shading:** Gentle toon-influenced or smooth wrap lighting with subtle ambient occlusion under trees, fences, and rocks to give the 3D scene depth and coziness.
- **Daylight Palette & Atmosphere:** Bright, sun-dappled daylight lighting (warm directional sunlight + soft sky-blue ambient fill) with gentle distance haze. The environment uses harmonious, slightly muted natural greens, warm wood browns, and soft stone grays so high-saturation spell effects pop with maximum contrast.
- **Grounded Shadows:** Soft, diffused shadows beneath characters and props to firmly anchor the static 3D figures to the ground plane.

### Stylized VFX & Visual Readability
- **Chunky, Playful Particles:** Stylized 3D puff spheres, crisp billboard sprites, and clean emissive shapes (e.g., puffy impact clouds, floating ambient motes, and clear status icons above characters) rather than realistic smoke or complex fluid simulations.
- **Figure-Ground Separation:** Low-detail, calm ground textures directly under the dueling lane ensure spell projectiles, elemental combos, and telegraphing cues remain instantaneously readable at a glance.

## 3. Tech Stack & Architecture

* **Engine & Language:** Godot 4.3 (GDScript, Android-first)

* **PS1 layer (`res://ps1/`)**: autoloads `PS1Settings` (presets, Retro effects, fog + all `ps1_*` shader globals, selected arena map in `user://ps1_settings.cfg`) and `ScrollTransition` (`go(path, title)`). `Arena` is itself the low-res view (container sized to the retro resolution, scaled up, NEAREST); it loads `ps1/maps/<map>.tscn`, uses `ps1_camera.gd` (fixed (0,24,18.5)->(0,0,-0.4), 56 deg) and mounts the exported wizard meshes under each `Wizard`'s Body (`Wizard.use_ps1_body`), so all gameplay anims still apply. Spots: rival z -11.6, player z 7 (`place_wizards` keeps flight times via lane scale). Home uses `ps1/ps1_view.tscn`. LAN: host sends `MAP_SELECT` after WELCOME (appended message; old builds drop it). `ps1_linear_out` = false (measured: dirt path within ~5/255 of the reference).

* **3D Arena Rendering (legacy, pre-PS1):** `Node3D` diorama rendered inside a `SubViewport` (shown through a `SubViewportContainer`) with a fixed `Camera3D` (3/4 top-down, pitched ~45°–55°), low-poly `MeshInstance3D` props, matte toon/wrap-lit `StandardMaterial3D` or custom spatial shaders, a warm `DirectionalLight3D` sun with soft shadows, and a `WorldEnvironment` (sky-blue ambient fill + gentle distance fog/haze). VFX use `GPUParticles3D` / `CPUParticles3D`, billboard `Sprite3D` / `Label3D`, and emissive puff meshes. Runs at 60fps on the Compatibility (OpenGL ES 3) or Mobile (Vulkan) renderer.

* **2D UI & Drawing Pad:** `Control` nodes for the HUD, Stability Bar and Rune Drawing Pad; `Line2D` + `GPUParticles2D` / CanvasItem shaders for smooth glowing ink.

* **Gestures & Animations:** Raw `InputEventScreenTouch` / `InputEventScreenDrag` (`Input.set_use_accumulated_input(false)`) + `Tween` & `AnimationPlayer`

* **State Management:** Autoload Singletons (`GameState.gd`, `EventBus.gd`) + Godot Signals (lightweight game loop state & decoupled `Control`-node UI HUD)

* **Offline Storage:** Godot `Resource` (`ResourceSaver` / `ResourceLoader`) or `ConfigFile` / JSON in `user://` (fast synchronous local storage for stats, settings, and grimoire progress)

* **Audio & Haptics:** `AudioStreamPlayer` (`max_polyphony` & `AudioServer` buses) + `Input.vibrate_handheld()` (cozy tactile audio—soft plucks, gentle daylight breeze/birdsong ambiance, crisp rune chimes, and spell impact haptics)

* **Gesture Recognition:** A small **1D CNN** (`RuneRecognizer` wrapping `CnnRecognizer`), trained offline in PyTorch (`ml_training/`) on the player's recorded strokes plus synthetic shapes, run in pure GDScript (~0.5–0.9 ms; activations packed as `Vector4`, conv taps as `Projection` matrices). Input: the stroke resampled to 32 points, box-centred, aspect kept; channels x, y, dx, dy, pen-up. Classes: the 5 runes + **noise**. Gates: reject noise, p < `0.75`, or margin < `0.15`. **Every rune is one stroke**, recognized on finger-up (`GlyphCapture.MAX_STROKES = 1`). Details: `RUNE_RECOGNITION.md`.

## 4. Screen Layout (Split-Screen Portrait)

The viewport is locked to **Portrait Mode** (`display/window/handheld/orientation = "portrait"`, stretch mode `canvas_items`, aspect `expand`). The 3D arena (`SubViewportContainer`) fills the **whole screen** and the **whole arena is the drawing surface** (no bottom pad). The 2D GUI (`DuelHud`, `scenes/ui/hud/`) is laid out from a **390 × 844 pt reference phone** (`HudTheme.unit()` = px per pt; safe areas respected); all colours, sizes, fonts and timings live in `scripts/ui/hud_theme.gd`:

```
+-----------------------------------+
|                              (II) |  <- pause 44 pt, top right
|          [RIVAL ====  92]  (2:28) |  <- rival plate over the rival's head; timer pill
| .- - - - - - - - - - - - - - - -. |
| :   [Opponent Wizard]           : |  <- dashed DRAWING ZONE (shown while drawing):
| :      Draw a rune anywhere     : |     strokes start only inside it; framing band
| :   [Player Wizard]             : |     (Arena.set_focus_band) = timer..rune row
| '- - - - - - - - - - - - - - - -' |
|    [^] [@] [Z] [∞] [O]            |  <- rune row (display only; cast / counter highlight)
|o=================================o|  <- wooden pole + gold finials
| (chat) : (hat) YOU         86/100 |  <- player banner: chat (emotes), portrait,
|        :       [##########]       |     HP (20 pt, 10 segments),
|        :  STABILITY  [FOCUSED]    |     stability (8 pt, ticks 70% / 95%, zone pill)
+-----------------------------------+
```

* **Arena**: Fixed-camera cozy daylight 3D diorama: a `Node3D` scene rendered in a `SubViewport`, fixed `Camera3D` (elevated 3/4 top-down, ~50° pitch, `PROJECTION_FRUSTUM` with a vertical `frustum_offset` so the duel is framed in the band between the timer and the rune row). Both wizards stand on fixed spots, with `AnimationPlayer`/`Tween` casting poses, billboard status indicators and visible channel telegraphs. World-anchored HUD pieces use `WorldAnchor` (it projects frustum cameras itself: `Camera3D.unproject_position` ignores `keep_aspect` there).

* **StrokeLayer**: full-screen, bottom-most HUD control, so every press not taken by the pause button, the chat button or the emote panel reaches it. Raw `InputEventScreenTouch`/`Drag` (`Input.set_use_accumulated_input(false)`); stroke grouping + recognition in `GlyphCapture` (shared with the Grimoire pad). While drawing: light screen tint, the rest of the HUD at 35%, glowing trail (brightness setting), "Drag back to your wizard to cancel". Cast: rune chip highlight + faint ghost glyph in a dashed rune-coloured ring (no spell-name pill, per design v3); fizzle: trail shakes and fades.

* **States**: Idle (dashed hint circle), Drawing, Cast (pill, damage number by the rival plate, chip + stability flash), Hurt / incoming (red inner vignette; Aegis chip lit, others dimmed; dashed green ring around my wizard), Emote picker (6 faces, mute toggle), Emote bubbles (mine above my head, the rival's beside theirs; 2.6 s pop). Debug builds: **F3** recognizer panel (hidden by default), **F4** steps through these states (`HudPreview`).

* **Emotes**: `EventBus.emote_sent(side, emote)`, one per 3 s per side (`EmoteRules`). The AI reacts with faces (`WizardAI`, 8 s cooldown); "Mute rival emotes" is saved in the profile.

* **Overlays**: the result card (stars, You-vs-rival table, rank bar) and pause menu (volume, haptics) live on an `Overlays` `CanvasLayer` (layer 20) that keeps processing while the tree is paused.

* **Menus (GUI v2)**: shared cloth look from `UiKit` (`scripts/ui/ui_kit.gd`: cloth panel, gold / wood / red buttons, toggles, sliders) with code-drawn `UiIcon`s, `ClothPanel` and `RivalPicker` (`scenes/ui/kit/`). Home sits on its own live 3D scene, a wizard's camp (`HomeDiorama`, `scenes/main/home_diorama.gd`: tower, pond, campfire; not the duel arena; fixed camera, animated world); the LAN lobby frames the arena exactly like the duel start (`DuelHud.frame_arena`); Settings is its own screen (`settings_screen.tscn`; big glossy sliders, 6-colour stroke picker `HudTheme.STROKE_COLORS` saved as `stroke_color`). The pre-duel countdown shows a VS intro and the number inside the hint circle; the rival plate shows a status tag (BURNED / SOAKED / STAGGERED / SHIELDED). In the LAN lobby the rival waits in greyscale (`toon_wrap` `gray_amount`) and sweeps into colour (`Wizard.sweep_to_color`) when they join. Fonts: bundled Fredoka (titles) + Inter (body) WOFF2 from the v3 design pack; the Grimoire uses `menu_bg.svg`. Design source of truth: `docs/polling-rate-design/` (side-by-sides in `design/compare/`).

## 5. Anti-Spam System (No Hard Spell Limits)

Players can draw and cast as many spells as they want—there is **no mana pool that hits 0** and **no hard cooldown timer**. Spamming is prevented through two interlocking systems:

### A. Arcane Stability Meter (The Divider Bar)

* Starts at `0%` (Calm / Green-Gold).

* Every cast adds **Instability** (`+27%` to `+45%` depending on spell weight: Aegis/Water 27, Fire 30, Lightning 33, Earth 45).

* Instability decays continuously at `14% per second`.

* **Zones**:

  * `0% – 69%` (**Focused**): Spells fire at 100% power, speed, and reliability.

  * `70% – 94%` (**Unstable / Red Zone**): The stroke trembles (`Input.vibrate_handheld(40)` on entering). Spells lose 25% projectile speed and deal 15% less damage.

  * `95% – 100%` (**Backfire / Overload**): You can *still* cast, but the spell **fizzles/backfires**—dealing 10% self-damage, briefly staggering your wizard in place (cartoon smoke puff), triggering a heavy `Input.vibrate_handheld(120)` pulse, and resetting Instability to `50%`.

### B. Echo Decay (Anti-Repetition)

* `GameState.gd` tracks the last 3 base runes cast in a rolling `Array[StringName]` queue per wizard.

* Casting the **exact same rune** consecutively triggers **Echo Decay**:

  * 1st cast: `100%` power

  * 2nd consecutive cast: `60%` power

  * 3rd consecutive cast: `30%` power

  * 4th+ consecutive cast: `10%` power (tiny spark)

* Casting a *different* rune immediately resets the decay on the previous rune, naturally rewarding variety and combinations.

## 6. Spells & Fairness (Designed for Static Combat)

### A. Runes (5 Glyphs, 5 Spells)

Each rune is drawn in **one stroke**, in any direction (a Z in three separate lines casts nothing). The set avoids look-alikes under sloppy drawing: the old `~` (rounds into a Z) and `U` (a flipped `^`, or an open `O`) were replaced by `@` and `X`/`∞`; an alpha loop was tried for Water and dropped (its crossing tails read as X). Each glyph casts exactly one standalone spell (`SpellRegistry.for_rune`); there is no weaving:

| Rune | Gesture Shape | Base Effect (Static-Adapted) | Role | 
| ----- | ----- | ----- | ----- | 
| **Fire** | Inverted V (`^`) | Fast fireball, applies *Burn* (DoT) | Offense / Pressure | 
| **Water** | Spiral (`@`, 1.5–2.5 turns, either way round) | Piercing splash, applies *Soaked* (slows enemy channel speed) | Setup / Control | 
| **Lightning** | Zig-Zag (`Z`) | Instant-hit arc, low base damage | Interrupt / Finisher | 
| **Earth** | Infinity loop (`∞`, lying on its side) | Heavy boulder, breaks shields & *Staggers* enemy cast | Breaker / Defense | 
| **Aegis** | Circle (`O`) | Brief protective barrier / parry | Counter / Defense | 

### B. Arena Elemental Reactions

* Hitting a *Soaked* enemy with *Lightning* triggers **Conduct** (+40% bonus damage). Hitting a *Burned* enemy with *Earth* triggers **Shatter** (bonus burst damage + interrupts active channel). A normal block stops reactions; Earth breaks blocks and keeps them.

### C. Fairness Guardrails

* **Damage Ceiling**: No single hit can deal more than **28% of max HP**.

* **Telegraph**: Every spell winds up visibly (`SpellData.channel_time`: Fire 0.5 s, Water 0.55 s, Earth 0.7 s, Lightning 1.2 s, Aegis 0.15 s; x1.5 when *Soaked*) with its glyph and element particles at the staff; Lightning gathers a thunder cloud over the caster; on release a spark races to the target and the bolt lands `CombatRules.LIGHTNING_STRIKE_DELAY` (0.3 s) later. Drawing Aegis while winding up another spell cancels that wind-up, so a parry is never stuck in a queue. This gives the opponent time to draw `Aegis (O)` to parry or counter-element.

* **Perfect Parry**: Raising `Aegis (O)` within `0.45s` of impact (Aegis lasts 1.0 s; older = 70% block) negates 100% damage and drains `25%` of your own Arcane Instability.

## 7. Match Timer, Overdrive & Tiebreaker (Clash Royale-Style)

Every duel uses a strict, escalating match clock managed by `MatchTimer.gd` so matches never stall:

### A. Regulation Time (`3:00`)

* **Standard Phase (`3:00` → `1:00`)**: Normal Arcane Stability decay (`14%/s`) and standard spell speed.

* **Final 60 Seconds — Arcane Overdrive (`1:00` → `0:00`)**:

  * Triggered with an on-screen banner (*"2X ARCANE OVERDRIVE!"*), faster music tempo, and a pulsing golden clock.

  * **Arcane Stability cools down 2x faster** (`28%/s`), mirroring Clash Royale's *Double Elixir*—letting players cast at a higher tempo without instantly backfiring.

* **Countdown Audio/Haptics**: Final `10` seconds trigger a subtle tick sound and light haptic pulse on each second.

### B. Sudden Death Overtime (`1:00`)

* **HP Check at `0:00`**: If one wizard has strictly **more HP** than the other, they win immediately—*or* if tied, the match enters **Sudden Death Overtime** (`1:00`).

* *(Optional Toggle in Match Settings: "Overtime on Any Unfinished Match" — enters `1:00` Sudden Death whenever both wizards are still alive at `0:00`, regardless of HP lead.)*

* During **Overtime**: Stability cools down at **2x Overdrive speed** and all spells deal **+25% damage** (still respecting the fairness guardrails) to force a decisive KO.

### C. Tiebreaker (At `0:00` of Overtime)

* If both wizards are still alive when Overtime hits `0:00`, the **Tiebreaker** activates (just like Clash Royale):

  * Casting is locked.

  * Both wizards' HP bars rapidly drain at the exact same flat rate (`Tween` animation with dramatic sfx) until the lower-HP wizard hits `0` and loses.

  * Only if both wizards have the exact same integer HP does the match end in a **Draw**.

### D. Result Screen

* When the match ends (KO, time, Tiebreaker) the pad is disabled at once and the AI stops; after a `1.6s` beat for the KO animation the **result card** shows *VICTORY!* / *DEFEAT* / *DRAW*, how it ended, the AI tier, a You-vs-AI stats grid (casts, damage, perfect parries, blocks, backfires, duel time) and **Rematch** / **Quit to Home**. The profile is saved after the card is up.

## 8. Offline AI Opponent (Solo vs. AI)

*Local Pass-and-Play PvP was removed. Human vs human is the LAN 1v1 (below).*

The arena runs in real time on the `3:00` Clash Royale-style clock against `WizardAI.gd`, which plays by the **exact same rules** (stationary, same Stability bar, same Echo Decay, same cast times, same Overdrive):

* **Tiers** (picked on the home screen right above the Duel button; `GameState.ai_tier`): Apprentice (slow, random runes, rarely defends), Adept (picks good spells, watches its stability, blocks heavy hits), Archmage (sets up reactions, times perfect parries, ramps aggression during Overdrive).

* **Fairness**: The AI has simulated "draw time" (`0.4s – 0.9s`) managed by a `Timer` and cannot frame-1 input-read your finger while you are still drawing on the pad.

### Local 1v1 (hotspot / Wi-Fi, no internet)

Home → **1v1 Hotspot / Wi-Fi** → lobby (`lan_lobby_screen`): the host turns on its Mobile Hotspot and taps Start Hosting; the rival joins that Wi-Fi and taps the room (auto-discovery: UDP beacon + probes of `.1` gateways, port `42421`; manual IP fallback).

* **Host-authoritative**: the host's `DuelController` runs the duel; `LanDuelHost` forwards its events reliably (ENet port `42420`, channel 0) plus a 10 Hz `SNAPSHOT` (channel 1). The client's `LanDuelClient` mirrors it (visual-only projectiles, display-only clock). Effects on both phones go through `DuelFx`.
* **Each phone recognizes its own runes** (CNN) and sends only the rune id (`CAST_REQ`).
* **Perspective**: the client flips every side (`LanProtocol.flip_side`), so on both phones the local player is side 0 at the bottom; no HUD / arena changes.
* **No pausing a 1v1** (the menu opens over the live match); leaving forfeits (sent before a graceful close); a dropped link (~5 s ENet timeout) ends the match as a disconnect; Rematch needs both players. LAN results are saved as `lan_wins` / `lan_losses` / `lan_draws`.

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
│   │   ├── echo_decay.gd           # Rolling queue & potency multiplier
│   │   ├── match_timer.gd          # Regulation clock, 2x Overdrive, Sudden Death Overtime, & Tiebreaker
│   │   ├── combat_rules.gd         # Pure damage / reaction / parry / clash math
│   │   ├── duel_fx.gd              # Combat presentation (anims, float text, bursts, haptics), shared with the LAN client
│   │   └── duel_controller.gd      # Runs a duel: casts, channels, projectiles, hits, match end
│   ├── ai/
│   │   └── wizard_ai.gd            # Fair utility-based offline AI opponent (+ emote reactions)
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

```