#!/usr/bin/env bash
# CI only: boot the UI-test simulator before xcodebuild and initialise its appearance service.
# On the macos-26 runner, a simulator first booted by xcodebuild ignored XCUIDevice.shared.appearance (every
# System-theme "-dark" screenshot was light, qa/reports/ci-ios26-triage.md). Booting it fully and switching
# the appearance once with simctl makes later XCUIDevice changes take effect.
# Same device as scripts/_ios-env.sh picks ($SIMULATOR on $OS, "latest" = newest iOS runtime).
#
#   ci/boot-simulator.sh            boot now (foreground)
#   ci/boot-simulator.sh --start    boot in the background (log + exit code in $RUNNER_TEMP), e.g. while building
#   ci/boot-simulator.sh --udid     only print the device's UDID (starts CoreSimulator, does not boot)
#   ci/boot-simulator.sh --wait     wait for that background boot (max 15 min), print its log, exit with its code
set -euo pipefail
STATE="${RUNNER_TEMP:-/tmp}/boot-simulator"
case "${1:-}" in
  --start)
    rm -f "$STATE.rc"
    ( set +e; "$0" > "$STATE.log" 2>&1; echo $? > "$STATE.rc.tmp"; mv "$STATE.rc.tmp" "$STATE.rc" ) &
    echo "Booting the simulator in the background (ci/boot-simulator.sh --wait)"; exit 0 ;;
  --wait)
    for _ in $(seq 1 900); do [ -f "$STATE.rc" ] && break; sleep 1; done
    cat "$STATE.log" 2>/dev/null || true
    [ -f "$STATE.rc" ] || { echo "::error::simulator boot did not finish in 15 min"; exit 1; }
    exit "$(cat "$STATE.rc")" ;;
esac
SECONDS=0
step() { echo "[$(printf '%3d' "$SECONDS") s] $*"; }
source "$(dirname "$0")/../scripts/_ios-env.sh"
[ "${1:-}" = --udid ] || step "start (CoreSimulator service)"

read -r UDID RUNTIME < <(xcrun simctl list devices available -j | python3 -I -c '
import json, re, sys
name, os_ = sys.argv[1], sys.argv[2]
runtimes = json.load(sys.stdin)["devices"]
def version(rt):  # com.apple.CoreSimulator.SimRuntime.iOS-26-1 -> (26, 1)
    return tuple(int(p) for p in rt.rsplit("iOS-", 1)[1].split("-"))
# Plain iOS-<n>[-<n>…] runtimes only: the xcode-27 image also has device-specific ones (iOS-27-1-iPhone19-…).
ios = sorted((rt for rt in runtimes if re.search(r"SimRuntime\.iOS-\d+(-\d+)*$", rt)), key=version, reverse=True)
if os_ != "latest":
    ios = [rt for rt in ios if version(rt)[:len(os_.split("."))] == tuple(int(p) for p in os_.split("."))]
for rt in ios:
    for d in runtimes[rt]:
        if d["name"] == name:
            print(d["udid"], rt.rsplit(".", 1)[1]); sys.exit()
sys.exit(f"no available simulator named {name!r} for iOS {os_}")
' "$SIMULATOR" "$OS")
[ -n "${UDID:-}" ] || exit 1

if [ "${1:-}" = --udid ]; then echo "$UDID"; exit 0; fi
step "booting $SIMULATOR ($OS → $RUNTIME): $UDID"
[ -z "${RUNNER_TEMP:-}" ] || echo "simulator: $SIMULATOR, runtime $RUNTIME ($(xcrun simctl list runtimes -j | python3 -I -c '
import json, sys
print(next((r["buildversion"] for r in json.load(sys.stdin)["runtimes"] if r["identifier"].endswith("." + sys.argv[1])), "?"))
' "$RUNTIME")), $UDID" >> "$RUNNER_TEMP/toolchain.txt"
xcrun simctl boot "$UDID" 2>/dev/null || true  # already booted is fine
xcrun simctl bootstatus "$UDID" -b >/dev/null
step "booted"
# SIM_LEAN=1 (E2E and every mock shard): stop and disable system services the app never uses, so the
# 3-vCPU / 7 GB runner has room for the app, the test runner and the local APIs. A fresh iOS 27 boot runs ≈ 290 processes; these jobs and what they
# start (Health/Fitness/News/Calendar widget extensions via chronod, Spotlight, Siri and Apple Intelligence, Screen
# Time, push) took 28 % of its CPU and RSS in the first 4 min (docs/ci-cd.md → E2E host load). WidgetUITests use the in-app
# gallery, not chronod. Not for smoke. A job missing from a runtime is skipped (errors ignored).
# CI only: the disables outlive `simctl erase`, and with more jobs disabled (Watch/Wallet) a later boot never finished.
LEAN_JOBS=(
  com.apple.chronod com.apple.apsd com.apple.amsengagementd
  com.apple.healthd com.apple.healthappd com.apple.fitnessintelligenced com.apple.fitnesscoachingd com.apple.finhealthd
  com.apple.searchd com.apple.hybridsearchd com.apple.spotlightknowledged com.apple.spotlightknowledged.updater
  com.apple.mediaanalysisd com.apple.photoanalysisd
  com.apple.siriinferenced com.apple.siriknowledged com.apple.sirittsd com.apple.siriactionsd com.apple.siri.context.service
  com.apple.intelligenceplatformd com.apple.intelligencecontextd com.apple.intelligenceflowd
  com.apple.knowledgeconstructiond
  com.apple.newsd com.apple.weatherd com.apple.tipsd com.apple.gamed com.apple.itunescloudd com.apple.icloudmailagent
  com.apple.remotemanagementd com.apple.MapKit.SnapshotService com.apple.routined
  com.apple.ScreenTimeAgent com.apple.familycircled com.apple.FamilyControlsAgent
)
if [ "${SIM_LEAN:-}" = 1 ]; then
  # disable: launchd won't start it again on demand; bootout: stop it now. One `simctl spawn` per call (≈ 0.3 s
  # locally): a simulator /bin/sh can't start simulator programs ("DYLD_ROOT_PATH not set").
  for j in "${LEAN_JOBS[@]}"; do
    xcrun simctl spawn "$UDID" launchctl disable "system/$j" 2>/dev/null || true
    xcrun simctl spawn "$UDID" launchctl bootout "system/$j" 2>/dev/null || true
  done
  step "lean: stopped ${#LEAN_JOBS[@]} system jobs; $(xcrun simctl spawn "$UDID" launchctl list | awk 'NR > 1 && $1 != "-"' | wc -l | tr -d ' ') jobs running"
fi
# No "slide to type" intro over the first keyboard a test opens (it swallowed typing in testDeck_addFromDeck).
# iOS 26+ reads the flag from com.apple.keyboard.preferences; older runtimes from com.apple.Preferences.
for domain in com.apple.keyboard.preferences com.apple.Preferences; do
  xcrun simctl spawn "$UDID" defaults write "$domain" DidShowContinuousPathIntroduction -bool true || true
done
step "keyboard intro flag: $(xcrun simctl spawn "$UDID" defaults read com.apple.keyboard.preferences DidShowContinuousPathIntroduction 2>&1)"
xcrun simctl ui "$UDID" appearance dark
xcrun simctl ui "$UDID" appearance light
step "appearance: $(xcrun simctl ui "$UDID" appearance)"
# A just-booted SpringBoard can refuse the first app launch ("failed preflight checks … Busy"): launch a system
# app once, so the test runner is not the first.
xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null && sleep 2 && xcrun simctl terminate "$UDID" com.apple.Preferences || true
step "ready"
