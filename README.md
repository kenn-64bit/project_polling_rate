<p align="center">
  <img src="assets/readme/banner.png" alt="Polling Rate — A Cozy Wizard Duel" width="100%" />
</p>

<p align="center">
  <img src="assets/polling-rate-icon-v7/icon7-192.png" alt="Polling Rate App Icon" width="112" />
</p>

<h1 align="center">Polling Rate</h1>

<p align="center">
  <strong>A cozy, offline-first 1v1 wizard duel for Android — built in Godot 4.6.</strong><br />
  Draw single-stroke runes with your finger, weave elemental combos, and outpace your rival in a retro PS1 world.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Godot-4.6-478cbf?style=flat-square&logo=godotengine&logoColor=white" alt="Godot 4.6" />
  <img src="https://img.shields.io/badge/Platform-Android-3ddc84?style=flat-square&logo=android&logoColor=white" alt="Android" />
  <img src="https://img.shields.io/badge/Gesture_Tracking-1D--CNN-8b5cf6?style=flat-square" alt="1D-CNN Gesture Tracking" />
  <img src="https://img.shields.io/badge/Visuals-Retro_PS1-d97706?style=flat-square" alt="Retro PS1" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" /></a>
</p>

---

## About the Game

In **Polling Rate**, both wizards stand their ground. There is no movement stick and no button mashing — duels are won entirely through **drawing speed, spell choice, elemental synergy, and timing**.

- **Solo vs AI** — Sharpen your casting against three distinct difficulty tiers: **Apprentice**, **Adept**, and **Archmage**.
- **Local 1v1** — Challenge a friend face-to-face over a mobile hotspot or shared Wi-Fi. Completely offline, with no servers or internet required.
- **Grimoire Practice** — Test your strokes freely on the practice pad before stepping into a duel.

---

## The Five Runes

Every spell is cast by sketching a **single continuous stroke** anywhere on the arena. Recognition triggers the instant your finger lifts.

| Rune | Stroke | Role & Effect |
| :--- | :---: | :--- |
| **Fire** | **^** | A fast fireball that scorches and burns the rival |
| **Water** | **@** | A spiral wave that soaks the rival and slows their casting |
| **Lightning** | **Z** | A snappy strike that deals bonus damage against a soaked rival |
| **Earth** | **∞** | A heavy boulder built to shatter enemy shields |
| **Aegis** | **O** | A brief protective barrier — time it right for a **perfect parry** |

### Duel Rhythm

- **Instability & Overload** — Every cast builds magical instability. Pushing your luck while overloaded causes your spell to backfire.
- **Spell Variety** — Repeating the same rune weakens its impact, rewarding creative spell sequences and counter-play.

---

## 1D-CNN Gesture Tracking

Runes are recognized entirely **on-device** by a lightweight **1D Convolutional Neural Network (1D-CNN)** built specifically for fast finger strokes:

- **Raw Touch Capture** — Unaccumulated touch sampling preserves sharp corners and rapid flicks, even during frantic exchanges.
- **Instant & Offline** — With roughly 4.2k parameters running natively inside Godot, each stroke is classified in **under 1 millisecond** with zero network latency or external plugins.
- **Smart Fizzle Gating** — Each stroke is resampled, normalized for scale while preserving aspect ratio, and scored across all five runes plus a dedicated *noise* class. Ambiguous scribbles or low-confidence strokes fizzle cleanly instead of casting the wrong spell.

---

## Retro PS1 Visuals

Polling Rate pairs cozy fantasy charm with an authentic **PlayStation 1 rendering pipeline** crafted in Godot 4.6:

- **Signature PS1 Artifacts** — Low-resolution 3D viewport scaling, clip-space vertex snapping (*polygon wobble*), affine texture warping, 15-bit color quantization with 4×4 Bayer dithering, and atmospheric distance fog.
- **Living Environments** — Swaying foliage, flowing water, warm volumetric sunbeams, and pixelated scroll page transitions across handcrafted arenas including **The Lakeside**, **Jungle Clearing**, and **Town Square**.
- **Customizable in Settings** — Choose between **Low**, **Medium**, and **High** presets (with automatic device detection) and toggle individual retro effects—world, wizards, spells, wobble, warp, dithering, and fog—to dial in your favorite look.

---

## Credits

- **Music** — *"Sand Castles"* by The Green Orbs
- **Fonts** — Fredoka and Inter

---

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for details.
