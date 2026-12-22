# AGENTS.md: Polling Rate

Offline-first, portrait Android 1v1 **static** wizard-duel game. Godot **4.3 syntax** (GDScript, `gl_compatibility`), PS1-style
3D. Draw-to-cast: five runes (^ @ Z ∞ O), each one stroke, recognized by a tiny CNN in pure GDScript. Solo vs AI or local 1v1
over hotspot/Wi-Fi. This file is the single source of truth for every coding agent. Detailed design lives in `docs/game/`.

## Invariants (never break these)
- **Offline-first**: no internet, saves only in `user://` (`profile.json` v2 via `SaveManager`). No network code outside `scripts/net/`.
- **Static combat**: wizards never move. No walking, strafing or positional dodging.
- **Draw-to-cast**: no cast buttons; one stroke = one rune = one standalone spell; recognizer gates are noise / p < 0.75 / margin < 0.15.
- **Fairness caps**: no hit above 28% of `CombatRules.MAX_HP`; every spell is telegraphed and counterable; `MAX_HP` is the one pacing knob.
- **Anti-spam, no hard limits**: Arcane Stability (decay 14 %/s) and Echo Decay. From the 3rd repeat a spell keeps only plain damage
  (no stagger / interrupt / shield break / statuses / reactions); the 4th attack in a row backfires. Details: `docs/game/design.md` §5.
- **One graphics look**: PS1 low-res world and wizards, HD spell overlay, no per-part toggles. Constants in `ps1/` are approved: do not re-tune.
- **Settings**: stepped choices and toggles only (no sliders), saved through `SaveManager.set_setting`.
- **Every page change** (including rematch / restart) goes through `ScrollTransition.go` / `.reload`; never `change_scene_to_file` directly.
- The LAN wire format is versioned (`LanProtocol.PROTOCOL_VERSION`): change a message schema => bump it and update `tests/test_lan_protocol.gd`.
- Typed GDScript only (`untyped_declaration` is an error). No `@warning_ignore` / `# noqa` / skipped tests without a code and a reason.

## Layout
`autoload/` singletons (EventBus, GameState, SaveManager, AudioManager, LanSession) · `scripts/combat/` pure rules + `DuelController`
· `scripts/ai/` `WizardAI` + pure `AiPolicy` · `scripts/net/` LAN · `scripts/ui/` HUD theme + `UiKit` · `scripts/recognizer/` CNN
· `scenes/{main,arena,ui}/` · `ps1/` PS1 look, maps, `ScrollTransition` · `resources/` spells + `ProfileData` · `ml_training/` PyTorch
(Python) · `tests/` headless Godot tests · `tools/verify/` verification harness · `evals/` scorecard + agent evals.
Full tree: `docs/game/architecture.md`. Design, rules and screen layout: `docs/game/design.md`. Plan and commands: `docs/game/milestones.md`.
Rune recognition: `RUNE_RECOGNITION.md`. LAN: `LAN_HOTSPOT_1V1_IMPLEMENTATION.md` (local notes, not committed).

## Verify (exact commands)
```
bash tools/verify/setup.sh                       # once: tools venv (ruff, gdtoolkit) + git hooks
python3 tools/verify/verify.py --mode doctor     # which tools are found / missing
python3 tools/verify/verify.py --mode fast --files <paths>   # lint + parse of touched files (after-edit hook)
python3 tools/verify/verify.py --mode staged     # pre-commit
python3 tools/verify/verify.py --mode full       # everything: anti-cheat, lint, parse, all tests/test_*.gd
python3 tools/verify/verify.py --mode selftest   # proves the harness catches planted faults
```
Before you say a task is done, run `python3 tools/verify/verify.py --mode full` and report the result, including anything skipped.

Statuses are `PASS`, `FAIL` (exit 1), `SKIP` (with reason), `ERROR` (could not run; exit 3) and `NEEDS HUMAN` (only a person can clear it, e.g. a
protected-path change; exit 4). Never report a skipped, errored or NEEDS HUMAN check as passed; on exit 4 stop and show the user the report once.
Do not weaken a check, baseline, config or test to get green: report it with evidence instead.

## Rules for working here
- **Never open this repo in Godot 4.6** (only 4.6.3 is installed; the project targets 4.3 and 4.6 rewrites files). `verify.py` runs Godot in a
  scratch copy (`.verify/godot/`) with a custom user dir, so tests never touch your real `user://profile.json`. Set `GODOT_BIN` to override.
- Add or change a test with every behavior change (`tests/test_*.gd`, headless `SceneTree` scripts; see `tests/AGENTS.md`).
- New or edited GDScript must pass `gdlint` and `gdformat --line-length 160`. Old findings are in `tools/verify/baseline.json` (it may only shrink).
- Protected paths (`evals/**`, `tools/verify/**`, `.githooks/**`, CI, hook configs) need a human: if a hook blocks an edit, stop and ask.
  Never set `ALLOW_SPEC_EDIT=1` yourself.
- Do not commit or push unless asked. Keep private notes and keys out of git (`.gitignore`).

## Scopes with their own rules
`tests/AGENTS.md` · `ps1/AGENTS.md` · `ml_training/AGENTS.md` · `tools/verify/AGENTS.md`
