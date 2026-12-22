# Polling Rate: game design reference

Moved here from CLAUDE.md (2026-12-22) when the agent instructions became `AGENTS.md`; the text is kept and
updated where the code changed. The architecture and folder layout are in `architecture.md`, the build plan and
commands in `milestones.md`.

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

* **Menus (GUI v2)**: shared cloth look from `UiKit` (`scripts/ui/ui_kit.gd`: cloth panel, gold / wood / red buttons, toggles, sliders) with code-drawn `UiIcon`s, `ClothPanel` and `RivalPicker` (`scenes/ui/kit/`). Home sits on the PS1 lakeside scene (`ps1/ps1_view.tscn`, the exported `home` map; the old procedural `HomeDiorama` was removed 2026-12-18); the LAN lobby frames the arena exactly like the duel start (`DuelHud.frame_arena`); Settings is its own screen (`settings_screen.tscn`): stepped Off / Low / Med / High choices (`UiKit.segmented`, no sliders), toggles, the 6-colour stroke picker `HudTheme.STROKE_COLORS` saved as `stroke_color`. Every row saves through `SaveManager.set_setting`; the schema is `ProfileData.LEVEL_SETTINGS`. The pause menu has the same stepped music / sound rows. The pre-duel countdown shows a VS intro and the number inside the hint circle; the rival plate shows a status tag (BURNED / SOAKED / STAGGERED / SHIELDED). In the LAN lobby the rival waits in greyscale (`toon_wrap` `gray_amount`) and sweeps into colour (`Wizard.sweep_to_color`) when they join. Fonts: bundled Fredoka (titles) + Inter (body) WOFF2 from the v3 design pack; the Grimoire uses `menu_bg.svg`. Design source of truth: `docs/polling-rate-design/` (side-by-sides in `design/compare/`).

## 5. Anti-Spam System (No Hard Spell Limits)

Players can draw and cast as many spells as they want—there is **no mana pool that hits 0** and **no hard cooldown timer**. Spamming is prevented through two interlocking systems:

### A. Arcane Stability Meter (The Divider Bar)

* Starts at `0%` (Calm / Green-Gold).

* Every cast adds **Instability** (`+27%` to `+45%` depending on spell weight: Aegis/Water 27, Fire 30, Lightning 33, Earth 45), multiplied by the Echo surcharge when the same spell is repeated (see Echo Decay below).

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

**Spam is genuinely unviable (2026-12-22).** A decayed spell used to keep its full stagger / interrupt / shield break, so spamming Earth at 1 damage was a free stagger-lock. Now, per consecutive repeat of the same spell (`EchoDecay`, `CombatRules`):

| Cast in a row | Power | Instability cost | Utility (stagger, interrupt, shield break, Burn / Soaked, reactions) |
| ----- | ----- | ----- | ----- |
| 1st | 100% | x1.0 | yes |
| 2nd | 60% | x1.25 | yes |
| 3rd | 30% | x1.6 | **no**: only plain damage, a barrier just blocks it |
| 4th attack | -- | -- | **Echo Overload**: the cast backfires instead (10% self-damage, stagger, streak reset). Aegis is exempt from the overload (its surcharge still applies). |

The utility flag (`CombatRules.keeps_utility`) is fixed when the channel starts and travels with the projectile / bolt to the hit; `HIT_EVENT` carries it to the LAN client (protocol version 2).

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

* When the match ends (KO, time, Tiebreaker) the pad is disabled at once and the AI stops; after a `1.6s` beat for the KO animation the HUD fades out and the **result card** slides in with *VICTORY!* / *DEFEAT* / *DRAW*, how it ended, the AI tier, the **three star goals** (what earned or missed each star), the duel time, the rank bar and **Rematch** / **Quit to Home**. The profile is saved after the card is up. The old You-vs-AI spells-used stats board was removed.

**Stars (`StarRating`, pure, unit tested)**: a loss or draw earns none. 1 = win. 2 = win with 40+ HP left, or no backfires and 3+ different spells. 3 = win with 60+ HP, no backfires and one of: 4+ different spells, 2+ reactions, a perfect parry.

## 8. Offline AI Opponent (Solo vs. AI)

*Local Pass-and-Play PvP was removed. Human vs human is the LAN 1v1 (below).*

The arena runs in real time on the `3:00` Clash Royale-style clock against `WizardAI.gd`, which plays by the **exact same rules** (stationary, same Stability bar, same Echo Decay, same cast times, same Overdrive):

* **Tiers** (picked on the home screen right above the Duel button; `GameState.ai_tier`): Apprentice (slow, casual weighted-random runes with a favourite it repeats now and then, rarely defends), Adept (picks good spells, rotates instead of repeating back to back, watches its stability, blocks heavy hits), Archmage (heavily penalised for repeating, prefers runes it has not used in its last 3 casts, follows Water with Lightning on a Soaked foe and Fire with Earth on a Burned one, times perfect parries, ramps aggression during Overdrive). Spell choice lives in `AiPolicy` (pure; `tests/test_ai_sim.gd` simulates it per tier: repeat rate, distinct spells per window, entropy).

* **Fairness**: The AI has simulated "draw time" (`0.4s – 0.9s`) managed by a `Timer` and cannot frame-1 input-read your finger while you are still drawing on the pad.

### Local 1v1 (hotspot / Wi-Fi, no internet)

Home → **1v1 Hotspot / Wi-Fi** → lobby (`lan_lobby_screen`): the host turns on its Mobile Hotspot and taps Start Hosting; the rival joins that Wi-Fi and taps the room (auto-discovery: UDP beacon + probes of `.1` gateways, port `42421`; manual IP fallback).

* **Host-authoritative**: the host's `DuelController` runs the duel; `LanDuelHost` forwards its events reliably (ENet port `42420`, channel 0) plus a 10 Hz `SNAPSHOT` (channel 1). The client's `LanDuelClient` mirrors it (visual-only projectiles, display-only clock). Effects on both phones go through `DuelFx`.
* **Each phone recognizes its own runes** (CNN) and sends only the rune id (`CAST_REQ`).
* **Perspective**: the client flips every side (`LanProtocol.flip_side`), so on both phones the local player is side 0 at the bottom; no HUD / arena changes.
* **No pausing a 1v1** (the menu opens over the live match); leaving forfeits (sent before a graceful close); a dropped link (~5 s ENet timeout) ends the match as a disconnect; Rematch needs both players. LAN results are saved as `lan_wins` / `lan_losses` / `lan_draws`.

## 12. Visual feedback tuning (2026-12-22)

* **Floating combat text** is small and soft: `HudTheme.FLOAT_*` tokens (44 px font, 7 px outline), `Palette.calm` colours and a translucent `Palette.FLOAT_OUTLINE`. Popups stack in rows per side (at most 3 live), burn ticks merge into one label.
* **Cast glyph popup**: one compact size (`HudTheme.GHOST_SIZE` = 64 pt), centred in the drawing zone, faint (`GHOST_ALPHA` 0.28) and short (`GHOST_TIME` 0.4 s), whatever the stroke size was.
* **Phase banner**: `HudTheme.PHASE_BANNER_*` (40 px, thin soft outline); `CastBanner` is smaller and more transparent.
* **Transitions**: every page change, rematch and restart goes through `ScrollTransition` (`go` / `reload`); the duel countdown starts on `revealed`. A watchdog frees a stuck transition. End of duel: KO animation, HUD fade, result card slide.
