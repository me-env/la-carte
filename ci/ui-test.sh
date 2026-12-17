#!/usr/bin/env bash
# CI only: run a UI test command (scripts/ios-ui-test.sh or scripts/e2e.sh) and retry it once when no test ran
# at all from prebuilt products (UI_TEST_PRODUCTS, so no build to blame). A refused runner ("preflight checks …
# Busy") is retried inside the scripts themselves (scripts/_ui-retry.sh), never here: their logs mention it even
# when the retry then ran and a test really failed. Test failures: only the full-suite shards retry them
# (xcodebuild -retry-tests-on-failure, set in ci.yml); this script flags each test that passed only on retry.
# UI_TEST_DEADLINE=<s>: after that many seconds, interrupt this command's own xcodebuild (SIGINT: it ends the run and
# writes the result bundle) so the script still exports screenshots + logs before the step's timeout-minutes kills
# everything (backlog 99). Set it a few minutes below the step timeout; the run then fails with an ::error.
#
#   ci/ui-test.sh scripts/ios-ui-test.sh ci-deck -only-testing:…
set -uo pipefail
LOG="${RUNNER_TEMP:-/tmp}/ui-test-$$.log"
STOPPED="$LOG.deadline"; rm -f "$STOPPED"
infra() { [ -n "${UI_TEST_PRODUCTS:-}" ] && [ ! -f "$STOPPED" ] && grep -q "^TESTS: none run" "$LOG"; }
descendants() { local c; for c in $(pgrep -P "$1"); do echo "$c"; descendants "$c"; done; }
xcodebuilds() { local p; for p in $(descendants "$1"); do [ "$(basename "$(ps -o comm= -p "$p" 2>/dev/null)")" = xcodebuild ] && echo "$p"; done; }
if [ -n "${UI_TEST_DEADLINE:-}" ]; then
  ME=$$
  (
    sleep "$UI_TEST_DEADLINE"
    # Tests already over, only the export left: nothing to stop (run 50000782574: transit-maps was failed here 0.3 s
    # after "** TEST EXECUTE SUCCEEDED **", all 16 tests green).
    grep -qE '^\*\* TEST( EXECUTE)? (SUCCEEDED|FAILED) \*\*' "$LOG" && exit 0
    touch "$STOPPED"
    echo "::error title=UI tests stopped at the deadline::still running after ${UI_TEST_DEADLINE} s: interrupted to keep the screenshots and logs (docs/ci-cd.md → Shards)"
    pids=$(xcodebuilds "$ME"); [ -z "$pids" ] || kill -INT $pids 2>/dev/null
    sleep 90  # SIGINT normally ends xcodebuild in seconds; force it so the export still runs
    pids=$(xcodebuilds "$ME"); [ -z "$pids" ] || kill -KILL $pids 2>/dev/null
  ) &
  WATCHDOG=$!
  trap 'c=$(pgrep -P "$WATCHDOG"); kill "$WATCHDOG" 2>/dev/null; [ -z "$c" ] || kill $c 2>/dev/null' EXIT  # + its sleep
fi
"$@" 2>&1 | tee "$LOG"
STATUS=${PIPESTATUS[0]}
if [ -f "$STOPPED" ] && [ "$STATUS" -eq 0 ]; then STATUS=1; fi  # stopped tests never pass
if [ "$STATUS" -ne 0 ] && infra; then
  echo "::warning title=CI infra (not a test failure)::prebuilt products ran no test; retrying once"
  sleep 30
  "$@"
  STATUS=$?
fi
# Tests that failed, then passed on a retry (-retry-tests-on-failure): green, but listed for their owner.
grep -oE "Test Case '-\[LaCarteUITests\.[A-Za-z0-9_]+ [A-Za-z0-9_]+\]' failed" "$LOG" | sort -u | while read -r line; do
  t=$(sed -E "s/.*\.([A-Za-z0-9_]+) ([A-Za-z0-9_]+)\].*/\1\/\2/" <<<"$line")
  grep -qE "Test Case '-\[LaCarteUITests\.${t%/*} ${t#*/}\]' passed" "$LOG" \
    && echo "::warning title=Flaky UI test (passed on retry)::$t — owner qa-validator, see docs/ci-cd.md → Flaky tests"
done
exit "$STATUS"
