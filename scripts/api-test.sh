#!/usr/bin/env bash
# API checks: lint + tests + a fake-provider sign-in over HTTP (spec 030b AC 18, scripts/api-fake-signin.sh).
set -euo pipefail
cd "$(dirname "$0")/../api"
uv run ruff check .
uv run ruff format --check .
uv run pytest -q
../scripts/api-fake-signin.sh >/dev/null
