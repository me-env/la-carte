#!/usr/bin/env bash
# Argument parsing of scripts/ios-ui-test.sh (+ --split), no build or simulator (UI_PARSE_ONLY=1).
#   scripts/test-ui-args.sh
set -uo pipefail
UI="$(dirname "$0")/ios-ui-test.sh"; FAIL=0
check() {  # check <expected stdout, or "exit N"> <args…>
  local want="$1" got; shift
  got="$(UI_PARSE_ONLY=1 "$UI" "$@" 2>/dev/null)"; local code=$?
  [ "$code" -eq 0 ] || got="exit $code"
  if [ "$got" = "$want" ]; then echo "ok    $*"; else echo "FAIL  $*"$'\n'"      want: $want"$'\n'"      got:  $got"; FAIL=1; fi
}
T=-only-testing:LaCarteUITests/DeckUITests
check "RUN=057 ARGS=$T" 057 "$T"
check "exit 2" "$T"
check "exit 2" --smoke
check "N= WAIT= RUN=057 ARGS=$T" --split 057 "$T"
check "N= WAIT= RUN=059 ARGS=" --split 059
check "N=3 WAIT= RUN=057 ARGS=$T" --split 3 057 "$T"
check "N=2 WAIT=1 RUN=057 ARGS=$T" --split 2 --wait 057 "$T"
check "N= WAIT=1 RUN=057 ARGS=$T" --split --wait 057 "$T"
check "N= WAIT=1 RUN=057 ARGS=$T" --split 057 --wait "$T"
check "N= WAIT= RUN=my-run ARGS=$T" --split my-run "$T"
check "N=3 WAIT= RUN=my-run ARGS=" --split 3 my-run
check "exit 2" --split "$T"
check "N= WAIT=1 RUN=3 ARGS=$T" --split 3 --wait "$T"  # a lone number is the run name
exit "$FAIL"
