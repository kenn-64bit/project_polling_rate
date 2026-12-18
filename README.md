# Polling Rate

An offline 1v1 wizard duel for Android, built in Godot 4.3 (GDScript). You cast
spells by drawing runes with your finger. Both wizards stand still, so duels are
won by drawing speed, spell choice and timing.

- **Solo vs AI** with three difficulty levels: Apprentice, Adept and Archmage.
- **Local 1v1** between two phones over a mobile hotspot or shared Wi-Fi. No internet needed.
- **Retro PS1 look**, adjustable in Settings.

## Runes

Draw each rune anywhere on the arena in one stroke.

| Rune | Shape | Effect |
| --- | --- | --- |
| Fire | `^` | Fast fireball that burns |
| Water | `@` (spiral) | Soaks the rival and slows their casting |
| Lightning | `Z` | Quick strike, stronger on a soaked rival |
| Earth | `∞` | Heavy boulder that breaks shields |
| Aegis | `O` | Short shield; time it well for a perfect parry |

Every cast adds instability, and casting while overloaded backfires. Repeating the
same rune makes it weaker, so mix your spells.

## Run it

Open the folder in Godot 4.3, or use the command line:

```bash
godot --headless --path . --import   # first time only
godot --path .
```

On desktop, the mouse works as a finger.

Newer Godot versions may rewrite `project.godot` and add `.uid` files when they
open the project.

## Run the tests

Each test in `tests/` is a standalone script. Exit code 0 means it passed.

```bash
godot --headless --path . -s res://tests/test_combat_rules.gd
```

## Build for Android

Install the Android export templates and set the Java and Android SDK paths in the
Godot editor settings. Then:

```bash
mkdir -p build
godot --headless --path . --export-debug "Android" build/project-polling-rate-debug.apk
```

The `Android Release` preset reads its signing key from these environment variables:
`GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `GODOT_ANDROID_KEYSTORE_RELEASE_USER` and
`GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`. Never commit the key.

## Project layout

| Folder | Contents |
| --- | --- |
| `autoload/` | Global singletons: events, saves, audio, LAN session |
| `scripts/` | Combat rules, AI, rune recognizer, networking, UI helpers |
| `scenes/` | Screens, arena and HUD |
| `ps1/` | Retro maps, shaders, page transition and map baking tools |
| `resources/`, `assets/` | Spell data, audio, fonts, icons and the trained rune model |
| `ml_training/` | PyTorch training for the rune recognizer ([guide](ml_training/README.md)) |
| `tests/`, `tools/` | Headless tests and audio tools |

## Credits

- Music: "Sand Castles" by The Green Orbs
- Fonts: Fredoka and Inter
