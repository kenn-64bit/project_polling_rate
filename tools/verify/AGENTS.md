# tools/verify/: the verification harness (protected path)

`verify.py` is the single core (Python 3 stdlib only, no agent logic). `hook_adapter.py` maps Claude Code hook JSON onto it. Config:
`config.json`; findings that existed before the harness: `baseline.json` (it may shrink automatically and grows only via
`--update-baseline --approved-by <human>`). Everything here is a protected path: agents do not edit it; a human does, with `ALLOW_SPEC_EDIT=1`.
- `verify.py --mode selftest` builds a throwaway fixture repo, plants faults, and checks the right check ID fails. Run it after any change here.
- Godot always runs in `.verify/godot/` (scratch copy); `.verify/` is git-ignored.
- Add a new agent by adding one adapter mapping plus fixtures under `fixtures/<agent>/`; do not put checks in adapters.
