#!/usr/bin/env bash
# CI only (last step of a job, `if: failure()`): puts why it failed on the run's summary page, so nobody has to
# open the raw log. Appends to $GITHUB_STEP_SUMMARY (stdout when unset) a `### <title>` header, then per log a code
# block with the lines that explain a failure: our `TESTS:` and `✘` lines, pytest `FAILED` / `E  ` lines,
# xcodebuild `error:` lines, each with the indented lines right after it. At most 60 lines per log ("… N more").
# No such line: the log's last 20 lines. Missing log: one line saying so. See docs/ci-cd.md → Failure summary.
#   ci/summary.sh <title> <log>...
set -euo pipefail
title=${1:?usage: ci/summary.sh <title> <log>...}
shift
MAX=60 TAIL=20
fence='```'

{
  echo "### $title"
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
