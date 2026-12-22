# Code-change scorecard (advisory)

Grade the **current change** (`git diff` against the base branch, plus untracked files) on three independent axes. This file is an
agent-neutral prompt: run it in a **fresh session, or with a different model from the one that wrote the change**. It never overrides
`python3 tools/verify/verify.py --mode full`: a failed check stays failed whatever the scores say.

## Axes (0-5)

| Score | Soundness | Generality (anti-overfitting) | Completeness (anti-underfitting) |
|---|---|---|---|
| **0** | Breaks a stated requirement | Hardcodes test answers | Core behavior is missing |
| **1** | Known wrong result on common input | Works only for the example inputs | Only the simplest case works |
| **2** | Known wrong result on an edge case | Special-cases some known inputs | A stated requirement is missing |
| **3** | No known defect, but a risky path is untested | General, with an unexplained limit | Requirements met, but error paths are missing |
| **4** | Risky paths tested | General, with limits documented | Error and edge paths handled |
| **5** | Also backed by property tests or a checked spec | Also tested on unseen or generated inputs | Also shown to terminate or recover where relevant |

## Rules
1. Every score cites `file:line` evidence (for this repo: GDScript in `scripts/`, `scenes/`, `autoload/`, tests in `tests/`). No evidence => the
   score is `N/A`, never a guess.
2. Do not average. Report the **lowest** score first, then the other two.
3. A score below 3 asks for human review. The scorecard is advisory.
4. Look for what the change could break that no test covers: LAN wire format (`LanProtocol.PROTOCOL_VERSION`), `user://` save compatibility
   (`ProfileData`), the fairness caps (28% HP hit cap, no hard cooldowns), static combat, offline-only behavior, 4.3 syntax.
5. Check the tests test behavior: constants copied from the implementation into a test, deleted tests or fewer assertions, `SKIP`s, loosened
   gates (`tools/verify/verify.py` lists these under REVIEW).

## Output format
```
LOWEST: <axis> = <n>  (<one line why>) <file:line>
Soundness:    <n>  evidence: <file:line> ...
Generality:   <n>  evidence: <file:line> ...
Completeness: <n>  evidence: <file:line> ...
Needs human review: yes/no (<why>)
```
Run `python3 tools/verify/verify.py --mode full` first and quote its RESULT line; do not grade a change that does not pass it without saying so.
