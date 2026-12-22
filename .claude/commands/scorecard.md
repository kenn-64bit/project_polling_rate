---
description: Grade the current change with evals/scorecard.md (advisory; use a fresh session)
---
Read `evals/scorecard.md` and follow it exactly to grade the current change (`git diff` against the base branch plus untracked files).
Run `python3 tools/verify/verify.py --mode full` first and quote its RESULT line. Report the lowest score first, with `file:line` evidence.
