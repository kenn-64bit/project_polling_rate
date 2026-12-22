# tests/: headless Godot tests

Each `test_*.gd` is a standalone `SceneTree` script (exit 0 = pass). `verify.py --mode full` runs them all, in a scratch copy of the
project with a custom user dir (never the repo, never your real `user://`). Run one by hand only inside that copy:
`godot --headless --path .verify/godot -s res://tests/test_x.gd`.

- A `-s` script must **not name `class_name` types that use autoloads** (DuelController, ResultOverlay, UiStyle, ...): compiling them before the
  autoloads exist fails. Access those untyped with `get()` / `call()`. Pure classes (WizardState, CombatRules, EchoDecay, StarRating, AiPolicy,
  ProfileData, MatchTimer, SpellRegistry, RuneRecognizer) are fine. Autoloads are read with `root.get_node("SaveManager")`.
- After adding / renaming a `class_name`, `verify.py` re-imports automatically (stale class cache => "Could not find type").
- A test that cannot run prints `SKIP: <reason of at least 10 characters>` (reported as SKIP, never PASS). Never skip to get green.
- `test_rune_recognizer` has a 2 ms average gate; under machine load it can fail without a code change. Re-run before suspecting a regression.
- Keep assertions meaningful: do not copy expected constants out of the implementation; test behavior and invariants.
