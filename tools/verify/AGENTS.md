# tools/verify/: the verification harness (protected path)

`verify.py` is the single core (Python 3 stdlib only, no agent logic). `hook_adapter.py` maps Claude Code hook JSON onto it. Config:
`config.json`; findings that existed before the harness: `baseline.json` (it may shrink automatically and grows only via
`--update-baseline --approved-by <human>`). Everything here is a protected path: agents do not edit it; a human does, with `ALLOW_SPEC_EDIT=1`.
- `verify.py --mode selftest` builds a throwaway fixture repo, plants faults, and checks the right check ID fails. Run it after any change here.
- Godot always runs in `.verify/godot/` (scratch copy); `.verify/` is git-ignored.
- Add a new agent by adding one adapter mapping plus fixtures under `fixtures/<agent>/`; do not put checks in adapters.

## v2.2 behavior (read before changing the verifier)
- Exit codes: `0` pass, `1` fail, `3` harness error, `4` NEEDS HUMAN, `130` cancelled (Ctrl+C: children killed, no cache or baseline write). The first of 1, 3, 4 wins.
- `--where turn|precommit|prepush|ci` says what the protected-path check compares: working tree vs HEAD, index vs HEAD, pushed commits vs merge base
  (a notice only), or "left to the separate CI job". Default: `full` = turn, `staged` = precommit. `--mode protected --base <ref> [--notice]` is the CI job.
- `baseline.json` changes without a human only if it is a pure shrink (`baseline_change_ok`, parsed JSON). Only a local `--mode full` run writes the shrink,
  and only for entries whose check completed on that file (or whose file is gone). Agents still cannot edit the file: the "before" hook blocks it.
- The human override (the env var named above) clears only protected-path findings, never in CI. The "before" hook also blocks shell commands that
  mention it or use `--no-verify`, so do not write that variable into a shell command.
- `pre-push` reuses a full pass only for a clean tree with the same HEAD, config, lockfiles and tool versions (`.verify/full_pass.json`).
- Progress goes to stderr (`stage:` lines, `still running` every 15 s; `VERIFY_HEARTBEAT_SECONDS` changes it for tests).
- The selftest scrubs the override and `CI` from its fixture runs; keep doing that, or a human's session leaks into the fixtures.
