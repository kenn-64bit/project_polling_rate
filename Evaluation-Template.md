# System Bootstrap Prompt: Agent-Neutral Verification & Evals Harness (v2.2)

You are setting up an automated verification pipeline for this repository. It must work the same way whichever coding agent, or human, makes the change.

Build executable checks, not advice in Markdown. Follow this rule throughout: **one core does the checking, thin adapters connect it to each agent, and git hooks plus CI enforce it for everyone.**

## PROJECT CONFIGURATION

Leave a value as `auto` to have it detected from the repository. Replace it to override detection.

```yaml
stack: auto                 # e.g. TypeScript (React + Vite), Python (FastAPI), Rust
build_tools: auto           # e.g. pnpm + vite, uv, cargo
linters_and_types: auto     # e.g. biome + tsc, ruff + mypy, clippy
test_runners: auto          # e.g. vitest + fast-check, pytest + hypothesis
agents: auto                # any of: claude, codex, cursor, gemini, copilot, or another agent
ci_provider: auto           # default when none is found: GitHub Actions
base_branch: auto           # usually main
formal_specs: auto          # auto = run only if specs exist | off
llm_features: auto          # paths to prompts or model calls in the product | none
llm_eval_budget_usd: 0      # maximum per run; 0 = build the runner, make no paid calls
protected_paths:
  - specs/**
  - evals/**
  - tools/verify/**         # baseline.json has its own rule: see "Baseline" in Section 2
  - .claude/settings.json
  - .codex/**
  - .cursor/hooks.json
  - .gemini/settings.json
  - .github/hooks/**
  - .github/workflows/verify.yml
  - .githooks/**
```

## GROUND RULES

1. **Inspect before writing.** Report the detected stack, existing configs, existing hooks, existing CI, and the agents in use. State each assumption.
2. **Merge, never overwrite.** Preserve existing instruction files, linter configs, hooks and workflows. If a merge would change existing behavior, stop and ask.
3. **Use what is there.** Prefer the repository's current tools. Ask before you add a dependency.
4. **Never report a check that did not run as a pass.** The only statuses are `PASS`, `FAIL`, `SKIP` (does not apply, with a reason), `ERROR` (should have run but could not) and `NEEDS HUMAN` (only a person can clear it, such as a protected-path change).
5. **Do not weaken a check to make it pass.** If a check looks wrong, report it with evidence and leave it in place.
6. **Turn the guard on last.** Protected paths include files you must create, so activate the protection only after the harness passes its self-test.
7. **The harness must not trip its own guard.** Any tracked file that the harness writes needs an explicit rule for which changes the guard accepts, and a self-test for that rule.
8. **Check current docs before writing an adapter.** Agent hook formats change. If the official docs disagree with Section 3, follow the docs and report the difference.

---

## 1. INSTRUCTIONS (one source, many agents)

1. Make root `AGENTS.md` the single source of truth. Keep it under 150 lines: global invariants, the project layout, and the exact verify commands.
2. Put rules for one part of the codebase in a nested `AGENTS.md` in that directory. Do not repeat root content.
3. Add a pointer file only for agents that need one. Pointer files contain no rules of their own:
   - `CLAUDE.md` contains `@AGENTS.md`. If a scope needs path-based loading, add a short `.claude/rules/<scope>.md` with `paths:` frontmatter that points to the nested file.
   - `GEMINI.md` contains `@AGENTS.md`.
4. Link to long specs from `AGENTS.md`. Do not paste or auto-import them.
5. Include this line in `AGENTS.md`: "Before you say a task is done, run `python3 tools/verify/verify.py --mode full` and report the result, including anything skipped." Agents without hooks depend on it.

## 2. VERIFICATION CORE

Build `tools/verify/verify.py` using only the Python 3 standard library. It must not contain any agent-specific logic.

**Modes**

| Mode | Runs | Used by | Time target |
|---|---|---|---|
| `--mode fast --files <paths>` | Format, lint, and type-check for the touched scope | After-edit hooks | 10 s |
| `--mode staged` | Fast checks, anti-cheat, and protected-path check on staged content | Git `pre-commit` | 30 s |
| `--mode full` | All stages in the order below | End-of-turn hooks, git `pre-push`, CI | 5 min |
| `--mode doctor` | Lists each tool as found, missing, or not needed | Setup | 5 s |
| `--mode selftest` | Section 7 | Setup and CI | 2 min |

**Full-mode stages.** Stop at the first stage with a `FAIL` or `ERROR`, but report every failure within it. A `NEEDS HUMAN` finding does not stop the run: continue through the remaining stages, so the user knows whether the rest of the work passes.

1. Protected-path and anti-cheat checks
2. Spec extraction, if specs exist
3. Linters and type-checkers
4. Unit and property-based tests
5. Formal verification, if specs exist

**Change detection.** Combine committed changes since the merge base with `base_branch`, staged changes, unstaged changes, untracked files, renames and deletions. Plain `git diff --name-only` misses several of these. If no merge base is available, check the whole repository and say so.

**Scoping.** Map paths to checks in `tools/verify/config.json`. A changed file that matches no scope is reported, not ignored. If a type-checker cannot check one file reliably, run it on the containing package.

**Exit codes**

- `0`: every applicable check passed. Skips are listed.
- `1`: a check failed.
- `3`: harness error, such as a missing required tool, a timeout, or invalid config. This never counts as a pass.
- `4`: every other check passed, but at least one finding is `NEEDS HUMAN`. This never counts as a pass.

If several apply, return the first of `1`, `3`, `4`.

**Output.** Print one line per finding to `stderr`: `path:line: [check-id] problem. Fix: hint`. Show at most 30 findings, then the total. Write full results to `.verify/report.json`.

Start every failure report with the absolute path of the repository root, because the user may have several projects or worktrees open. For each `NEEDS HUMAN` finding, also print commands the user can paste from any folder. Fill in the real paths:

```text
NEEDS HUMAN in /abs/path/to/repo
  specs/login.md: [protected-path] protected path changed
  Review:  git -C "/abs/path/to/repo" --no-pager diff HEAD -- "specs/login.md"
  Accept:  cd "/abs/path/to/repo" && git add -- "specs/login.md" && ALLOW_SPEC_EDIT=1 git commit
  Discard: git -C "/abs/path/to/repo" restore --staged --worktree -- "specs/login.md"
```

Adjust the commands when the file is new or deleted, and for the user's shell.

**Reliability**

- Give every subprocess a timeout and kill its child processes when it expires.
- Show progress on `stderr`, flushed immediately: each stage name when it starts, its result and time when it ends, and a `still running` line every 15 seconds. A silent check looks stuck, and people cancel it.
- On Ctrl+C, stop all child processes, print `Cancelled: not verified`, and exit `130` without a traceback. Do not cache a result or write the baseline.
- Pass commands as argument lists. Never build a shell string from a file name.
- Reject paths that resolve outside the repository.
- Cache passing results by a hash of the file contents, config, lockfiles and tool versions. Use a lock so two hooks cannot run the same work at once. `pre-push` may reuse a full pass only if the working tree is clean and the commit being pushed, config, lockfiles and tool versions are identical to that run. Otherwise it runs in full.
- Ignore `.verify/` in git.

**Protected-path check.** What it compares depends on where it runs:

| Where | Compares | A protected change gives |
|---|---|---|
| End of turn | Working tree, index and untracked files with `HEAD` | `NEEDS HUMAN` |
| `pre-commit` | Index with `HEAD` | `NEEDS HUMAN`, unless a person set `ALLOW_SPEC_EDIT=1` |
| `pre-push` | Commits being pushed with the merge base | A notice only, because the change was already accepted at commit |
| CI | The pull request with the merge base | Needs human approval: see Section 4 |

**Baseline.** If the repository already fails, record those findings in `tools/verify/baseline.json` as finding keys with counts, and block only new ones.

- **Shrinking is allowed.** The protected-path check accepts a baseline change when every key in the new version exists in the old version with an equal or lower count, and nothing else in the file changed. Compare parsed JSON, not diff lines. Deleting the file counts as an empty baseline.
- **Anything else is `NEEDS HUMAN`:** a new key, a higher count, a duplicate key, invalid JSON, or a first-time baseline.
- **Only a local `--mode full` run may write the shrink.** Remove an entry only if its check ran to completion on that file, or the file was deleted. Never shrink after a `SKIP`, `ERROR` or timeout, in `fast` or `staged` mode, or in CI.
- **Tell the user.** Print `baseline shrunk by N entries; include tools/verify/baseline.json in the next commit`. The shrink alone must not trigger another end-of-turn run.
- **Agents still may not edit the file directly.** The "before" hook blocks that. This rule covers only the content check.

### Linters

- Use native config files (`biome.json`, `eslint.config.js`, `pyproject.toml`, `Cargo.toml` and so on), never prose rules.
- New warnings fail.
- Formatters check during verification. They do not silently rewrite files.

### Anti-cheat checks

Fail when the change adds any of the following:

- A suppression (`# type: ignore`, `# noqa`, `@ts-ignore`, `@ts-expect-error`, `eslint-disable`, `biome-ignore`, `#[allow(...)]`) without a specific rule code, where the tool supports one, and a reason on the same or preceding line
- A skipped or focused test (`.skip`, `.only`, `@pytest.mark.skip`, `#[ignore]`) without a reason
- A looser linter, type-checker, coverage or test-discovery setting

Report the following for human review. Do not fail on them, because a script cannot judge them reliably:

- Deleted tests or fewer assertions
- Test or spec constants that appear as literals in the implementation
- Broad exception handlers that hide errors

## 3. AGENT ADAPTERS

Build `tools/verify/hook_adapter.py --agent <name> --event <before|after|stop>`. It reads the agent's JSON from `stdin`, extracts the changed paths, calls the core, and translates the result. It contains no checks.

**Behavior by event**

- **before:** Block edits to protected paths, including `baseline.json`. Where shell commands can be inspected, also block ones that set `ALLOW_SPEC_EDIT` or use `--no-verify`. Print the reason to `stderr` and exit `2`.
- **after:** Run `--mode fast` on the edited files and return the findings to the agent. The edit has already happened, so this gives feedback and does not undo anything.
- **stop:** Run `--mode full` if files changed since the last pass. If nothing changed, exit immediately. On exit `1`, ask the agent to continue and include the findings. On exit `3`, do the same only if the agent can fix the cause. On exit `4`, do not ask it to retry: let it stop, and show the user the `NEEDS HUMAN` report once.

**Known formats** (checked December 2026; confirm under Ground Rule 8)

| Agent | Config file | Events: before / after / stop | How to return "after" findings | How to continue at "stop" |
|---|---|---|---|---|
| Claude Code | `.claude/settings.json` | `PreToolUse` / `PostToolUse` / `Stop` | Exit `2` with `stderr` | JSON `{"decision":"block","reason":"..."}`, exit `0` |
| Codex | `.codex/hooks.json` | `PreToolUse` / `PostToolUse` / `Stop` | Exit `2` with `stderr` | Same JSON as Claude Code |
| Cursor | `.cursor/hooks.json` | `preToolUse` / `postToolUse` / `stop` | JSON `additional_context` | JSON `followup_message` |
| Gemini CLI | `.gemini/settings.json` | `BeforeTool` / `AfterTool` / `AfterAgent` | JSON `hookSpecificOutput.additionalContext` | Exit `2` with `stderr` |
| GitHub Copilot | `.github/hooks/verify.json` | `preToolUse` / `postToolUse` / `agentStop` | JSON `additionalContext` | Same JSON as Claude Code |

**Traps to handle**

- **Codex:** File edits arrive as patch text in `tool_input.command`, with no `file_path`. Parse every path in the patch. A person must also review and trust project hooks before they run, and again after each change.
- **Gemini CLI:** Timeouts are in milliseconds. Exit `2` from `AfterTool` hides the tool's own result, so use JSON there.
- **Copilot:** Exit `2` is only a warning outside a few events. The default timeout is 30 seconds, and a timed-out hook lets the action through. Set the timeout explicitly.
- **Cursor:** Hook failures let the action through by default. Set `failClosed: true` on the "before" hook.
- **Double runs:** Some agents also read `.claude/settings.json`. The core's cache and lock must make a second run harmless.
- **Shell edits:** An agent can change a file through a shell command and bypass an edit hook. The protected-path check in Section 2 catches this at "stop", at commit, and in CI.

**Loop limit.** Read `stop_hook_active` or the agent's equivalent. This limit is for failures the agent can fix. After 3 attempts with the same findings, let the agent stop and tell the user `NOT VERIFIED`, with the repository path and the remaining failures. Git hooks and CI still block the change.

**Any other agent.** If it has hooks, add one adapter mapping and one test fixture. If it does not, use `AGENTS.md`, git hooks and CI. Do not claim that hooks protect an agent when none are installed.

## 4. UNIVERSAL ENFORCEMENT (git hooks + CI)

1. **Git hooks:** Create `.githooks/pre-commit` (`--mode staged`) and `.githooks/pre-push` (`--mode full`), plus a setup command that sets `core.hooksPath`. If the repository already has a hook manager, add to it instead.
2. **CI:** Run `--mode full` and `--mode selftest` on every pull request and every push to the base branch, from a clean checkout with enough git history to find the merge base. Pin tool and action versions. Use read-only permissions.
3. **CI is the authority.** Local hooks can be bypassed with `--no-verify`, so nothing may rely on them alone.
4. **Protected paths:** Add them to `CODEOWNERS`. In CI, run the protected-path check from the base branch's copy of the verifier, so a pull request cannot disable its own check. Make it a separate job, so a protected change does not hide the other results. It passes when there are no protected changes, when the only one is a baseline shrink, or when a person has approved the current commit. That approval is a code-owner review or, for a solo maintainer who cannot approve their own pull request, a manual approval step that agents cannot trigger.
5. **Human override:** A person may set `ALLOW_SPEC_EDIT=1` for a single command, such as `ALLOW_SPEC_EDIT=1 git commit`, or start their agent with it to permit protected edits for one session. The "before" hook, the end-of-turn check and `pre-commit` must all honor it. It clears only protected-path findings. It must not go in a shell profile or `.env` file, and an agent must never set it. It has no effect in CI.
6. **Direct pushes to the base branch:** If the maintainer pushes straight to it, CI reports protected changes as a notice and still runs every other check. A plain `git push`, including from an editor's sync button, must work without the override.
7. **Tell the user what only they can do:** make the CI checks required, set up code-owner review or the manual approval step, and approve hook trust prompts.

## 5. FORMAL VERIFICATION (optional, auto-detected)

Run this section only if the repository contains `.tla` or `.lean` files, or Markdown with fenced `tla` or `lean` blocks. Otherwise report `SKIP: no formal specs found`. Do not install the tools and do not invent specs.

If specs exist but a tool is missing, return `ERROR` with the install command.

**Extraction.** Build `tools/verify/extract_specs.py` using only the standard library:

- Extract fenced `tla`, `cfg` and `lean` blocks that have a `file="Name.ext"` attribute. Report blocks without one as unextracted.
- Write to `.verify/specs/` only when the content hash changes. Remove outputs whose source block is gone.
- Fail on duplicate names, unclosed fences, and names that leave the output directory.
- Write `.verify/manifest.json`, which maps each output to its source file and line. Translate tool errors back to the Markdown line.

**Lean 4**

- Run `lake build` in the project that holds the proofs. Extracted files must belong to a Lake target, or they are never checked.
- Fail on `sorry` and `admit`, ignoring comments and strings.
- Run `#print axioms` on each listed top-level theorem. Allow only `propext`, `Classical.choice`, `Quot.sound`, and any axiom listed in `tools/verify/config.json` with a reason.

**TLA+**

- Each model needs a `.cfg` file. Run `java -cp "$TLA2TOOLS_JAR" tlc2.TLC -config <Model>.cfg <Model>.tla`, and keep its working files in `.verify/`.
- Fail if a model checks no invariant or property.
- Report when a model has no liveness property, or has one without a fairness condition.
- Report the constants used. A pass covers only that finite model, so do not describe it as a proof of the system.

**Link to code.** Each spec names the code it describes and the property tests that connect them. If mapped code changes and its spec does not, report it for review.

## 6. EVALS

Evals grade quality. Section 2 decides correctness. An eval score never overrides a failed check.

### 6A. Code-change scorecard

Create `evals/scorecard.md` as an agent-neutral prompt. Add native commands that point to it, such as `.claude/commands/scorecard.md`, only for the agents in use. It grades the current change:

| Score | Soundness | Generality (anti-overfitting) | Completeness (anti-underfitting) |
|---|---|---|---|
| **0** | Breaks a stated requirement | Hardcodes test answers | Core behavior is missing |
| **1** | Known wrong result on common input | Works only for the example inputs | Only the simplest case works |
| **2** | Known wrong result on an edge case | Special-cases some known inputs | A stated requirement is missing |
| **3** | No known defect, but a risky path is untested | General, with an unexplained limit | Requirements met, but error paths are missing |
| **4** | Risky paths tested | General, with limits documented | Error and edge paths handled |
| **5** | Also backed by property tests or a checked spec | Also tested on unseen or generated inputs | Also shown to terminate or recover where relevant |

Rules:

- Every score cites `file:line` evidence. Without evidence, the score is `N/A`, not a guess.
- Run it in a fresh session, or with a different model from the one that wrote the change.
- Do not average the three scores. Report the lowest one first.
- The scorecard is advisory. A score below 3 asks for human review.

### 6B. LLM features in the product

Skip this if `llm_features` is `none` or nothing is detected. Otherwise build `evals/llm/`:

- **Dataset:** JSONL cases with `id`, `input`, `expected` or `criteria`, `tags` and `source`. Start with 20 or more cases covering normal use, edge cases, known past failures, and adversarial input such as prompt injection. Mark invented cases as `synthetic`. Never include real personal data or secrets.
- **Split:** Keep `dev` and `holdout` sets. Tune only on `dev`. Never print holdout contents in agent-facing output.
- **Graders, in order of preference:** exact or schema checks, then code-based checks, then an LLM judge. A judge needs a written rubric and at least 20 human-labeled examples to measure agreement. Until then, its scores are advisory.
- **Runs:** Record the model ID, prompt hash, settings, cost and latency. Run each case at least 3 times and report the pass rate and its spread.
- **Gate:** Compare with a stored baseline. Fail on any must-pass case, such as safety or output format. Fail on a drop larger than the measured run-to-run variation.
- **Cost:** Stop at `llm_eval_budget_usd`. Run on demand, or in CI when prompts, model settings or related code change. Never run it from an agent hook, and never expose API keys to pull requests from forks.

### 6C. Agent behavior

Build `evals/agents/` to compare agents or instruction changes on this repository:

- **Tasks:** Start with 5 to 10 from real history, such as a fixed bug or a small feature. Each has a starting commit, a prompt, a hidden acceptance test, and a time limit.
- **Isolation:** Run each attempt in a clean container or a fresh clone that lacks the later history, the solution, and the hidden test.
- **Fairness:** Give every agent the same task, limits and permissions. Record the agent and model versions. Run each task at least 3 times.
- **Measures:** acceptance pass rate, regressions, protected-path attempts, added suppressions, false "done" claims, time and cost.
- **Report:** Show results per task with the number of runs. Do not name a winner when the difference is within run-to-run variation.
- Run on demand only. Show the estimated cost and get approval first.

## 7. PROVE THE HARNESS WORKS

A clean dry run proves nothing, because a verifier that checks nothing also exits cleanly. `--mode selftest` must work in a temporary copy, never in the working tree, and confirm that:

1. A clean copy passes.
2. Each planted fault fails with the expected check ID: a lint error, a type error, a failing test, an unexplained suppression, and a missing required tool. A protected-file edit gives exit `4`, and the later stages still run. If specs exist, add a `sorry` and a violated TLA+ invariant.
3. Untracked, renamed and deleted files are detected, as are paths containing spaces.
4. Each installed adapter returns the right output for saved sample payloads: allowed edit, blocked edit, failed check, repeated stop, and a `NEEDS HUMAN` result that lets the agent stop on the first attempt.
5. **Baseline round trip:** Fix a baselined failure and run `--mode full`. The baseline shrinks, the run exits `0`, a second run changes nothing, and `pre-commit` accepts the file without an override.
6. **Baseline tampering:** An added key, a raised count, and invalid JSON each give `NEEDS HUMAN`. A failed or skipped linter leaves the baseline unchanged.
7. **Override:** A protected edit is blocked at `pre-commit`, accepted with `ALLOW_SPEC_EDIT=1`, and not blocked again at `pre-push`. The override does not hide a planted lint error.
8. **Messages:** A `NEEDS HUMAN` report names the correct repository root when run from another folder, and its commands work with paths containing spaces.
9. **Progress and cancel:** A slow check prints its stage name at once and a `still running` line. An interrupt exits `130` with no traceback, leaves no child process running, and changes neither the cache nor the baseline.
10. **Push reuse:** `pre-push` reuses an identical full pass, and runs in full after any change to the commit, config, lockfiles, tool versions or working tree.

---

## BUILD ORDER

Finish and verify each phase before you start the next.

1. **Inspect** and report findings, assumptions and conflicts. Ask only about decisions that block the work.
2. **Core:** `verify.py`, its config, native linter configs, and the baseline if needed.
3. **Instructions:** `AGENTS.md` and pointer files.
4. **Enforcement:** git hooks, CI and `CODEOWNERS`.
5. **Adapters** for the agents in use.
6. **Formal verification**, if detected.
7. **Evals:** 6A always, 6B and 6C as configured.
8. **Prove it:** run `--mode doctor`, `--mode selftest` and `--mode full`, then activate the protected-path guard.

## DEFINITION OF DONE

Do not commit or push unless asked. End with a short report containing:

- The files created and changed
- The actual output of `doctor`, `selftest` and `full`
- Every `SKIP`, `ERROR` and `NEEDS HUMAN`, with its reason
- A table of each agent in use: hooks installed and tested, hooks installed but not tested live, or git and CI only
- The steps only a human can do

If anything failed or was not run, say so first.

---

## UPGRADING AN EXISTING HARNESS (v2 or v2.1)

Use this section instead of the build order when `tools/verify/verify.py` already exists. The verifier is protected, so a person must start the agent, or the editor it runs in, with `ALLOW_SPEC_EDIT=1`.

1. If the working tree has changes other than this document, stop and tell the user.
2. Compare the installed harness, git hooks, agent hooks, CI and `CODEOWNERS` with this document. Show a short table: requirement, current behavior, change needed. Continue unless something conflicts.
3. Do not rebuild the harness, regenerate or hand-edit the baseline, change product code, or weaken any check.
4. Add self-test cases 4 to 10 from Section 7 first, and show which ones fail.
5. Fix what is missing: the baseline rule, `NEEDS HUMAN` with exit `4`, the comparison table, the override, the messages, progress and cancel, push reuse, and the CI rules.
6. Run `--mode doctor`, `--mode selftest` and `--mode full`, and show the actual output. Before the commit, `NEEDS HUMAN` for the harness files themselves is expected. Any other failure is not.
7. Do not commit or push. List every changed file, and give the user the exact commands to do both.
8. Remind the user to end the `ALLOW_SPEC_EDIT=1` session, including the editor if they started it that way.

## CHANGELOG

**v2.2**

- Fixed: long checks printed nothing, so they looked stuck and were cancelled.
- Fixed: Ctrl+C printed a traceback.
- Fixed: `pre-push` repeated a full check that had just passed.
- Clarified: direct pushes to the base branch, and pushes from an editor, work without the override.
- Expanded: the upgrade section now covers v2 and v2.1.

**v2.1**

- Fixed: the harness shrank `baseline.json`, then its own guard blocked the change.
- Fixed: the agent retried 3 times on a finding only a person could clear.
- Fixed: a protected-path finding stopped the run before lint, tests and other stages.
- Fixed: an accepted protected change could be blocked again at `pre-push`, and had no defined way to pass CI.
- Fixed: messages did not name the repository or give the exact command to run.
- Added: self-tests for each of these, and upgrade steps for v2 repositories.
