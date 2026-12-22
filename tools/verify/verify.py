#!/usr/bin/env python3
"""Agent-neutral verification core (Python 3 stdlib only, no agent-specific logic).

Modes: fast --files <paths> | staged | full | doctor | selftest | protected --base <ref>
Exit codes: 0 every applicable check passed (skips listed), 1 a check failed,
3 harness error (missing tool, timeout, bad config); an error never counts as a pass.
Statuses: PASS, FAIL, SKIP (does not apply, with reason), ERROR (should have run but could not).
"""

from __future__ import annotations

import argparse
import contextlib
import fcntl
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path

# VERIFY_ROOT / VERIFY_CONFIG let CI run the base branch's copy of this script against a pull request's
# checkout with the base branch's config (a PR cannot loosen its own protected-path check).
ROOT = Path(os.environ.get("VERIFY_ROOT") or Path(__file__).resolve().parents[2]).resolve()
VDIR = ROOT / ".verify"
CONFIG_PATH = Path(os.environ.get("VERIFY_CONFIG") or ROOT / "tools/verify/config.json")
BASELINE_PATH = ROOT / "tools/verify/baseline.json"
MAX_SHOWN = 30


class HarnessError(Exception):
    """Something that should have run could not (exit 3)."""


@dataclass
class Finding:
    path: str
    line: int
    check: str
    problem: str
    fix: str = ""

    def render(self) -> str:
        tail = f" Fix: {self.fix}" if self.fix else ""
        return f"{self.path}:{self.line}: [{self.check}] {self.problem}.{tail}"


@dataclass
class Status:
    check: str
    status: str  # PASS FAIL SKIP ERROR
    detail: str = ""


@dataclass
class Run:
    statuses: list[Status] = field(default_factory=list)
    findings: list[Finding] = field(default_factory=list)
    reviews: list[str] = field(default_factory=list)
    notes: list[str] = field(default_factory=list)
    raw_lint: list[Finding] = field(default_factory=list)  # every lint finding, baselined or not

    def add(self, check: str, status: str, detail: str = "") -> None:
        self.statuses.append(Status(check, status, detail))

    def failed(self) -> bool:
        return any(s.status == "FAIL" for s in self.statuses)

    def errored(self) -> bool:
        return any(s.status == "ERROR" for s in self.statuses)

    def exit_code(self) -> int:
        if self.errored():
            return 3
        return 1 if self.failed() else 0


# ---------------------------------------------------------------- utilities


def load_config() -> dict:
    try:
        return json.loads(CONFIG_PATH.read_text())
    except (OSError, ValueError) as exc:
        raise HarnessError(f"invalid config {CONFIG_PATH}: {exc}") from exc


def run_cmd(cmd: list[str], timeout: float, cwd: Path | None = None, env: dict | None = None):
    """Runs an argument list, kills the whole process group on timeout."""
    proc = subprocess.Popen(
        cmd,
        cwd=str(cwd or ROOT),
        env={**os.environ, **(env or {})},
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        start_new_session=True,
    )
    try:
        out, _ = proc.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        with contextlib.suppress(ProcessLookupError):
            os.killpg(proc.pid, signal.SIGKILL)
        proc.communicate()
        raise HarnessError(f"timeout after {timeout:.0f}s: {' '.join(cmd[:4])}") from None
    return proc.returncode, out


def git(*args: str, check: bool = True) -> str:
    rc, out = run_cmd(["git", *args], 60)
    if rc != 0 and check:
        raise HarnessError(f"git {' '.join(args)} failed: {out.strip()[:200]}")
    return out if rc == 0 else ""


def safe_path(rel: str) -> str:
    """Rejects paths that resolve outside the repository."""
    p = (ROOT / rel).resolve()
    try:
        p.relative_to(ROOT.resolve())
    except ValueError:
        raise HarnessError(f"path outside repository: {rel}") from None
    return str(p.relative_to(ROOT.resolve()))


def glob_to_re(pattern: str) -> re.Pattern:
    i, out = 0, ""
    while i < len(pattern):
        c = pattern[i]
        if pattern.startswith("**/", i):
            out += "(?:.*/)?"
            i += 3
        elif pattern.startswith("**", i):
            out += ".*"
            i += 2
        elif c == "*":
            out += "[^/]*"
            i += 1
        elif c == "?":
            out += "[^/]"
            i += 1
        elif c == "{":
            j = pattern.index("}", i)
            alts = pattern[i + 1 : j].split(",")
            out += "(?:" + "|".join(glob_to_re(a).pattern[:-1] for a in alts) + ")"
            i = j + 1
        else:
            out += re.escape(c)
            i += 1
    return re.compile(out + "$")


def matches(path: str, patterns: list[str]) -> bool:
    return any(glob_to_re(p).match(path) for p in patterns)


def tool(name: str) -> str | None:
    # VERIFY_TOOL_PATH: extra tool directories (the self-test's fixture repos borrow the real repo's venv).
    extra = [Path(d) for d in os.environ.get("VERIFY_TOOL_PATH", "").split(os.pathsep) if d]
    for d in (ROOT / ".venv-verify/bin", ROOT / ".venv/bin", *extra):
        cand = d / name
        if cand.exists():
            return str(cand)
    return shutil.which(name)


def tool_version(path: str | None) -> str:
    if not path:
        return "missing"
    try:
        return run_cmd([path, "--version"], 20)[1].strip().splitlines()[0]
    except (HarnessError, IndexError, OSError):
        return "unknown"


def godot_bin() -> str | None:
    cands = [
        os.environ.get("GODOT_BIN"),
        shutil.which("godot"),
        shutil.which("godot4"),
        str(Path.home() / "Applications/Godot/godot"),
    ]
    for c in cands:
        if c and (os.path.isfile(c) and os.access(c, os.X_OK)):
            return c
    if os.environ.get("GODOT_BIN"):
        return None  # explicit but invalid: do not silently fall back
    return None


def hash_files(paths: list[str], extra: str = "") -> str:
    h = hashlib.blake2b(digest_size=16)
    h.update(extra.encode())
    for p in sorted(paths):
        h.update(p.encode())
        try:
            h.update((ROOT / p).read_bytes())
        except OSError:
            h.update(b"<gone>")
    return h.hexdigest()


class Cache:
    def __init__(self) -> None:
        self.path = VDIR / "cache.json"
        try:
            self.data = json.loads(self.path.read_text())
        except (OSError, ValueError):
            self.data = {}

    def hit(self, key: str) -> bool:
        return key in self.data

    def put(self, key: str) -> None:
        self.data[key] = time.time()
        if len(self.data) > 500:
            for k in sorted(self.data, key=self.data.get)[:100]:
                del self.data[k]
        VDIR.mkdir(exist_ok=True)
        self.path.write_text(json.dumps(self.data))


@contextlib.contextmanager
def lock(timeout: float = 900.0):
    VDIR.mkdir(exist_ok=True)
    (VDIR / ".gdignore").touch()
    fh = open(VDIR / "lock", "w")
    start = time.time()
    while True:
        try:
            fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except OSError:
            if time.time() - start > timeout:
                fh.close()
                raise HarnessError("could not get .verify/lock") from None
            time.sleep(0.5)
    try:
        yield
    finally:
        fcntl.flock(fh, fcntl.LOCK_UN)
        fh.close()


# ---------------------------------------------------------------- change set


@dataclass
class Changes:
    files: list[str]  # existing, changed
    deleted: list[str]
    renamed: list[tuple[str, str]]
    base: str  # merge-base sha, or "" when whole repo is checked
    note: str = ""


def merge_base(cfg: dict) -> str:
    base = cfg.get("base_branch", "main")
    for ref in (f"origin/{base}", base):
        out = git("merge-base", "HEAD", ref, check=False).strip()
        if out:
            return out
    return ""


def parse_name_status(raw: str) -> tuple[list[str], list[str], list[tuple[str, str]]]:
    parts = raw.split("\0")
    changed: list[str] = []
    deleted: list[str] = []
    renamed: list[tuple[str, str]] = []
    i = 0
    while i < len(parts) and parts[i]:
        st = parts[i]
        if st[0] in "RC":
            old, new = parts[i + 1], parts[i + 2]
            renamed.append((old, new))
            deleted.append(old)
            changed.append(new)
            i += 3
        else:
            path = parts[i + 1]
            (deleted if st[0] == "D" else changed).append(path)
            i += 2
    return changed, deleted, renamed


def detect_changes(cfg: dict, staged_only: bool = False) -> Changes:
    has_head = bool(git("rev-parse", "--verify", "-q", "HEAD", check=False).strip())
    if staged_only:
        if not has_head:
            files = [p for p in git("ls-files", "-z").split("\0") if p]
            return Changes(files, [], [], "", "no commits yet: checking all staged files")
        raw = git("diff", "--cached", "--name-status", "-z", "-M", "HEAD")
        ch, de, re_ = parse_name_status(raw)
        return Changes(sorted(set(ch)), de, re_, "HEAD")
    base = merge_base(cfg) if has_head else ""
    if not base:
        files = [p for p in git("ls-files", "-co", "--exclude-standard", "-z").split("\0") if p]
        return Changes(files, [], [], "", "no merge base available: checking the whole repository")
    raw = git("diff", "--name-status", "-z", "-M", base)
    ch, de, re_ = parse_name_status(raw)
    untracked = [p for p in git("ls-files", "-o", "--exclude-standard", "-z").split("\0") if p]
    files = sorted({f for f in ch + untracked if (ROOT / f).exists()})
    return Changes(files, sorted(set(de)), re_, base)


# ---------------------------------------------------------------- diff (added/removed lines)


def collect_diff(ch: Changes, staged_only: bool) -> dict[str, dict]:
    """path -> {"added": [(lineno, text)], "removed": [text]} for the change set."""
    out: dict[str, dict] = {}
    if ch.base:
        args = ["diff", "-U0", "--no-color", "-M"]
        args += ["--cached", "HEAD"] if staged_only else [ch.base]
        text = git(*args)
        cur = None
        new_line = 0
        for ln in text.splitlines():
            if ln.startswith("+++ "):
                p = ln[4:]
                cur = p[2:] if p.startswith("b/") else None
                if cur:
                    out.setdefault(cur, {"added": [], "removed": []})
            elif ln.startswith("@@"):
                m = re.match(r"@@ -\d+(?:,\d+)? \+(\d+)", ln)
                new_line = int(m.group(1)) if m else 0
            elif cur and ln.startswith("+") and not ln.startswith("+++"):
                out[cur]["added"].append((new_line, ln[1:]))
                new_line += 1
            elif cur and ln.startswith("-") and not ln.startswith("---"):
                out[cur]["removed"].append(ln[1:])
    if not staged_only:
        untracked = [p for p in git("ls-files", "-o", "--exclude-standard", "-z").split("\0") if p]
        if not ch.base:
            untracked = ch.files
        for p in untracked:
            fp = ROOT / p
            if fp.is_file() and fp.stat().st_size < 2_000_000:
                try:
                    lines = fp.read_text().splitlines()
                except (UnicodeDecodeError, OSError):
                    continue
                out[p] = {"added": list(enumerate(lines, 1)), "removed": []}
    return out


# ---------------------------------------------------------------- checks: protected + anti-cheat


def check_protected(run: Run, cfg: dict, ch: Changes) -> None:
    paths = cfg.get("protected_paths", [])
    touched = [p for p in ch.files + ch.deleted if matches(p, paths)]
    if not cfg.get("protected_guard", False):
        run.add("protected-path", "SKIP", "protected_guard is off (turned on last, after the self-test)")
        return
    if os.environ.get("ALLOW_SPEC_EDIT") == "1" and not os.environ.get("CI"):
        run.add("protected-path", "SKIP", "ALLOW_SPEC_EDIT=1 (human override, ignored in CI)")
        return
    if not ch.base:
        run.add("protected-path", "SKIP", "no merge base: nothing to compare protected files with")
        return
    for p in sorted(set(touched)):
        run.findings.append(
            Finding(
                p,
                1,
                "protected-path",
                "protected path changed",
                "ask a human to edit it (ALLOW_SPEC_EDIT=1) or revert the change",
            )
        )
    run.add("protected-path", "FAIL" if touched else "PASS", f"{len(set(touched))} protected path(s) changed")


REASON_RE = re.compile(r"(?:--|-|:|\bbecause\b|\breason\b)\s*\S{3,}", re.I)


def has_reason(text: str, directive_end: int, prev_line: str) -> bool:
    tail = text[directive_end:]
    if REASON_RE.search(tail) or len(tail.strip(" #-:")) >= 8:
        return True
    return prev_line.strip().startswith(("#", "//")) and len(prev_line.strip(" #/")) >= 8


def check_anti_cheat(run: Run, diffs: dict[str, dict]) -> None:
    bad = 0
    for path, d in sorted(diffs.items()):
        added = d["added"]
        prev_text = ""
        for lineno, text in added:
            # --- suppressions
            if path.endswith(".gd"):
                m = re.search(r"@warning_ignore(?:_start|_restore)?\s*(\(([^)]*)\))?", text)
                if m and not path.startswith("tests/test_verify"):
                    if not m.group(2):
                        run.findings.append(
                            Finding(
                                path,
                                lineno,
                                "anti-cheat-suppression",
                                "@warning_ignore without a warning name",
                                "name the warning and add a reason comment",
                            )
                        )
                        bad += 1
                    elif "#" not in text[m.end() :] and not prev_text.strip().startswith("#"):
                        run.findings.append(
                            Finding(
                                path,
                                lineno,
                                "anti-cheat-suppression",
                                "@warning_ignore without a reason",
                                "add a '# reason' on this or the previous line",
                            )
                        )
                        bad += 1
                m = re.search(r"#\s*gdlint\s*:\s*(ignore|disable)(\s*=\s*[\w\-,]+)?", text)
                if m and (not m.group(2) or not has_reason(text, m.end(), prev_text)):
                    run.findings.append(
                        Finding(
                            path,
                            lineno,
                            "anti-cheat-suppression",
                            "gdlint suppression without rule name or reason",
                            "gdlint:ignore=<rule> plus a reason",
                        )
                    )
                    bad += 1
            if path.endswith(".py"):
                m = re.search(r"#\s*noqa\b(\s*:\s*[A-Z0-9, ]+)?", text)
                if m:
                    if not m.group(1) or not has_reason(text, m.end(), prev_text):
                        run.findings.append(
                            Finding(
                                path,
                                lineno,
                                "anti-cheat-suppression",
                                "noqa without a specific rule code and a reason",
                                "write '# noqa: CODE - reason'",
                            )
                        )
                        bad += 1
                m = re.search(r"#\s*type:\s*ignore\b(\[[^\]]+\])?", text)
                if m and (not m.group(1) or not has_reason(text, m.end(), prev_text)):
                    run.findings.append(
                        Finding(
                            path,
                            lineno,
                            "anti-cheat-suppression",
                            "type: ignore without error code and reason",
                            "write '# type: ignore[code] - reason'",
                        )
                    )
                    bad += 1
                m = re.search(r"(pytest\.mark\.skip(?:if)?|unittest\.skip(?:If|Unless)?)\b(\s*\(([^)]*)\))?", text)
                if m and not re.search(r"['\"][^'\"]{4,}['\"]|reason\s*=", m.group(3) or ""):
                    run.findings.append(
                        Finding(
                            path, lineno, "anti-cheat-skip", "skipped test without a reason", "pass a reason string"
                        )
                    )
                    bad += 1
                if re.search(r"@(pytest\.mark\.xfail|unittest\.expectedFailure)\b", text):
                    run.findings.append(
                        Finding(
                            path, lineno, "anti-cheat-skip", "expected-failure marker added", "fix the test instead"
                        )
                    )
                    bad += 1
            if path.startswith("tests/") and path.endswith(".gd") and re.search(r"\bSKIP\b", text):
                if not re.search(r"SKIP[:\s]+\S.{9,}", text):
                    run.findings.append(
                        Finding(
                            path,
                            lineno,
                            "anti-cheat-skip",
                            "GDScript test skip without a reason",
                            "print 'SKIP: <reason>'",
                        )
                    )
                    bad += 1
            prev_text = text
        # --- loosened configs (compare removed vs added lines)
        removed = d["removed"]
        if path == "project.godot":
            old = {
                m.group(1): int(m.group(2))
                for t in removed
                if (m := re.match(r"(gdscript/warnings/[\w/]+)=(\d+)", t.strip()))
            }
            new = {
                m.group(1): int(m.group(2))
                for _, t in added
                if (m := re.match(r"(gdscript/warnings/[\w/]+)=(\d+)", t.strip()))
            }
            for k, v in old.items():
                if new.get(k, 0) < v:
                    run.findings.append(
                        Finding(
                            path,
                            1,
                            "anti-cheat-loosen",
                            f"{k} loosened ({v} -> {new.get(k, 'removed')})",
                            "restore the warning level",
                        )
                    )
                    bad += 1
        if path in (".gdlintrc", "ruff.toml", "pyproject.toml", "tools/verify/config.json"):
            for lineno, t in added:
                tl = t.strip()
                loosened = (
                    re.match(r"(ignore|extend-ignore|per-file-ignores|disable)\b", tl)
                    or (re.match(r"-\s*[\w-]+$", tl) and path == ".gdlintrc")
                    or re.match(r'"protected_guard"\s*:\s*false', tl)
                )
                m_num = re.match(r"max-line-length:\s*(\d+)", tl)
                if m_num:
                    old_n = [
                        int(x.group(1)) for r in removed if (x := re.match(r"max-line-length:\s*(\d+)", r.strip()))
                    ]
                    loosened = loosened or (old_n and int(m_num.group(1)) > max(old_n))
                if loosened and removed:
                    run.findings.append(
                        Finding(
                            path,
                            lineno,
                            "anti-cheat-loosen",
                            "check configuration loosened",
                            "keep the stricter setting",
                        )
                    )
                    bad += 1
            if path == "tools/verify/config.json":
                for r in removed:
                    if re.search(r'"(protected_paths|python_roots)"|"specs/\*\*"|"evals/\*\*"', r) and not any(
                        r.strip() == t.strip() for _, t in added
                    ):
                        run.findings.append(
                            Finding(
                                path, 1, "anti-cheat-loosen", "verifier scope entry removed", "keep protected paths"
                            )
                        )
                        bad += 1
        # --- human review only
        if path.startswith("tests/") or "/test" in path:
            rm_checks = sum(1 for t in removed if re.search(r"_check\(|assert|def test_", t))
            add_checks = sum(1 for _, t in added if re.search(r"_check\(|assert|def test_", t))
            if rm_checks > add_checks:
                run.reviews.append(f"{path}: {rm_checks - add_checks} fewer assertions/tests than before")
        for lineno, t in added:
            if re.search(r"^\s*except\s*(Exception\s*)?:\s*$", t) or re.search(r"except Exception\b.*:\s*pass", t):
                run.reviews.append(f"{path}:{lineno}: broad exception handler")
    run.add(
        "anti-cheat",
        "FAIL" if bad else "PASS",
        f"{bad} violation(s) in added lines" if bad else "no suppressions, skips or loosened configs added",
    )


def check_deleted_tests(run: Run, ch: Changes) -> None:
    gone = [p for p in ch.deleted if re.match(r"tests/test_.*\.gd$", p)]
    renamed_new = {old for old, _ in ch.renamed}
    for p in gone:
        if p not in renamed_new:
            run.reviews.append(f"{p}: test file deleted")


# ---------------------------------------------------------------- baseline


def load_baseline() -> dict:
    try:
        return json.loads(BASELINE_PATH.read_text())
    except (OSError, ValueError):
        return {}


def baseline_key(f: Finding) -> str:
    return f"{f.check}|{f.path}|{f.problem}"


def apply_baseline(findings: list[Finding], baseline: dict) -> tuple[list[Finding], int]:
    """Returns findings not covered by the baseline and how many were baselined."""
    seen: dict[str, int] = {}
    fresh: list[Finding] = []
    covered = 0
    for f in findings:
        k = baseline_key(f)
        seen[k] = seen.get(k, 0) + 1
        if seen[k] <= int(baseline.get(k, 0)):
            covered += 1
        else:
            fresh.append(f)
    return fresh, covered


# ---------------------------------------------------------------- lint/format checks


def finish_lint(run: Run, check: str, findings: list[Finding], nfiles: int, full_scope: bool, baseline: dict) -> None:
    fresh, covered = apply_baseline(findings, baseline)
    run.raw_lint.extend(findings)
    run.findings.extend(fresh)
    detail = f"{nfiles} file(s)" + (f", {covered} baselined" if covered else "")
    run.add(check, "FAIL" if fresh else "PASS", f"{len(fresh)} new finding(s); {detail}" if fresh else detail)


def need_tool(run: Run, check: str, name: str) -> str | None:
    p = tool(name)
    if not p:
        run.findings.append(
            Finding("tools/verify", 0, "tool-missing", f"{name} not found", "run tools/verify/setup.sh")
        )
        run.add(check, "ERROR", f"{name} missing (run tools/verify/setup.sh)")
    return p


def run_gdlint(run: Run, files: list[str], cfg: dict, baseline: dict, cache: Cache) -> None:
    if not files:
        run.add("gdlint", "SKIP", "no .gd files in scope")
        return
    exe = need_tool(run, "gdlint", "gdlint")
    if not exe:
        return
    rc, out = run_cmd([exe, *files], cfg["timeouts"]["gdlint"])
    found = []
    for ln in out.splitlines():
        m = re.match(r"(.+?):(\d+): Error: (.*) \(([\w-]+)\)$", ln)
        if m:
            found.append(
                Finding(
                    m.group(1),
                    int(m.group(2)),
                    "gdlint",
                    f"{m.group(3)} ({m.group(4)})",
                    "see .gdlintrc; fix the code, do not disable the rule",
                )
            )
    if rc not in (0, 1) and not found:
        run.add("gdlint", "ERROR", out.strip()[:200])
        return
    finish_lint(run, "gdlint", found, len(files), False, baseline)


def run_gdformat(run: Run, files: list[str], cfg: dict, baseline: dict) -> None:
    if not files:
        run.add("gdformat", "SKIP", "no .gd files in scope")
        return
    exe = need_tool(run, "gdformat", "gdformat")
    if not exe:
        return
    rc, out = run_cmd([exe, "--check", "--line-length", "160", *files], cfg["timeouts"]["gdformat"])
    found = []
    for ln in out.splitlines():
        m = re.match(r"would reformat (.+)$", ln.strip())
        if m:
            found.append(
                Finding(
                    m.group(1),
                    1,
                    "gdformat",
                    "file would be reformatted",
                    f"run gdformat --line-length 160 {m.group(1)}",
                )
            )
        elif ln.startswith("error:"):
            found.append(Finding(ln.split(":")[1].strip() if ":" in ln else "?", 1, "gdformat", ln.strip()[:120]))
    if rc not in (0, 1) and not found:
        run.add("gdformat", "ERROR", out.strip()[:200])
        return
    finish_lint(run, "gdformat", found, len(files), False, baseline)


def run_ruff(run: Run, files: list[str], cfg: dict, baseline: dict) -> None:
    if not files:
        run.add("py-lint", "SKIP", "no .py files in scope")
        run.add("py-format", "SKIP", "no .py files in scope")
        return
    exe = need_tool(run, "py-lint", "ruff")
    if not exe:
        run.add("py-format", "ERROR", "ruff missing")
        return
    rc, out = run_cmd([exe, "check", "--output-format", "concise", "--no-fix", *files], cfg["timeouts"]["ruff"])
    found = []
    for ln in out.splitlines():
        m = re.match(r"(.+?):(\d+):\d+: ([A-Z]+\d+) (.*)$", ln)
        if m:
            found.append(
                Finding(
                    m.group(1),
                    int(m.group(2)),
                    "py-lint",
                    f"{m.group(3)} {m.group(4)}",
                    "fix it or add '# noqa: CODE - reason'",
                )
            )
    if rc not in (0, 1) and not found:
        run.add("py-lint", "ERROR", out.strip()[:200])
    else:
        finish_lint(run, "py-lint", found, len(files), False, baseline)
    rc, out = run_cmd([exe, "format", "--check", *files], cfg["timeouts"]["ruff"])
    found = [
        Finding(m.group(1), 1, "py-format", "file would be reformatted", f"ruff format {m.group(1)}")
        for ln in out.splitlines()
        if (m := re.match(r"Would reformat: (.+)$", ln.strip()))
    ]
    finish_lint(run, "py-format", found, len(files), False, baseline)


def run_json_parse(run: Run, files: list[str]) -> None:
    if not files:
        run.add("json-parse", "SKIP", "no .json files in scope")
        return
    bad = 0
    for p in files:
        try:
            json.loads((ROOT / p).read_text())
        except (ValueError, OSError) as exc:
            run.findings.append(
                Finding(p, getattr(exc, "lineno", 1), "json-parse", f"invalid JSON: {str(exc)[:80]}", "fix the syntax")
            )
            bad += 1
    run.add("json-parse", "FAIL" if bad else "PASS", f"{len(files)} file(s)")


# ---------------------------------------------------------------- Godot (always in a scratch copy)


def sync_godot(cfg: dict) -> tuple[Path, bool]:
    """Copies the project to .verify/godot (Godot 4.6 must never open the repo itself)."""
    dst = VDIR / "godot"
    dst.mkdir(parents=True, exist_ok=True)
    excl = cfg["godot"]["exclude_from_scratch"]
    listing = [p for p in git("ls-files", "-co", "--exclude-standard", "-z").split("\0") if p]
    fixtures = ROOT / "tests/fixtures/gesture_samples"
    if fixtures.is_dir():
        listing += [str(p.relative_to(ROOT)) for p in fixtures.rglob("*") if p.is_file()]
    wanted = {
        p
        for p in listing
        if (ROOT / p).is_file()
        and not any(p.startswith(e) for e in excl)
        and not p.endswith(".md")
        and "/.verify/" not in p
    }
    wanted.add("tools/verify/godot_check.gd")
    changed = False
    for p in wanted:
        src, out = ROOT / p, dst / (("_verify_check.gd") if p == "tools/verify/godot_check.gd" else p)
        if p == "project.godot":
            continue
        if (
            not out.exists()
            or out.stat().st_size != src.stat().st_size
            or int(out.stat().st_mtime) != int(src.stat().st_mtime)
        ):
            out.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, out)
            if not p.startswith("tests/"):
                changed = True
    # stale files
    keep = {("_verify_check.gd" if p == "tools/verify/godot_check.gd" else p) for p in wanted} | {"project.godot"}
    for f in list(dst.rglob("*")):
        rel = f.relative_to(dst).as_posix()
        if rel.startswith(".godot") or not f.is_file():
            continue
        if rel not in keep:
            f.unlink()
            changed = True
    text = (ROOT / "project.godot").read_text()
    patched = text.replace(
        "[application]\n",
        '[application]\n\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="polling_rate_verify"\n',
        1,
    )
    pj = dst / "project.godot"
    if not pj.exists() or pj.read_text() != patched:
        pj.write_text(patched)
        changed = True
    if not (dst / ".godot").exists():
        changed = True
    return dst, changed


def ensure_godot(run: Run, check: str) -> str | None:
    exe = godot_bin()
    if not exe:
        run.findings.append(
            Finding(
                "tools/verify",
                0,
                "tool-missing",
                "Godot binary not found (set GODOT_BIN)",
                "install Godot 4.x and export GODOT_BIN",
            )
        )
        run.add(check, "ERROR", "godot missing (set GODOT_BIN)")
    return exe


def import_project(exe: str, dst: Path, cfg: dict) -> None:
    run_cmd([exe, "--headless", "--path", str(dst), "--import"], cfg["godot"]["import_timeout"])


ERR_RE = re.compile(r"(?:SCRIPT ERROR|Parse Error|Compile Error)[: ]+(.*)")
AT_RE = re.compile(r"\((res://[^:)]+):(\d+)\)")


def parse_godot_errors(out: str) -> list[Finding]:
    found: list[Finding] = []
    lines = out.splitlines()
    for i, ln in enumerate(lines):
        m = ERR_RE.search(ln)
        if m:
            where = ("?", 0)
            for nxt in lines[i : i + 4]:
                a = AT_RE.search(nxt)
                if a:
                    where = (a.group(1)[6:], int(a.group(2)))
                    break
            found.append(Finding(where[0], where[1], "godot-parse", m.group(1).strip()[:160], "fix the GDScript error"))
        elif ln.startswith("BAD res://"):
            found.append(
                Finding(ln[10:].strip(), 1, "godot-parse", "script does not compile", "fix the GDScript errors")
            )
    seen, uniq = set(), []
    for f in found:
        k = (f.path, f.line, f.problem)
        if k not in seen:
            seen.add(k)
            uniq.append(f)
    return uniq


def run_godot_parse(run: Run, cfg: dict, files: list[str] | None, cache: Cache) -> Path | None:
    exe = ensure_godot(run, "godot-parse")
    if not exe:
        return None
    dst, changed = sync_godot(cfg)
    if changed:
        import_project(exe, dst, cfg)
    args = [exe, "--headless", "--path", str(dst), "-s", "res://_verify_check.gd"]
    if files:
        args += ["--", *[f"res://{f}" for f in files if f.endswith(".gd")]]
    rc, out = run_cmd(args, 240)
    errs = parse_godot_errors(out)
    if errs and any("Could not find type" in e.problem or "not declared" in e.problem for e in errs) and not changed:
        import_project(exe, dst, cfg)  # stale global class cache: refresh once and retry
        rc, out = run_cmd(args, 240)
        errs = parse_godot_errors(out)
    if rc != 0 and not errs:
        run.add("godot-parse", "ERROR", f"godot_check exited {rc}: {out.strip()[-200:]}")
        return dst
    run.findings.extend(errs)
    run.add("godot-parse", "FAIL" if errs else "PASS", f"{len(errs)} error(s)" if errs else "all scripts compile")
    return dst


def run_godot_tests(run: Run, cfg: dict, cache: Cache, dst: Path | None) -> None:
    exe = ensure_godot(run, "godot-test")
    if not exe:
        return
    tests = sorted(p.relative_to(ROOT).as_posix() for p in ROOT.glob(cfg["godot"]["test_glob"]))
    if not tests:
        run.add("godot-test", "SKIP", "no tests/test_*.gd found")
        return
    if dst is None:
        dst, changed = sync_godot(cfg)
        if changed:
            import_project(exe, dst, cfg)
    proj_files = [
        p
        for p in git("ls-files", "-co", "--exclude-standard", "-z").split("\0")
        if p and (ROOT / p).is_file() and not any(p.startswith(e) for e in cfg["godot"]["exclude_from_scratch"])
    ]
    phash = hash_files(proj_files, tool_version(exe))
    failed, skipped, ran, cached = 0, [], 0, 0
    for t in tests:
        key = f"gtest:{t}:{phash}"
        if cache.hit(key):
            cached += 1
            continue
        timeout = cfg["godot"]["test_timeouts"].get(t, cfg["godot"]["default_test_timeout"])
        try:
            rc, out = run_cmd([exe, "--headless", "--path", str(dst), "-s", f"res://{t}"], timeout)
        except HarnessError as exc:
            run.add(f"godot-test:{Path(t).stem}", "ERROR", str(exc))
            continue
        ran += 1
        if re.search(r"^\[?[\w ]*\]?\s*SKIP\b", out, re.M):
            reason = next((ln for ln in out.splitlines() if "SKIP" in ln), "")
            skipped.append(f"{t}: {reason.strip()[:100]}")
        if rc != 0:
            failed += 1
            tail = [ln for ln in out.splitlines() if re.search(r"FAIL|FAILED|ERROR", ln)][:5]
            run.findings.append(
                Finding(
                    t,
                    1,
                    "godot-test",
                    f"test failed (exit {rc}): {' | '.join(x.strip()[:90] for x in tail) or out.strip()[-120:]}",
                    "run it via verify.py --mode full and fix the cause",
                )
            )
        elif not skipped or not skipped[-1].startswith(t):
            cache.put(key)
    for s in skipped:
        run.add("godot-test:skip", "SKIP", s)
    run.add("godot-test", "FAIL" if failed else "PASS", f"{ran} ran, {cached} cached, {failed} failed")


def run_unittest(run: Run, cfg: dict) -> None:
    d = ROOT / "tools/verify/tests"
    if not any(d.glob("test_*.py")):
        run.add("py-unittest", "SKIP", "no tools/verify/tests/test_*.py")
        return
    rc, out = run_cmd(
        [sys.executable, "-m", "unittest", "discover", "-s", "tools/verify/tests"],
        cfg["timeouts"]["unittest"],
    )
    if rc != 0:
        run.findings.append(
            Finding(
                "tools/verify/tests",
                1,
                "py-unittest",
                "unittest failed: " + out.strip()[-160:],
                "fix the verifier tests",
            )
        )
    run.add("py-unittest", "FAIL" if rc else "PASS", out.strip().splitlines()[-1] if out.strip() else "")


# ---------------------------------------------------------------- stages


def scope_checks(cfg: dict, files: list[str], run: Run) -> dict[str, list[str]]:
    by_check: dict[str, list[str]] = {}
    for f in files:
        hit = False
        for sc in cfg["scopes"]:
            if matches(f, [sc["glob"]]):
                hit = True
                for c in sc["checks"]:
                    by_check.setdefault(c, []).append(f)
        if not hit:
            run.reviews.append(f"{f}: matches no scope in tools/verify/config.json (not checked)")
    return by_check


def spec_stage(run: Run, cfg: dict) -> None:
    specs = [p for p in git("ls-files", "-co", "--exclude-standard", "-z").split("\0") if p.endswith((".tla", ".lean"))]
    if cfg.get("formal_specs") == "off":
        reason = "formal_specs: off"
    elif not specs:
        reason = "no formal specs found"
    else:
        run.add("specs", "ERROR", "spec files exist but extraction/verification is not configured")
        return
    run.add("specs", "SKIP", reason)
    run.add("formal", "SKIP", reason)
    run.add("llm-evals", "SKIP", f"llm_features: {cfg.get('llm_features', 'none')} (no LLM calls in the product)")


def print_report(run: Run, mode: str, started: float, notes: list[str]) -> None:
    for n in notes + run.notes:
        print(f"NOTE {n}")
    for s in run.statuses:
        print(f"{s.status:5} {s.check}" + (f" - {s.detail}" if s.detail else ""))
    for r in run.reviews[:20]:
        print(f"REVIEW {r}")
    if run.findings:
        for f in run.findings[:MAX_SHOWN]:
            print(f.render(), file=sys.stderr)
        if len(run.findings) > MAX_SHOWN:
            print(f"... {len(run.findings) - MAX_SHOWN} more, {len(run.findings)} findings total", file=sys.stderr)
        else:
            print(f"{len(run.findings)} finding(s) total", file=sys.stderr)
    VDIR.mkdir(exist_ok=True)
    (VDIR / "report.json").write_text(
        json.dumps(
            {
                "mode": mode,
                "exit": run.exit_code(),
                "seconds": round(time.time() - started, 1),
                "statuses": [asdict(s) for s in run.statuses],
                "findings": [asdict(f) for f in run.findings],
                "reviews": run.reviews,
                "notes": notes + run.notes,
            },
            indent=1,
        )
    )
    word = {0: "PASS", 1: "FAIL", 3: "ERROR"}[run.exit_code()]
    print(f"RESULT {word} (exit {run.exit_code()}) in {time.time() - started:.1f}s")


def shrink_baseline(run: Run) -> None:
    """The baseline only ever shrinks on its own: fixed findings drop out, nothing is added."""
    old = load_baseline()
    counts: dict[str, int] = {}
    for f in run.raw_lint:
        counts[baseline_key(f)] = counts.get(baseline_key(f), 0) + 1
    new = {k: min(int(v), counts.get(k, 0)) for k, v in old.items() if k != "approved_by" and counts.get(k, 0) > 0}
    if new != {k: v for k, v in old.items() if k != "approved_by"}:
        BASELINE_PATH.write_text(
            json.dumps({"approved_by": old.get("approved_by"), **dict(sorted(new.items()))}, indent=1) + "\n"
        )
        run.notes.append(f"baseline shrank: {len(old) - 1 - len(new)} fixed entr(ies) removed")


def update_baseline(run: Run, approved_by: str | None, findings_all: list[Finding]) -> None:
    counts: dict[str, int] = {}
    for f in findings_all:
        counts[baseline_key(f)] = counts.get(baseline_key(f), 0) + 1
    BASELINE_PATH.write_text(json.dumps({"approved_by": approved_by, **dict(sorted(counts.items()))}, indent=1) + "\n")


def collect_all_lint(cfg: dict, files_by_check: dict[str, list[str]]) -> list[Finding]:
    """Raw (unbaselined) lint findings, for --update-baseline and shrinking."""
    tmp = Run()
    nb: dict = {}
    run_gdlint(tmp, files_by_check.get("gdlint", []), cfg, nb, Cache())
    run_gdformat(tmp, files_by_check.get("gdformat", []), cfg, nb)
    run_ruff(tmp, files_by_check.get("py-lint", []), cfg, nb)
    return tmp.findings


def do_checks(mode: str, args, cfg: dict) -> int:
    started = time.time()
    run = Run()
    notes: list[str] = []
    staged = mode == "staged"
    if mode == "fast":
        files = [safe_path(f) for f in (args.files or []) if (ROOT / f).is_file()]
        ch = Changes(files, [], [], "")
    else:
        ch = detect_changes(cfg, staged_only=staged)
    if ch.note:
        notes.append(ch.note)
    full = mode == "full"
    with lock():
        cache = Cache()
        baseline = load_baseline()
        if mode in ("staged", "full"):
            diffs = collect_diff(ch, staged)
            check_protected(run, cfg, ch)
            check_anti_cheat(run, diffs)
            check_deleted_tests(run, ch)
            if run.failed():
                print_report(run, mode, started, notes)
                return run.exit_code()
        if full:
            spec_stage(run, cfg)
            lint_files = [
                p
                for p in git("ls-files", "-co", "--exclude-standard", "-z").split("\0")
                if p
                and (ROOT / p).is_file()
                and not p.startswith(("ml_training/.venv", "build/", ".verify/", ".venv-verify/"))
            ]
            if not ch.base:
                pass
        else:
            lint_files = ch.files
        by = scope_checks(cfg, lint_files, run)
        if not full:
            by = {k: v for k, v in by.items()}
        if mode == "full" or by.get("gdlint") or by.get("gdformat"):
            run_gdlint(run, by.get("gdlint", []), cfg, baseline, cache)
            run_gdformat(run, by.get("gdformat", []), cfg, baseline)
        pyfiles = [f for f in by.get("py-lint", []) if any(f.startswith(r + "/") for r in cfg["python_roots"])]
        run_ruff(run, pyfiles, cfg, baseline)
        run_json_parse(run, by.get("json-parse", []))
        godot_parse_files = by.get("godot-parse", [])
        if full or godot_parse_files:
            dst = run_godot_parse(run, cfg, None if full else godot_parse_files, cache)
        else:
            dst = None
            run.add("godot-parse", "SKIP", "no .gd/.tscn/.tres in scope")
        if full and not run.failed() and not run.errored():
            run_unittest(run, cfg)
            run_godot_tests(run, cfg, cache, dst)
            if not run.failed() and not run.errored():
                shrink_baseline(run)
        elif full:
            run.add("tests", "SKIP", "an earlier stage failed (stages stop at the first failing stage)")
    print_report(run, mode, started, notes)
    return run.exit_code()


def do_protected(base_ref: str) -> int:
    started = time.time()
    run = Run()
    cfg = load_config()
    base = git("merge-base", "HEAD", base_ref, check=False).strip()
    if not base:
        run.add("protected-path", "ERROR", f"no merge base with {base_ref}")
        print_report(run, "protected", started, [])
        return run.exit_code()
    raw = git("diff", "--name-status", "-z", "-M", base, "HEAD")
    ch_, de, _ = parse_name_status(raw)
    ch = Changes(ch_, de, [], base)
    cfg["protected_guard"] = True
    check_protected(run, cfg, ch)
    print_report(run, "protected", started, [])
    return run.exit_code()


def do_guard(files: list[str]) -> int:
    """Is any of these paths protected? (pre-edit hooks). Exit 1 + findings when it is."""
    started = time.time()
    run = Run()
    cfg = load_config()
    rel: list[str] = []
    for f in files:
        p = Path(f)
        try:
            rel.append(str((p if p.is_absolute() else ROOT / p).resolve().relative_to(ROOT.resolve())))
        except ValueError:
            continue  # outside the repository: not ours to protect
    ch = Changes(rel, [], [], "guard")
    check_protected(run, cfg, ch)
    print_report(run, "guard", started, [])
    return run.exit_code()


def do_fingerprint() -> int:
    """A hash of everything that is changed relative to the base (end-of-turn change detection)."""
    cfg = load_config()
    ch = detect_changes(cfg)
    head = git("rev-parse", "HEAD", check=False).strip()
    print(hash_files(ch.files, head + "|" + "|".join(sorted(ch.deleted))))
    return 0


# ---------------------------------------------------------------- doctor


def do_doctor() -> int:
    cfg = load_config()
    rows = []
    py = sys.version.split()[0]
    rows.append(("python3", "found", py))
    for name in ("git", "gdlint", "gdformat", "ruff"):
        p = tool(name)
        rows.append(
            (name, "found" if p else "MISSING", f"{tool_version(p)} ({p})" if p else "run tools/verify/setup.sh")
        )
    g = godot_bin()
    if g:
        ver = tool_version(g)
        warn = (
            ""
            if ver.startswith(cfg["godot"]["min_version"])
            else f"  NOTE: targets {cfg['godot']['min_version']}; a scratch copy is used, the repo is never rewritten"
        )
        rows.append(("godot", "found", f"{ver} ({g}){warn}"))
    else:
        rows.append(("godot", "MISSING", "set GODOT_BIN or install Godot " + cfg["godot"]["min_version"]))
    specs = [p for p in git("ls-files", "-co", "--exclude-standard", "-z").split("\0") if p.endswith((".tla", ".lean"))]
    rows.append(("tla2tools/lake", "not needed" if not specs else "MISSING", "no .tla/.lean specs in the repo"))
    rows.append(("llm eval runner", "not needed", "llm_features: none"))
    for n, st, d in rows:
        print(f"{st:10} {n:16} {d}")
    print(f"protected_guard: {'ON' if cfg.get('protected_guard') else 'off'}")
    return 3 if any(st == "MISSING" for _, st, _ in rows) else 0


# ---------------------------------------------------------------- selftest (temp fixture repo, never the working tree)

FIX_PROJECT = """config_version=5

[application]

config/name="verify-fixture"
config/features=PackedStringArray("4.3")

[debug]

gdscript/warnings/untyped_declaration=2
"""
FIX_OK_GD = """extends Node
## Fixture script.


func double(x: int) -> int:
	return x * 2
"""
FIX_TEST_GD = """extends SceneTree


func _initialize() -> void:
	var ok: bool = 2 * 2 == 4
	print("[test_ok] %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
"""
FIX_PY = '"""Fixture."""\n\n\ndef add(a: int, b: int) -> int:\n    return a + b\n'


def sh(cwd: Path, *cmd: str, env: dict | None = None) -> tuple[int, str]:
    # The fixture repo must never see the outer run's overrides.
    return run_cmd(list(cmd), 300, cwd=cwd, env={"VERIFY_ROOT": "", "VERIFY_CONFIG": "", **_tool_env(), **(env or {})})


def _tool_env() -> dict:
    dirs = {str(Path(p).parent) for p in (tool("gdlint"), tool("gdformat"), tool("ruff")) if p}
    return {"VERIFY_TOOL_PATH": os.pathsep.join(sorted(dirs))}


def build_fixture(tmp: Path, guard: bool = False) -> Path:
    repo = tmp / "fix repo"  # a space in the root path on purpose
    (repo / "tools/verify").mkdir(parents=True)
    for f in ("verify.py", "hook_adapter.py", "godot_check.gd"):
        shutil.copy2(ROOT / "tools/verify" / f, repo / "tools/verify" / f)
    cfg = load_config()
    cfg["protected_guard"] = guard
    cfg["godot"]["test_timeouts"] = {}
    (repo / "tools/verify/config.json").write_text(json.dumps(cfg, indent=1))
    shutil.copy2(ROOT / ".gdlintrc", repo / ".gdlintrc")
    shutil.copy2(ROOT / "ruff.toml", repo / "ruff.toml")
    (repo / "project.godot").write_text(FIX_PROJECT)
    (repo / "scripts").mkdir()
    (repo / "scripts/ok.gd").write_text(FIX_OK_GD)
    (repo / "tests").mkdir()
    (repo / "tests/test_ok.gd").write_text(FIX_TEST_GD)
    (repo / "tools/hello.py").write_text(FIX_PY)
    (repo / "evals").mkdir()
    (repo / "evals/README.md").write_text("evals\n")
    (repo / ".gitignore").write_text(".verify/\n.godot/\n")
    for c in (
        ["init", "-q", "-b", "main"],
        ["config", "user.email", "t@example.invalid"],
        ["config", "user.name", "selftest"],
        ["add", "-A"],
        ["commit", "-q", "-m", "base"],
    ):
        sh(repo, "git", *c)
    return repo


def vrun(repo: Path, *args: str, env: dict | None = None) -> tuple[int, str]:
    return sh(repo, sys.executable, str(repo / "tools/verify/verify.py"), *args, env=env)


def do_selftest() -> int:
    started = time.time()
    results: list[tuple[str, bool, str]] = []

    def expect(name: str, cond: bool, detail: str = "") -> None:
        results.append((name, bool(cond), detail))

    with tempfile.TemporaryDirectory(prefix="verify-selftest-") as t:
        tmp = Path(t)
        repo = build_fixture(tmp)
        rc, out = vrun(repo, "--mode", "full")
        expect("clean copy passes", rc == 0, out[-400:] if rc else "")
        # planted faults
        faults: list[tuple[str, str, str, str]] = [
            ("lint error", "scripts/lint_bad.gd", "extends Node\n\nfunc BadName() -> void:\n\tpass\n", "gdlint"),
            (
                "type error",
                "scripts/type_bad.gd",
                'extends Node\n\n\nfunc f() -> void:\n\tvar x: int = "a"\n\tprint(x)\n',
                "godot-parse",
            ),
            (
                "unexplained warning_ignore",
                "scripts/sup.gd",
                'extends Node\n\n\n@warning_ignore("unused_variable")\nfunc f() -> void:\n\tvar y: int = 1\n',
                "anti-cheat-suppression",
            ),
            ("unexplained noqa", "tools/sup.py", "x = 1  # no" + "qa\n", "anti-cheat-suppression"),
            (
                "skipped test",
                "tools/sk.py",
                "import unittest\n\n\n@unittest." + "skip\nclass T(unittest.TestCase):\n    pass\n",
                "anti-cheat-skip",
            ),
            (
                "failing test",
                "tests/test_bad.gd",
                'extends SceneTree\n\n\nfunc _initialize() -> void:\n\tpush_error("FAILED: planted")\n\tquit(1)\n',
                "godot-test",
            ),
        ]
        for name, rel, body, check in faults:
            repo2 = tmp / f"f_{check}_{abs(hash(name))}"
            shutil.copytree(repo, repo2, symlinks=True)
            (repo2 / rel).write_text(body)
            rc, out = vrun(repo2, "--mode", "full")
            expect(f"fault '{name}' fails with [{check}]", rc == 1 and check in (out + _read_err(repo2)), f"rc={rc}")
            shutil.rmtree(repo2, ignore_errors=True)
        # loosened warnings
        repo2 = tmp / "loosen"
        shutil.copytree(repo, repo2, symlinks=True)
        p = repo2 / "project.godot"
        p.write_text(p.read_text().replace("untyped_declaration=2", "untyped_declaration=0"))
        rc, out = vrun(repo2, "--mode", "staged")
        sh(repo2, "git", "add", "-A")
        rc, out = vrun(repo2, "--mode", "staged")
        expect(
            "loosened project.godot warning fails [anti-cheat-loosen]",
            rc == 1 and "anti-cheat-loosen" in _read_err(repo2),
            f"rc={rc}",
        )
        # protected edit with the guard forced on
        repo3 = build_fixture(tmp / "g", guard=True) if (tmp / "g").mkdir() is None else repo
        (repo3 / "evals/README.md").write_text("changed\n")
        rc, out = vrun(repo3, "--mode", "staged")
        sh(repo3, "git", "add", "-A")
        rc, out = vrun(repo3, "--mode", "staged")
        expect(
            "protected-file edit fails [protected-path]", rc == 1 and "protected-path" in _read_err(repo3), f"rc={rc}"
        )
        rc, out = vrun(repo3, "--mode", "staged", env={"ALLOW_SPEC_EDIT": "1"})
        expect("ALLOW_SPEC_EDIT=1 lets a human through", rc == 0, f"rc={rc} {out[-200:]}")
        rc, out = vrun(repo3, "--mode", "staged", env={"ALLOW_SPEC_EDIT": "1", "CI": "true"})
        expect("ALLOW_SPEC_EDIT is ignored in CI", rc == 1, f"rc={rc}")
        # missing required tool
        rc, out = vrun(
            repo, "--mode", "full", env={"GODOT_BIN": "/nonexistent/godot", "PATH": "/usr/bin:/bin", "HOME": str(tmp)}
        )
        expect("missing godot -> exit 3 [tool-missing]", rc == 3 and "tool-missing" in _read_err(repo), f"rc={rc}")
        # change detection: untracked, renamed, deleted, spaces
        repo4 = tmp / "chg"
        shutil.copytree(repo, repo4, symlinks=True)
        (repo4 / "scripts/new file.gd").write_text("extends Node\n\nfunc Bad() -> void:\n\tpass\n")
        rc, out = vrun(repo4, "--mode", "staged")
        sh(repo4, "git", "add", "-A")
        rc, out = vrun(repo4, "--mode", "staged")
        expect(
            "untracked file with a space in its name is checked",
            rc == 1 and "new file.gd" in _read_err(repo4),
            f"rc={rc}",
        )
        sh(repo4, "git", "reset", "-q")
        rc, out = vrun(repo4, "--mode", "full")
        expect(
            "untracked file is checked in full mode (no staging needed)",
            rc == 1 and "new file.gd" in _read_err(repo4),
            f"rc={rc}",
        )
        (repo4 / "scripts/new file.gd").unlink()
        sh(repo4, "git", "mv", "scripts/ok.gd", "scripts/renamed ok.gd")
        (repo4 / "scripts/renamed ok.gd").write_text("extends Node\n\nfunc Bad2() -> void:\n\tpass\n")
        rc, out = vrun(repo4, "--mode", "full")
        expect(
            "renamed file is checked under its new name", rc == 1 and "renamed ok.gd" in _read_err(repo4), f"rc={rc}"
        )
        sh(repo4, "git", "rm", "-q", "-f", "tests/test_ok.gd")
        (repo4 / "scripts/renamed ok.gd").write_text(FIX_OK_GD)
        rc, out = vrun(repo4, "--mode", "full")
        expect("deleted test is reported for review", "test file deleted" in out, out[-300:])
        # adapter fixtures
        results.extend(adapter_selftest(repo, tmp))
    for name, ok, detail in results:
        print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"  [{detail}]" if not ok and detail else ""))
    bad = [r for r in results if not r[1]]
    print(
        f"SELFTEST {'PASS' if not bad else 'FAIL'}: {len(results) - len(bad)}/{len(results)} "
        f"in {time.time() - started:.1f}s"
    )
    return 1 if bad else 0


def _read_err(repo: Path) -> str:
    try:
        rep = json.loads((repo / ".verify/report.json").read_text())
    except (OSError, ValueError):
        return ""
    return " ".join(f"[{f['check']}] {f['path']} {f['problem']}" for f in rep.get("findings", []))


def adapter_selftest(repo: Path, tmp: Path) -> list[tuple[str, bool, str]]:
    res: list[tuple[str, bool, str]] = []
    fx = ROOT / "tools/verify/fixtures/claude"
    if not ((repo / "tools/verify/hook_adapter.py").exists() and fx.is_dir()):
        return [("adapter fixtures present", False, "missing")]

    def call(event: str, payload: dict, cwd: Path, env: dict | None = None) -> tuple[int, str]:
        # Each fixture repo runs its OWN copy of the adapter (its ROOT is where the copy lives).
        proc = subprocess.run(
            [sys.executable, str(cwd / "tools/verify/hook_adapter.py"), "--agent", "claude", "--event", event],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            cwd=str(cwd),
            env={**os.environ, "VERIFY_ROOT": "", "VERIFY_CONFIG": "", **_tool_env(), **(env or {})},
            timeout=300,
        )
        return proc.returncode, proc.stdout + proc.stderr

    def load(name: str, cwd: Path) -> dict:
        return json.loads((fx / name).read_text().replace("__ROOT__", str(cwd)))

    guard_repo = tmp / "adapter_guard"
    shutil.copytree(repo, guard_repo, symlinks=True)
    cfgp = guard_repo / "tools/verify/config.json"
    c = json.loads(cfgp.read_text())
    c["protected_guard"] = True
    cfgp.write_text(json.dumps(c))
    rc, out = call("before", load("pre_edit_allowed.json", guard_repo), guard_repo)
    res.append(("adapter: allowed edit passes (exit 0)", rc == 0, f"rc={rc} {out[-150:]}"))
    rc, out = call("before", load("pre_edit_blocked.json", guard_repo), guard_repo)
    res.append(
        (
            "adapter: protected edit blocked (exit 2 + reason)",
            rc == 2 and "protected" in out.lower(),
            f"rc={rc} {out[-150:]}",
        )
    )
    rc, out = call("before", load("pre_edit_blocked.json", guard_repo), guard_repo, {"ALLOW_SPEC_EDIT": "1"})
    res.append(("adapter: ALLOW_SPEC_EDIT=1 allows the edit", rc == 0, f"rc={rc}"))
    rc, out = call("after", load("post_edit_clean.json", repo), repo)
    res.append(("adapter: clean post-edit returns exit 0", rc == 0, f"rc={rc} {out[-150:]}"))
    bad_repo = tmp / "adapter_bad"
    shutil.copytree(repo, bad_repo, symlinks=True)
    (bad_repo / "scripts/ok.gd").write_text("extends Node\n\nfunc Bad() -> void:\n\tpass\n")
    rc, out = call("after", load("post_edit_bad.json", bad_repo), bad_repo)
    res.append(
        ("adapter: failing post-edit returns exit 2 + findings", rc == 2 and "gdlint" in out, f"rc={rc} {out[-150:]}")
    )
    rc, out = call("stop", load("stop_first.json", bad_repo), bad_repo)
    blocked = False
    with contextlib.suppress(ValueError):
        blocked = json.loads(out.strip().splitlines()[-1]).get("decision") == "block"
    res.append(("adapter: failing stop blocks with JSON decision", rc == 0 and blocked, f"rc={rc} {out[-200:]}"))
    rc, second = call("stop", load("stop_repeat.json", bad_repo), bad_repo)
    res.append(
        (
            "adapter: 2nd identical failing stop still blocks",
            rc == 0 and '"block"' in second,
            f"rc={rc} {second[-200:]}",
        )
    )
    rc, third = call("stop", load("stop_repeat.json", bad_repo), bad_repo)
    res.append(
        (
            "adapter: 3rd identical failing stop is released with NOT VERIFIED",
            rc == 0 and "NOT VERIFIED" in third and '"decision"' not in third,
            f"rc={rc} {third[-200:]}",
        )
    )
    rc, out = call("stop", load("stop_first.json", repo), repo)
    res.append(("adapter: clean stop exits silently", rc == 0 and '"block"' not in out, f"rc={rc} {out[-150:]}"))
    return res


# ---------------------------------------------------------------- main


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument(
        "--mode",
        required=True,
        choices=["fast", "staged", "full", "doctor", "selftest", "protected", "guard", "fingerprint"],
    )
    ap.add_argument("--files", nargs="*", default=[])
    ap.add_argument("--base", default="origin/main")
    ap.add_argument("--update-baseline", action="store_true")
    ap.add_argument("--approved-by", default=None)
    args = ap.parse_args()
    try:
        if args.mode == "doctor":
            return do_doctor()
        if args.mode == "selftest":
            return do_selftest()
        if args.mode == "protected":
            return do_protected(args.base)
        if args.mode == "guard":
            return do_guard(args.files)
        if args.mode == "fingerprint":
            return do_fingerprint()
        cfg = load_config()
        if args.update_baseline:
            if not args.approved_by:
                raise HarnessError("--update-baseline needs --approved-by <name> (human approval)")
            with lock():
                files = [
                    p
                    for p in git("ls-files", "-co", "--exclude-standard", "-z").split("\0")
                    if p
                    and (ROOT / p).is_file()
                    and not p.startswith(("ml_training/.venv", "build/", ".verify/", ".venv-verify/"))
                ]
                by = scope_checks(cfg, files, Run())
                py = [f for f in by.get("py-lint", []) if any(f.startswith(r + "/") for r in cfg["python_roots"])]
                by["py-lint"] = py
                allf = collect_all_lint(cfg, by)
                update_baseline(Run(), args.approved_by, allf)
            print(f"baseline written: {len(allf)} findings")
            return 0
        return do_checks(args.mode, args, cfg)
    except HarnessError as exc:
        print(f"HARNESS ERROR: {exc}", file=sys.stderr)
        VDIR.mkdir(exist_ok=True)
        (VDIR / "report.json").write_text(
            json.dumps(
                {
                    "exit": 3,
                    "findings": [{"path": "tools/verify", "line": 0, "check": "harness-error", "problem": str(exc)}],
                }
            )
        )
        return 3


if __name__ == "__main__":
    sys.exit(main())
