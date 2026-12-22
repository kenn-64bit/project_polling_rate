#!/usr/bin/env bash
# One-time setup: tools venv (ruff, gdtoolkit; pinned) and git hooks. Safe to re-run.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -m venv .venv-verify
.venv-verify/bin/pip install --quiet --requirement tools/verify/requirements-dev.txt
git config core.hooksPath .githooks
chmod +x .githooks/pre-commit .githooks/pre-push tools/verify/verify.py tools/verify/hook_adapter.py
echo "ready: core.hooksPath=.githooks; run: python3 tools/verify/verify.py --mode doctor"
