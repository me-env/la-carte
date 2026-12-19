#!/usr/bin/env bash
# CI only (last step of a job, `if: failure()`): puts why it failed on the run's summary page, so nobody has to
# open the raw log. Appends to $GITHUB_STEP_SUMMARY (stdout when unset) a `### <title>` header, then per log a code
# block with the lines that explain a failure: our `TESTS:` and `✘` lines, pytest `FAILED` / `E  ` lines,
# xcodebuild `error:` lines, each with the indented lines right after it. At most 60 lines per log ("… N more").
# No such line: the log's last 20 lines. Missing log: one line saying so. See docs/ci-cd.md → Failure summary.
# Both modes start with the job's toolchain ($RUNNER_TEMP/toolchain.txt from ci/toolchain.sh + ci/boot-simulator.sh)
# when the job wrote one, so a failure or a slow shard can be matched to a runner image, Xcode or runtime.
#   ci/summary.sh <title> <log>...
#
# --timing (UI shards, `if: always()`): a `### Test time: <title>` header with the minutes of tests in <log> (sum of
# the `Test Case … (N seconds)` lines, retries included) and those minutes per class, slowest first: the numbers to
# rebalance the shards with. Above WARN_MIN (30) minutes it also prints a `::warning` (the step times out at 40).
#   ci/summary.sh --timing <title> <log>
set -euo pipefail
fence='```'
toolchain() {
  local f="${RUNNER_TEMP:-/tmp}/toolchain.txt"
  [[ -f "$f" ]] || return 0
  sed 's/^/- /' "$f"
  echo
}
if [[ ${1:-} == --timing ]]; then
  title=${2:?usage: ci/summary.sh --timing <title> <log>} log=${3:?usage: ci/summary.sh --timing <title> <log>}
  WARN_MIN=${WARN_MIN:-30}
  out=${GITHUB_STEP_SUMMARY:-/dev/stdout}
  if [[ ! -f "$log" ]]; then
    echo "### Test time: $title"$'\n'"No log \`${log##*/}\` (the step did not run or wrote nothing)." >>"$out"
    exit 0
  fi
  # "Test Case '-[LaCarteUITests.DeckUITests testDeck_rowsFromAPI]' passed (12.345 seconds)." → per class: s, runs, failed
  per_class=$(LC_ALL=C sed -nE "s/.*Test Case '-\[[A-Za-z0-9_]+\.([A-Za-z0-9_]+) [A-Za-z0-9_]+\]' (passed|failed) \(([0-9.]+) seconds.*/\1 \3 \2/p" "$log" \
    | awk '{ s[$1] += $2; n[$1]++; if ($3 == "failed") f[$1]++ }
           END { for (c in s) printf "%.1f %s %d %d\n", s[c] / 60, c, n[c], f[c] }' | sort -rn)
  total=$(awk '{ t += $1 } END { printf "%.1f", t }' <<<"$per_class")  # 0.0 when no test finished
  {
    echo "### Test time: $title"
    toolchain
    echo "**$total min** of tests (warning above $WARN_MIN, step timeout 40). Per class (runs, failed attempts):"
    echo "$fence"
    if [[ -n "$per_class" ]]; then
      awk '{ printf "%5.1f min  %-26s %3d runs  %d failed\n", $1, $2, $3, $4 }' <<<"$per_class"
    else
      echo "(no test finished)"
    fi
    echo "$fence"
  } >>"$out"
  if awk -v t="$total" -v w="$WARN_MIN" 'BEGIN { exit !(t > w) }'; then
    echo "::warning title=UI shard near its timeout::$title ran $total min of tests (> $WARN_MIN; the step times out at 40). Move a class to a smaller shard: docs/ci-cd.md → Shards"
  fi
  exit 0
fi
title=${1:?usage: ci/summary.sh <title> <log>...}
shift
MAX=60 TAIL=20

{
  echo "### $title"
  toolchain
  for log in "$@"; do
    if [[ ! -f "$log" ]]; then
      echo "No log \`${log##*/}\` (the step did not run or wrote nothing)."
      continue
    fi
    echo "\`${log##*/}\`:"
    echo "$fence"
    LC_ALL=C awk -v max="$MAX" '
      /^TESTS:|✘|FAILED|^E  |error:/ { keep = 1; emit(); next }
      keep && /^[ \t]/ { emit(); next }
      { keep = 0 }
      function emit() { if (++n <= max) print }
      END { if (n > max) printf "… %d more\n", n - max; if (n == 0) exit 1 }
    ' "$log" || { echo "(no failure line found; last $TAIL lines)"; tail -n "$TAIL" "$log"; }
    echo "$fence"
  done
} >>"${GITHUB_STEP_SUMMARY:-/dev/stdout}"
