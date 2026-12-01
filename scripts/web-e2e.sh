#!/usr/bin/env bash
# Web app E2E (spec 034 decision 4): build web/ → fresh APIs serving it → Playwright (Chromium + WebKit) →
# screenshots in qa/screenshots/<run>/web/<browser>/, logs in qa/screenshots/<run>/logs/.
#   scripts/web-e2e.sh <run> [playwright args…]   e.g. scripts/web-e2e.sh 034-web --project=chromium -g "study flow"
#   scripts/web-e2e.sh ci                          CI: installs the browsers with their system deps (apt), unless
#                                                  PLAYWRIGHT_DEPS_INSTALLED=1 (CI's Playwright container has them)
# Mirrors scripts/e2e.sh: OS-picked free ports, private databases, the fake identity provider, everything killed on
# exit. Three APIs, each on its own origin (the /oauth/session Origin check compares it exactly):
#   main    the owner's deck seeded as e2e.sh's (greeting, gratitude); tests also sign in their own fake users here
#   empty   never seeded: "No cards yet"
#   denied  LA_CARTE_SIGNUP=allowlist and a fake email that isn't listed: the `not_allowed` callback error (AC 3)
#   analytics  spec 036 AC 16: LA_CARTE_POSTHOG_KEY=phc_test, host https://posthog.invalid (the browser's requests to
#           it are intercepted by the tests; the server's own sends fail on the .invalid name, which is fine)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUN="${1:-web-e2e-$(date +%Y%m%d-%H%M%S)}"
[ $# -gt 0 ] && shift
OUT="$ROOT/qa/screenshots/$RUN"
rm -rf "$OUT/web"
mkdir -p "$OUT/web" "$OUT/logs"
LOG="$OUT/logs"

# Node <web/.node-version> on PATH, `npm ci` when node_modules is stale (cds into web/).
source "$ROOT/scripts/_web-env.sh"

# Playwright's browsers: on CI with their system packages; locally on the scratch disk when one is configured
# (scripts/.local.env, docs/dev-velocity.md "Big outputs"), else Playwright's default cache.
if [ -z "${CI:-}" ]; then
  MAIN_ROOT="$(cd "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || echo "$ROOT/.git")/.." && pwd)"
  for f in "$ROOT/scripts/.local.env" "$MAIN_ROOT/scripts/.local.env"; do
    if [ -f "$f" ]; then source "$f"; break; fi
  done
  # A wedged disk hangs every stat of it: probe it with a bounded call (_proc.sh) before trusting it.
  source "$ROOT/scripts/_proc.sh"
  if [ -n "${LA_CARTE_SCRATCH:-}" ] && bounded 5 ls "$LA_CARTE_SCRATCH" >/dev/null; then
    export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$LA_CARTE_SCRATCH/ms-playwright}"
  fi
fi
echo "web-e2e: browsers (installed if missing)"
if { [ "$RUN" = ci ] || [ -n "${CI:-}" ]; } && [ -z "${PLAYWRIGHT_DEPS_INSTALLED:-}" ]; then
  npx playwright install --with-deps chromium webkit >"$LOG/playwright-install.log" 2>&1
else
  npx playwright install chromium webkit >"$LOG/playwright-install.log" 2>&1
fi || { tail -20 "$LOG/playwright-install.log" >&2; exit 1; }

TMP="$(mktemp -d)"
API_PID="" EMPTY_PID="" DENIED_PID="" ANALYTICS_PID=""
# `|| true`: under set -e a killed server's `wait` status (143) would otherwise become the script's exit code.
trap 'kill $API_PID $EMPTY_PID $DENIED_PID $ANALYTICS_PID 2>/dev/null; wait $API_PID $EMPTY_PID $DENIED_PID $ANALYTICS_PID 2>/dev/null || true; rm -rf "$TMP"' EXIT

# Our own build in a private folder: never web/dist, which a web-engineer's dev loop may be rewriting.
echo "web-e2e: vite build"
npx vite build --outDir "$TMP/dist" --emptyOutDir >"$LOG/vite-build.log" 2>&1 || { tail -20 "$LOG/vite-build.log" >&2; exit 1; }

free_port() { python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
OWNER_EMAIL="e2e@example.com"  # placeholder owner, never a real address
start_api() {  # start_api <name> <port> [VAR=value…]: prints nothing, leaves the pid in $!
  local name="$1" port="$2"; shift 2
  (cd "$ROOT/api" && exec env LA_CARTE_DATABASE_URL="sqlite:///$TMP/$name.db" LA_CARTE_OWNER_EMAIL="$OWNER_EMAIL" \
    LA_CARTE_IDENTITY_PROVIDER=fake LA_CARTE_FAKE_EMAIL="$OWNER_EMAIL" LA_CARTE_PORT="$port" \
    LA_CARTE_WEB_DIR="$TMP/dist" "$@" uv run la-carte-api) >"$LOG/api-$name.log" 2>&1 &
}
wait_healthy() {
  for _ in $(seq 1 300); do curl -sf "$1/health" >/dev/null && return 0; sleep 0.2; done
  echo "web-e2e: API at $1 did not start" >&2; return 1
}

PORT="$(free_port)" EMPTY_PORT="$(free_port)" DENIED_PORT="$(free_port)" ANALYTICS_PORT="$(free_port)"
export E2E_BASE_URL="http://127.0.0.1:$PORT" E2E_EMPTY_URL="http://127.0.0.1:$EMPTY_PORT"
export E2E_DENIED_URL="http://127.0.0.1:$DENIED_PORT" E2E_ANALYTICS_URL="http://127.0.0.1:$ANALYTICS_PORT"
echo "web-e2e: APIs on $E2E_BASE_URL (main), $E2E_EMPTY_URL (empty), $E2E_DENIED_URL (denied), $E2E_ANALYTICS_URL (analytics)"
start_api main "$PORT"; API_PID=$!
start_api empty "$EMPTY_PORT"; EMPTY_PID=$!
start_api denied "$DENIED_PORT" LA_CARTE_SIGNUP=allowlist LA_CARTE_FAKE_EMAIL=stranger@example.com; DENIED_PID=$!
start_api analytics "$ANALYTICS_PORT" LA_CARTE_POSTHOG_KEY=phc_test LA_CARTE_POSTHOG_HOST=https://posthog.invalid
ANALYTICS_PID=$!
wait_healthy "$E2E_BASE_URL" || { tail -20 "$LOG/api-main.log" >&2; exit 1; }
wait_healthy "$E2E_EMPTY_URL" || { tail -20 "$LOG/api-empty.log" >&2; exit 1; }
wait_healthy "$E2E_DENIED_URL" || { tail -20 "$LOG/api-denied.log" >&2; exit 1; }
wait_healthy "$E2E_ANALYTICS_URL" || { tail -20 "$LOG/api-analytics.log" >&2; exit 1; }

# The owner's deck, seeded as e2e.sh's (creation order = due order).
E2E_TOKEN="$("$ROOT/scripts/api-fake-signin.sh" "$E2E_BASE_URL")"
export E2E_TOKEN
source "$ROOT/scripts/_e2e-seed.sh"
seed_deck "$E2E_BASE_URL" "$E2E_TOKEN"

export E2E_SHOTS="$OUT/web"
# One JSON line per finished test (web/e2e/results-reporter.ts): survives a run killed by a CI step timeout.
export E2E_RESULTS="$LOG/results.jsonl"
rm -f "$E2E_RESULTS"
echo "web-e2e: playwright → $OUT"
status=0
npx playwright test --output "$TMP/test-results" "$@" 2>&1 | tee "$LOG/playwright.log" || status=$?  # pipefail
# Failures keep their traces and error contexts (the build folder is removed on exit).
[ "$status" -eq 0 ] || { rm -rf "$LOG/test-results"; cp -R "$TMP/test-results" "$LOG/test-results" 2>/dev/null || true; }
echo "web-e2e: $(find "$OUT/web" -name '*.png' | wc -l | tr -d ' ') screenshots in $OUT/web"
exit "$status"
