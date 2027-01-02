#!/usr/bin/env bash
# Full-stack E2E: fresh API + seeded deck → UI tests against it → screenshots in qa/screenshots/<run>.
# The UI run waits for the build/simulator locks itself (scripts/ios-ui-test.sh); the APIs are private to this run.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$(dirname "$0")/_proc.sh"; stage "e2e: setup"  # stage lines + "still waiting at" warnings
RUN="${1:-e2e-$(date +%Y%m%d-%H%M%S)}"
# Extra args (`-only-testing:…`, `-test-iterations N`) replace the default live-test list, e.g. to rerun one test.
ONLY=("${@:2}")
# Free ports picked by the OS, so several e2e runs (or a dev API) never clash. Override with E2E_PORT(S).
free_port() { python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
PORT="${E2E_PORT:-$(free_port)}"
EMPTY_PORT="${E2E_EMPTY_PORT:-$(free_port)}"
TMP="$(mktemp -d)"
export LA_CARTE_API_URL="http://127.0.0.1:$PORT"
# Spec 030b AC 18: the main API signs its owner in through the fake identity provider; the app's sign-in runs over
# HTTP (scripts/api-fake-signin.sh: PKCE as `la-carte-ios`, then POST /me/tokens) and the PAT it mints seeds the deck
# and is the UI tests' token. The empty and activity APIs import that same PAT as their owner's (LA_CARTE_API_TOKEN
# on a fresh database), so one token reaches all three.
OWNER_EMAIL="e2e@example.com"  # placeholder owner, never a real address

(cd "$ROOT/api" && LA_CARTE_DATABASE_URL="sqlite:///$TMP/e2e.db" LA_CARTE_OWNER_EMAIL="$OWNER_EMAIL" \
  LA_CARTE_IDENTITY_PROVIDER=fake LA_CARTE_FAKE_EMAIL="$OWNER_EMAIL" LA_CARTE_PORT="$PORT" \
  exec uv run la-carte-api) >"$TMP/api.log" 2>&1 &
API_PID=$!
EMPTY_PID="" ACTIVITY_PID="" LATENCY_PID="" CAPTURE_PID=""
# The APIs' logs, the PostHog captures and the activity API's database (spec 060 QA runs the health check on it) are kept in qa/screenshots/<run>/logs/api/ (spec 037 QA reads them).
save_logs() {
  kill $API_PID $EMPTY_PID $ACTIVITY_PID $LATENCY_PID 2>/dev/null || true; sleep 2  # graceful shutdown flushes PostHog
  kill $CAPTURE_PID 2>/dev/null || true
  mkdir -p "$ROOT/qa/screenshots/$RUN/logs/api" && cp "$TMP"/*.log "$TMP"/*.jsonl "$TMP"/e2e-activity.db "$ROOT/qa/screenshots/$RUN/logs/api/" 2>/dev/null || true
  rm -rf "$TMP"
}
# The trap keeps the exit code: e2e.sh exits with ios-ui-test.sh's (xcodebuild's).
trap save_logs EXIT
wait_healthy() {
  for _ in $(seq 1 300); do curl -sf "$1/health" >/dev/null && return 0; sleep 0.2; done
  echo "e2e: API at $1 did not start" >&2; return 1
}
wait_healthy "$LA_CARTE_API_URL" || { tail -20 "$TMP/api.log" >&2; exit 1; }
LA_CARTE_API_TOKEN="$("$ROOT/scripts/api-fake-signin.sh" "$LA_CARTE_API_URL")"
export LA_CARTE_API_TOKEN

# Second, never-seeded API: the empty-deck state (`next_due: null`) against the real backend (spec 001 #6).
export TEST_RUNNER_LA_CARTE_EMPTY_API_URL="http://127.0.0.1:$EMPTY_PORT"
(cd "$ROOT/api" && LA_CARTE_DATABASE_URL="sqlite:///$TMP/e2e-empty.db" LA_CARTE_OWNER_EMAIL="$OWNER_EMAIL" \
  LA_CARTE_API_TOKEN="$LA_CARTE_API_TOKEN" LA_CARTE_PORT="$EMPTY_PORT" \
  exec uv run la-carte-api) >"$TMP/api-empty.log" 2>&1 &
EMPTY_PID=$!
# Third API for spec 029 #32 (activity log): 4 cards of its own, so studying 3 leaves the other suites' decks alone.
ACTIVITY_PORT="${E2E_ACTIVITY_PORT:-$(free_port)}"
export TEST_RUNNER_LA_CARTE_ACTIVITY_API_URL="http://127.0.0.1:$ACTIVITY_PORT"
(cd "$ROOT/api" && LA_CARTE_DATABASE_URL="sqlite:///$TMP/e2e-activity.db" LA_CARTE_OWNER_EMAIL="$OWNER_EMAIL" \
  LA_CARTE_API_TOKEN="$LA_CARTE_API_TOKEN" LA_CARTE_PORT="$ACTIVITY_PORT" \
  exec uv run la-carte-api) >"$TMP/api-activity.log" 2>&1 &
ACTIVITY_PID=$!
# Fourth API for spec 037 #12 (study latency): 2 cards of its own, PostHog on (phc_test) towards a local capture
# server (qa/tools/posthog-capture.py), so the test reads back both the stored and the forwarded events.
LATENCY_PORT="${E2E_LATENCY_PORT:-$(free_port)}" CAPTURE_PORT="${E2E_CAPTURE_PORT:-$(free_port)}"
export TEST_RUNNER_LA_CARTE_LATENCY_API_URL="http://127.0.0.1:$LATENCY_PORT"
export TEST_RUNNER_LA_CARTE_POSTHOG_CAPTURE_URL="http://127.0.0.1:$CAPTURE_PORT"
(cd "$ROOT/api" && exec uv run python "$ROOT/qa/tools/posthog-capture.py" --port "$CAPTURE_PORT" \
  --out "$TMP/posthog-capture.jsonl") >"$TMP/posthog-capture.log" 2>&1 &
CAPTURE_PID=$!
(cd "$ROOT/api" && LA_CARTE_DATABASE_URL="sqlite:///$TMP/e2e-latency.db" LA_CARTE_OWNER_EMAIL="$OWNER_EMAIL" \
  LA_CARTE_API_TOKEN="$LA_CARTE_API_TOKEN" LA_CARTE_PORT="$LATENCY_PORT" LA_CARTE_POSTHOG_KEY=phc_test \
  LA_CARTE_POSTHOG_HOST="$TEST_RUNNER_LA_CARTE_POSTHOG_CAPTURE_URL" exec uv run la-carte-api) >"$TMP/api-latency.log" 2>&1 &
LATENCY_PID=$!
wait_healthy "$TEST_RUNNER_LA_CARTE_LATENCY_API_URL" || { tail -20 "$TMP/api-latency.log" >&2; exit 1; }
wait_healthy "$TEST_RUNNER_LA_CARTE_EMPTY_API_URL" || { tail -20 "$TMP/api-empty.log" >&2; exit 1; }
wait_healthy "$TEST_RUNNER_LA_CARTE_ACTIVITY_API_URL" || { tail -20 "$TMP/api-activity.log" >&2; exit 1; }
for url in "$TEST_RUNNER_LA_CARTE_EMPTY_API_URL" "$TEST_RUNNER_LA_CARTE_ACTIVITY_API_URL" \
  "$TEST_RUNNER_LA_CARTE_LATENCY_API_URL"; do
  curl -sf "$url/me" -H "Authorization: Bearer $LA_CARTE_API_TOKEN" >/dev/null \
    || { echo "e2e: the signed-in PAT can't read $url/me" >&2; exit 1; }
done

# Seed order matters: spec 001 #10 studies `greeting` then `gratitude` (due order = creation order).
source "$ROOT/scripts/_e2e-seed.sh"
seed_deck "$LA_CARTE_API_URL" "$LA_CARTE_API_TOKEN"
for pair in "river|flowing water" "mountain|a high hill" "lantern|a portable light" "harbor|a sheltered port"; do
  curl -sf -X POST "$TEST_RUNNER_LA_CARTE_ACTIVITY_API_URL/cards" -H "Authorization: Bearer $LA_CARTE_API_TOKEN" \
    -H 'Content-Type: application/json' \
    -d "{\"front\":\"${pair%%|*}\",\"back\":\"${pair##*|}\"}" >/dev/null
done
for pair in "anchor|holds a ship in place" "compass|points north"; do  # spec 037: due order = creation order
  curl -sf -X POST "$TEST_RUNNER_LA_CARTE_LATENCY_API_URL/cards" -H "Authorization: Bearer $LA_CARTE_API_TOKEN" \
    -H 'Content-Type: application/json' \
    -d "{\"front\":\"${pair%%|*}\",\"back\":\"${pair##*|}\"}" >/dev/null
done

# Spec 003 #9 launches with no API env, types this API's URL + token in Settings and only reads (GET /stats,
# study), so it leaves the deck as seeded. One worker runs classes serially, alphabetically: Deck, Settings,
# Study, Theme.
# Spec 004 forest live check only reads (study + deck), so it can run last.
# Spec 002 #13 adds "feline"/"cat" from study and deletes it again (net zero), so it can run before 001's flow.
# Spec 014c #17 adds a person from the deck and deletes it; 014d #11 posts a person to the EMPTY API, studies it and
# deletes it (both net zero; Notes runs after Deck, before Study).
# Spec 015b #12 posts a card to the EMPTY API, reports it (drop) and deletes it (net zero for the empty-deck check).
# Spec 021 reads /stats' ladder counts and opens the milestones popover (read-only; StudyMilestones runs before Study).
# Spec 028 posts three notes to the EMPTY API (one reported, one rated in the app), checks the deck labels against
# /cards/due, and deletes them (net zero; Deck runs before Study).
# Spec 010 #16 edits greeting's back to "hello!" then PATCHes it back (net zero); StudyEdit runs before Study.
# Spec 035 posts two notes to the EMPTY API, rates them over REST, opens the memory chart and deletes them (net zero;
# Curves runs first).
# Spec 038 #19 posts one card to the EMPTY API, rates it Got it, swipes back, re-rates it Forgot, checks /activity and
# MCP review_history, and deletes it (net zero; Rerate runs before Study).
# Spec 029 #32 studies 3 of the ACTIVITY API's 4 cards (its own deck, so order doesn't matter); spec 060 #23 then
# opens Cards and backgrounds/foregrounds on it (read-only); backlog 167 then counts its launch/foreground loads and
# rates one card (adds one first when nothing is due).
# Spec 037 #12 studies the LATENCY API's 2 cards (its own deck, PostHog on).
# Spec 040 #20 posts one card to the EMPTY API, rates it Forgot over REST (due in ~1 min), resumes the app after it
# is due, and deletes it (net zero; InstantFrame runs before Study).
# Spec 039 imports Lyon metro line A into the EMPTY API (POST /networks; Paris is drawn as maps since spec 049),
# studies Perrache's strip and removes the network again (DELETE /networks/{id}: net zero; Transit runs after Study).
# Spec 049 imports Paris metro line 1 (map cards), studies La Défense's map and removes the network again (net zero).
# Spec 051 imports Paris metro line 1 with only the place angle, taps La Défense on the network map, rates it Got it and
# removes the network again (net zero).
# Spec 046 #21 long-presses the EMPTY API's empty deck, sends feedback (POST /feedback), finds it with MCP
# list_feedback and closes it (no card change).
stage "e2e: live UI tests (ios-ui-test.sh)"
DEFAULT_ONLY=(
  "-only-testing:LaCarteUITests/ActivityUITests/testActivity_eventsArriveAfterRelaunch_liveAPI"
  "-only-testing:LaCarteUITests/ActivityUITests/testActivity_healthTelemetry_liveAPI"
  "-only-testing:LaCarteUITests/ActivityUITests/testActivity_noDuplicateRequests_liveAPI"
  "-only-testing:LaCarteUITests/CurvesUITests/testCurves_todayChart_liveAPI"
  "-only-testing:LaCarteUITests/DeckUITests/testDeck_addFromStudyThenDelete_liveAPI"
  "-only-testing:LaCarteUITests/DeckUITests/testDeckLabels_matchStudy_liveAPI"
  "-only-testing:LaCarteUITests/InstantFrameUITests/testInstantFrame_resume_liveAPI"
  "-only-testing:LaCarteUITests/NotesUITests/testNoteEditor_personCreateDelete_liveAPI"
  "-only-testing:LaCarteUITests/NotesUITests/testNotesStudy_unreachablePhoto_liveAPI"
  "-only-testing:LaCarteUITests/PersonDescriptionUITests/testPersonDescription_studyKeepsRaw_liveAPI"
  "-only-testing:LaCarteUITests/RerateUITests/testRerate_rateBackRerate_liveAPI"
  "-only-testing:LaCarteUITests/ReportUITests/testReport_dropCard_liveAPI"
  "-only-testing:LaCarteUITests/PlaceMapUITests/testPlace_importedPlace_liveAPI"
  "-only-testing:LaCarteUITests/PlaceMapUITests/testPlace_againRequeueOneLine_liveAPI"
  "-only-testing:LaCarteUITests/StationMapUITests/testStationMap_importedMap_liveAPI"
  "-only-testing:LaCarteUITests/StationMapUITests/testStationMap_landmarks_liveAPI"
  "-only-testing:LaCarteUITests/StudyEditUITests/testStudyEdit_appendToBack_liveAPI"
  "-only-testing:LaCarteUITests/StudyLatencyUITests/testStudyLatency_loggedAndForwarded_liveAPI"
  "-only-testing:LaCarteUITests/StudyMenuUITests/testStudyMenu_sendFeedback_liveAPI"
  "-only-testing:LaCarteUITests/StudyMilestonesUITests/testStudyMilestones_ladderFromStats_liveAPI"
  "-only-testing:LaCarteUITests/StudyUITests/testStudy_revealRateToCaughtUp_liveAPI"
  "-only-testing:LaCarteUITests/StudyUITests/testStudy_emptyDeck_liveAPI"
  "-only-testing:LaCarteUITests/ThemeUITests/testTheme_forestDeck_liveAPI"
  "-only-testing:LaCarteUITests/TransitUITests/testTransit_importedStrip_liveAPI"
)
[ ${#ONLY[@]} -gt 0 ] || ONLY=("${DEFAULT_ONLY[@]}")
UI_WORKERS=1 "$ROOT/scripts/ios-ui-test.sh" "$RUN" "${ONLY[@]}"
