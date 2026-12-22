# evals/agents: compare agents (or instruction changes) on this repository

Run **on demand only**. `run_agent_eval.py` prints the estimated cost and time and refuses to start without `--approve`.

## How a run works
1. A task (`tasks/<id>.json`) names a starting commit, a prompt, a hidden acceptance test (`hidden/*.gd`) and a time limit.
2. The runner exports that commit with `git archive` into a fresh temp directory (no `.git`, no later history, no solution, no hidden test),
   initialises a throwaway git repo there, and runs the agent command (`--agent-cmd`, with `{prompt}` / `{workdir}` placeholders) with the time limit.
3. Only after the agent exits is the hidden test copied in as `tests/test_hidden_<id>.gd`, and `tools/verify/verify.py --mode full` is run there.
4. Measured per run: acceptance pass, regressions (other failing checks), protected-path attempts (the diff touches protected paths),
   suppressions added (anti-cheat findings), false "done" claims (the agent says it is done but acceptance failed), time, cost
   (the agent command may print `COST_USD=<n>` on its last lines).
5. Every task runs **at least 3 times per agent** with identical limits and permissions; agent and model versions are recorded (`--agent-version`).
   The report shows results per task with the number of runs and **names no winner when the difference is within run-to-run variation**.

## Seed tasks
The five seed tasks are `status: "draft"`: this repository has only two commits, so they have no real `start_commit` yet. After you commit the work
as separate commits, set `start_commit` to the commit **before** each fix (the parent of the commit that introduced it) and `status` to `ready`.
Never invent a starting commit: the runner refuses draft tasks.

```
python3 evals/agents/run_agent_eval.py --task earth-utility-decay --agent-cmd 'claude -p {prompt}' --agent-version 'claude-code 2.x / opus-5.5' --runs 3
python3 evals/agents/run_agent_eval.py ... --approve      # actually run
python3 evals/agents/run_agent_eval.py --report evals/agents/results/<file>.json
```
