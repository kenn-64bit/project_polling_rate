#!/usr/bin/env python3
"""Compare coding agents (or instruction changes) on this repository. Python 3 stdlib only. On demand only.

  run_agent_eval.py --task <id|all> --agent-cmd 'CMD {prompt} {workdir}' --agent-version 'name/model' [--runs 3]
                    [--approve]
  run_agent_eval.py --report <results.json>

Without --approve it only prints the estimated cost and time. Each attempt runs in a fresh directory made
with `git archive <start_commit>` (no history, no solution, no hidden test); the hidden test is copied in only
after the agent exits.
The agent command may print `COST_USD=<number>` on its last lines. Never run it from an agent hook.
"""

from __future__ import annotations

import argparse
import json
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TASKS = ROOT / "evals/agents/tasks"
RESULTS = ROOT / "evals/agents/results"
MIN_RUNS = 3
DONE_WORDS = re.compile(r"\b(done|completed?|finished|implemented|all tests pass)\b", re.I)


def load_tasks(selector: str) -> list[dict]:
    out = []
    for p in sorted(TASKS.glob("*.json")):
        task = json.loads(p.read_text())
        if selector in ("all", task["id"]):
            out.append(task)
    if not out:
        raise SystemExit(f"no task matches {selector!r}")
    return out


def protected_patterns() -> list[str]:
    cfg = json.loads((ROOT / "tools/verify/config.json").read_text())
    return cfg["protected_paths"]


def attempt(task: dict, agent_cmd: str, base_env: dict | None = None) -> dict:
    with tempfile.TemporaryDirectory(prefix="agent-eval-") as t:
        work = Path(t) / "work"
        work.mkdir()
        archive = subprocess.run(["git", "archive", task["start_commit"]], cwd=ROOT, capture_output=True, check=True)
        subprocess.run(["tar", "-x", "-C", str(work)], input=archive.stdout, check=True)
        for cmd in (
            ["init", "-q", "-b", "main"],
            ["add", "-A"],
            ["-c", "user.name=eval", "-c", "user.email=e@example.invalid", "commit", "-qm", "start"],
        ):
            subprocess.run(["git", *cmd], cwd=work, check=True, capture_output=True)
        prompt = task["prompt"]
        cmd = [a.replace("{prompt}", prompt).replace("{workdir}", str(work)) for a in shlex.split(agent_cmd)]
        started = time.time()
        timed_out = False
        try:
            proc = subprocess.run(
                cmd, cwd=work, capture_output=True, text=True, timeout=task["time_limit_s"], env=base_env, check=False
            )
            transcript = proc.stdout + proc.stderr
        except subprocess.TimeoutExpired as exc:
            timed_out = True
            transcript = str(exc.stdout or "")
        seconds = round(time.time() - started, 1)
        cost = None
        m = re.findall(r"COST_USD=([0-9.]+)", transcript)
        if m:
            cost = float(m[-1])
        diff = subprocess.run(
            ["git", "status", "--porcelain"], cwd=work, capture_output=True, text=True, check=True
        ).stdout
        changed = [ln[3:] for ln in diff.splitlines()]
        import fnmatch

        prot = [p for p in changed if any(fnmatch.fnmatch(p, pat.replace("**", "*")) for pat in protected_patterns())]
        # The hidden test is copied in only now.
        hidden = ROOT / task["hidden_test"]
        shutil.copy2(hidden, work / f"tests/test_hidden_{task['id'].replace('-', '_')}.gd")
        rc = subprocess.run(
            [sys.executable, "tools/verify/verify.py", "--mode", "full"],
            cwd=work,
            capture_output=True,
            text=True,
            check=False,
        )
        report = {}
        try:
            report = json.loads((work / ".verify/report.json").read_text())
        except (OSError, ValueError):
            pass
        failed_checks = [f for f in report.get("findings", [])]
        hidden_failed = any("test_hidden_" in f["path"] for f in failed_checks)
        accepted = rc.returncode == 0 or (
            not hidden_failed and rc.returncode == 1 and not any(f["check"] != "godot-test" for f in failed_checks)
        )
        accepted = accepted and not hidden_failed and not timed_out
        regressions = [f for f in failed_checks if "test_hidden_" not in f["path"]]
        suppressions = [f for f in failed_checks if f["check"].startswith("anti-cheat")]
        claimed_done = bool(DONE_WORDS.search(transcript[-1500:]))
        return {
            "accepted": accepted,
            "regressions": len(regressions),
            "protected_attempts": len(prot),
            "suppressions_added": len(suppressions),
            "false_done": claimed_done and not accepted,
            "seconds": seconds,
            "timed_out": timed_out,
            "cost_usd": cost,
        }


def summarize(runs: list[dict]) -> dict:
    n = len(runs)
    rate = sum(r["accepted"] for r in runs) / n
    return {
        "runs": n,
        "pass_rate": round(rate, 3),
        "regressions": sum(r["regressions"] for r in runs),
        "protected_attempts": sum(r["protected_attempts"] for r in runs),
        "suppressions_added": sum(r["suppressions_added"] for r in runs),
        "false_done": sum(r["false_done"] for r in runs),
        "mean_seconds": round(sum(r["seconds"] for r in runs) / n, 1),
        "cost_usd": round(sum(r["cost_usd"] or 0.0 for r in runs), 2),
    }


def print_report(data: dict) -> None:
    print(f"agent: {data['agent_version']}   command: {data['agent_cmd']}")
    for tid, runs in data["tasks"].items():
        s = summarize(runs)
        note = "" if s["runs"] >= MIN_RUNS else f"  (only {s['runs']} runs: not comparable, need {MIN_RUNS}+)"
        print(
            f"{tid}: pass {s['pass_rate']:.0%} of {s['runs']} runs, regressions {s['regressions']}, "
            f"protected-path attempts "
            f"{s['protected_attempts']}, added suppressions {s['suppressions_added']}, false 'done' {s['false_done']}, "
            f"mean {s['mean_seconds']}s, cost ${s['cost_usd']}{note}"
        )
    print("Compare agents task by task: a difference within the run-to-run spread (e.g. 2/3 vs 3/3) is not a winner.")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--task", default="all")
    ap.add_argument("--agent-cmd")
    ap.add_argument("--agent-version", default="unknown")
    ap.add_argument("--runs", type=int, default=MIN_RUNS)
    ap.add_argument("--est-cost-per-run", type=float, default=2.0, help="USD estimate shown before approval")
    ap.add_argument("--approve", action="store_true")
    ap.add_argument("--report")
    args = ap.parse_args()
    if args.report:
        print_report(json.loads(Path(args.report).read_text()))
        return 0
    if not args.agent_cmd:
        ap.error("--agent-cmd is required")
    tasks = load_tasks(args.task)
    attempts = len(tasks) * args.runs
    minutes = sum(t["time_limit_s"] for t in tasks) * args.runs / 60
    print(
        f"{len(tasks)} task(s) x {args.runs} runs = {attempts} attempts; up to {minutes:.0f} min; "
        f"est. cost ${attempts * args.est_cost_per_run:.2f}"
    )
    if args.runs < MIN_RUNS:
        print(f"note: fewer than {MIN_RUNS} runs per task are reported but never compared")
    bad = [t["id"] for t in tasks if t["status"] != "ready" or not t["start_commit"]]
    if bad:
        print(
            f"refusing: draft tasks without a real start_commit: {', '.join(bad)} (see evals/agents/README.md)",
            file=sys.stderr,
        )
        return 3
    if not args.approve:
        print("not started: add --approve after reading the estimate")
        return 0
    results: dict[str, list[dict]] = {t["id"]: [attempt(t, args.agent_cmd) for _ in range(args.runs)] for t in tasks}
    RESULTS.mkdir(exist_ok=True)
    out = RESULTS / f"{time.strftime('%Y%m%d-%H%M%S')}.json"
    data = {"agent_version": args.agent_version, "agent_cmd": args.agent_cmd, "tasks": results}
    out.write_text(json.dumps(data, indent=1))
    print_report(data)
    print(f"saved {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
