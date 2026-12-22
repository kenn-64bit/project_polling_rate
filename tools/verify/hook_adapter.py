#!/usr/bin/env python3
"""Thin hook adapter: agent JSON on stdin -> verify.py -> the agent's answer. No checks live here.

Usage: hook_adapter.py --agent claude --event before|after|stop

Claude Code (checked against code.claude.com/docs/en/hooks, December 2026):
  before  PreToolUse   exit 2 + stderr blocks the edit.
  after   PostToolUse  exit 2 + stderr shows the findings to the agent (the edit already happened).
  stop    Stop         JSON {"decision": "block", "reason": ...} on stdout, exit 0, keeps the agent
                       working; `stop_hook_active` is true while it continues because of a stop hook.
Only the Claude Code mapping is implemented; other agents use AGENTS.md, git hooks and CI.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
VERIFY = HERE / "verify.py"
STATE = ROOT / ".verify" / "stop_state.json"
EDIT_KEYS = ("file_path", "notebook_path", "path")


def core(*args: str, timeout: int = 900) -> tuple[int, str]:
    proc = subprocess.run(
        [sys.executable, str(VERIFY), *args],
        capture_output=True,
        text=True,
        timeout=timeout,
        cwd=str(ROOT),
        check=False,
    )
    return proc.returncode, proc.stdout + proc.stderr


def edited_paths(payload: dict) -> list[str]:
    tool_input = payload.get("tool_input") or {}
    out = [str(tool_input[k]) for k in EDIT_KEYS if isinstance(tool_input.get(k), str)]
    # MultiEdit-style payloads
    out.extend(
        e["file_path"]
        for e in tool_input.get("edits") or []
        if isinstance(e, dict) and isinstance(e.get("file_path"), str)
    )
    return out


def findings_text(limit: int = 15) -> str:
    try:
        report = json.loads((ROOT / ".verify" / "report.json").read_text())
    except (OSError, ValueError):
        return "(no report.json)"
    lines = [f"{f['path']}:{f['line']}: [{f['check']}] {f['problem']}" for f in report.get("findings", [])[:limit]]
    for s in report.get("statuses", []):
        if s["status"] in ("FAIL", "ERROR") and not lines:
            lines.append(f"{s['status']} {s['check']}: {s.get('detail', '')}")
    return "\n".join(lines) or "(no findings recorded)"


def before(payload: dict) -> int:
    paths = edited_paths(payload)
    if not paths:
        return 0
    rc, out = core("--mode", "guard", "--files", *paths, timeout=60)
    if rc == 0:
        return 0
    print(
        "BLOCKED: a protected path (harness, evals, specs, hooks, CI). Ask the user to make this "
        "change themselves (ALLOW_SPEC_EDIT=1). Never set that variable yourself.\n" + out[-600:],
        file=sys.stderr,
    )
    return 2


def after(payload: dict) -> int:
    paths = edited_paths(payload)
    if not paths:
        return 0
    rc, _ = core("--mode", "fast", "--files", *paths, timeout=120)
    if rc == 0:
        return 0
    label = "HARNESS ERROR" if rc == 3 else "verify fast found problems"
    print(f"{label} (edit already applied):\n{findings_text()}", file=sys.stderr)
    return 2


def load_state() -> dict:
    try:
        return json.loads(STATE.read_text())
    except (OSError, ValueError):
        return {}


def save_state(state: dict) -> None:
    STATE.parent.mkdir(exist_ok=True)
    STATE.write_text(json.dumps(state))


def stop(payload: dict, limit: int = 3) -> int:
    rc, fp_out = core("--mode", "fingerprint", timeout=60)
    fingerprint = fp_out.strip().splitlines()[-1] if rc == 0 and fp_out.strip() else ""
    state = load_state()
    if fingerprint and state.get("passed") == fingerprint:
        return 0  # nothing changed since the last pass
    rc, _ = core("--mode", "full", timeout=900)
    if rc == 0:
        save_state({"passed": fingerprint})
        return 0
    text = findings_text()
    signature = hashlib.sha256(text.encode()).hexdigest()[:16]
    same = state.get("signature") == signature and bool(payload.get("stop_hook_active"))
    count = int(state.get("count", 0)) + 1 if same else 1
    if count >= limit:
        save_state({})
        msg = (
            f"NOT VERIFIED: verification still fails after {count} attempts with the same findings. "
            f"Git hooks and CI will block this change.\n{text}"
        )
        print(json.dumps({"systemMessage": msg}))
        print(msg, file=sys.stderr)
        return 0
    save_state({"signature": signature, "count": count})
    reason = (
        f"Verification failed (attempt {count} of {limit}). Fix these and finish again:\n{text}\n"
        "Run python3 tools/verify/verify.py --mode full to re-check."
    )
    print(json.dumps({"decision": "block", "reason": reason}))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--agent", required=True, choices=["claude"])
    ap.add_argument("--event", required=True, choices=["before", "after", "stop"])
    args = ap.parse_args()
    try:
        payload = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        payload = {}
    if os.environ.get("VERIFY_ADAPTER_DISABLED") == "1":
        return 0
    return {"before": before, "after": after, "stop": stop}[args.event](payload)


if __name__ == "__main__":
    sys.exit(main())
