#!/usr/bin/env bash
# Run a command on the first free simulator of a small pool, holding that device's lock, so test runs from
# several checkouts/worktrees go side by side instead of queuing for one device.
#
#   scripts/_sim-pool.sh <command> [args...]     (the command reads $POOL_DESTINATION, an xcodebuild -destination)
#   SIM_POOL=ui scripts/_sim-pool.sh ...          (UI pool; default SIM_POOL=unit)
#
# unit: slot 1 is $UNIT_SIMULATOR (lock $UNIT_SIM_LOCK), slots 2..$UNIT_POOL_SIZE are "la-carte-unit-<n>".
# ui:   slot 1 is $SIMULATOR (lock $SIM_LOCK), slots 2..$UI_POOL_SIZE are "la-carte-ui-<n>".
# Slot 1 is the same device and lock as older scripts, so worktrees that still run them share it correctly.
# Any missing slot device is created on first use (slot 1's device type, $OS runtime: identical screenshots) and
# booted once; each slot has its own lock. Locally the slot's device is booted before the command, bounded
# (_ios-env.sh sim_boot: SIM_BOOT_TIMEOUT, at most SIM_BOOT_SLOTS boots at once); one that doesn't boot is skipped.
# After a run, a device grown past SIM_TRIM_GB is erased and re-booted.
# Tries each slot without waiting; if all are busy, retries every 2 s (fair enough for a handful of agents) until
# one frees up or LOCK_TIMEOUT passes (exit 75). Locks are the same kernel locks as scripts/_lock.sh (lockf,
# dropped on exit or crash) in LOCK_DIR, with the same holder notes.
set -euo pipefail
source "$(dirname "$0")/_ios-env.sh"
DIR="${LOCK_DIR:-/tmp/la-carte-locks}"
mkdir -p "$DIR"
if [ "${SIM_POOL:-unit}" = ui ]; then
  KIND=ui; MODEL="$SIMULATOR"; FIRST_LOCK="$SIM_LOCK"; FIRST_DEST="$DESTINATION"; SIZE="$UI_POOL_SIZE"
else
  KIND=unit; MODEL="$UNIT_SIMULATOR"; FIRST_LOCK="$UNIT_SIM_LOCK"; FIRST_DEST="$UNIT_DESTINATION"; SIZE="$UNIT_POOL_SIZE"
fi
# Internal (sim_boot in _ios-env.sh, holding a sim-boot slot): boot one device, bounded by SIM_BOOT_TIMEOUT.
if [ "${1:-}" = --boot ]; then
  if bounded "$SIM_BOOT_TIMEOUT" xcrun simctl bootstatus "$2" -b >/dev/null; then exit 0; fi
  S="$(sim_state "$2" || echo "unknown: simctl hung")"
  [ "$S" != Booted ] || exit 0
  echo "❌ $2 didn't boot within ${SIM_BOOT_TIMEOUT}s (state: ${S:-unknown})" >&2
  mkdir -p "$DIR"; echo "${S:-unknown}" >"$(sim_boot_failed "$2")"
  exit 1
fi
slot_lock() { if [ "$1" -eq 1 ]; then echo "$FIRST_LOCK"; else echo "sim-la-carte-$KIND-$1-$LOCK_OS"; fi; }

# Internal: we now hold slot $2's lock. Find or create its device, run the command, then trim the device.
if [ "${1:-}" = --on-slot ]; then
  SLOT="$2"; shift 2
  if [ "$SLOT" -eq 1 ] && [ -n "${CI:-}" ]; then export POOL_DESTINATION="$FIRST_DEST"; exec "$@"; fi  # CI boots it
  if [ "$SLOT" -eq 1 ]; then NAME="$MODEL"; else NAME="la-carte-$KIND-$SLOT"; fi
  # simctl not answering = CoreSimulatorService hung: no slot will do, tell the caller (.wedged) instead of hanging.
  wedged() {
    echo "❌ simctl doesn't answer (CoreSimulatorService hung): no simulator can run. Run scripts/unstick.sh, then" \
      "scripts/_sim-service.sh --restart or reboot (docs/dev-velocity.md, \"Wedged simulators\")" >&2
    if [ -n "${POOL_MARK:-}" ]; then : >"$POOL_MARK"; : >"$POOL_MARK.wedged"; fi
    exit 70
  }
  RUNTIMES="$(bounded 60 xcrun simctl list runtimes)" || wedged
  if [ "$OS" = latest ]; then
    RUNTIME="$(echo "$RUNTIMES" | sed -n 's/^iOS \([0-9.]*\) .* - \(com\.apple\.[^ ]*\).*/\1 \2/p' \
      | sort -t. -k1,1n -k2,2n | tail -1 | cut -d' ' -f2)"
  else
    RUNTIME="$(echo "$RUNTIMES" | sed -n "s/^iOS ${OS//./\\.} .* - \(com\.apple\.[^ ]*\).*/\1/p" | head -1)"
  fi
  [ -n "$RUNTIME" ] || { echo "no iOS $OS simulator runtime installed" >&2; exit 72; }
  # Several devices with this name (e.g. a duplicate made while the service didn't list the images): take the same
  # one every time (lowest UDID) and say so; the run targets it by UDID, so the name's ambiguity never matters.
  UDIDS="$(sim_named "$RUNTIME" "$NAME")" || wedged
  UDID="$(echo "$UDIDS" | head -1)"
  if [ "$(echo "$UDIDS" | wc -w)" -gt 1 ]; then
    echo "⚠️  $(echo "$UDIDS" | wc -w | tr -d ' ') simulators named $NAME ($(echo $UDIDS | tr ' ' ',')): using $UDID. Delete the extra one under its lock (docs/dev-velocity.md, \"Duplicate devices\")" >&2
  fi
  if [ -z "$UDID" ]; then
    echo "📱 creating simulator $NAME ($MODEL, $RUNTIME), about 2 GB once used" >&2
    UDID="$(sim_create "$NAME" "$MODEL" "$RUNTIME")" || exit 72
  fi
  if sim_audio_stuck "$UDID"; then  # never usable until a reboot: let the caller try the next slot
    echo "🔒 skipping $NAME ($UDID): the simulator audio service is stuck on it, every launch there fails until a reboot (docs/dev-velocity.md, \"Stuck simulator audio\")" >&2
    if [ -n "${POOL_MARK:-}" ]; then : >"$POOL_MARK"; : >"$POOL_MARK.stuck"; fi
    exit 70
  fi
  sim_appearance_ready "$UDID"
  # Local: boot it here, bounded and at most SIM_BOOT_SLOTS at once (_ios-env.sh sim_boot), not inside xcodebuild where
  # a hung boot waits forever. One that doesn't boot is skipped like a stuck one: the caller tries the next slot.
  if [ -z "${CI:-}" ]; then
    B=0; sim_boot "$UDID" || B=$?
    [ "$B" -ne 124 ] || wedged
    if [ "$B" -ne 0 ]; then
      echo "🔒 skipping $NAME ($UDID): it didn't boot within ${SIM_BOOT_TIMEOUT}s or is stuck booting/shutting down;" \
        "trying another slot. Stays stuck: scripts/unstick.sh (docs/dev-velocity.md, \"Wedged simulators\")" >&2
      if [ -n "${POOL_MARK:-}" ]; then : >"$POOL_MARK"; : >"$POOL_MARK.stuck"; fi
      exit 70
    fi
  fi
  export POOL_DESTINATION="platform=iOS Simulator,id=$UDID"   # by UDID, slot 1 too: a name can match two devices
  [ -z "${CI:-}" ] || exec "$@"
  # Stall guard (local only): the command's whole tree used < POOL_STALL_CPU s (1) of CPU for POOL_STALL_MIN min (15;
  # 0 = off) -> killed, exit 124. A test run that waits on a hung simulator/daemon sits at 0% CPU for hours otherwise
  # (2026-11-26: three runs, 4-5 h). It doesn't count the simulator's own processes, only xcodebuild's tree.
  # Leftovers of a killed run can't hold our output open (guarded, _proc.sh).
  STATUS=0; guarded "${POOL_STALL_MIN:-15}" "${POOL_STALL_CPU:-1}" "$@" || STATUS=$?
  # A stalled run (124) leaves the device suspect: return now, no simctl call that could hang as well.
  [ "$STATUS" -ne 124 ] || exit 124
  # Stop the regrowth (docs/dev-velocity.md): past SIM_TRIM_GB, erase the device and boot it once again, still
  # under its lock, so the next run gets a small, warm device.
  # du exits 1 on any unreadable entry (an image's .fseventsd, files vanishing while the device shuts down): under
  # set -e that used to end the pool with 1 and turn every run's result (pass or 65) into exit 1.
  KB="$({ du -sk "$SIM_DEVICES_DIR/$UDID/" 2>/dev/null || true; } | cut -f1)"
  if [ "${KB:-0}" -gt $((SIM_TRIM_GB * 1024 * 1024)) ]; then
    echo "🧹 $NAME uses $((KB / 1024 / 1024)) GB (> SIM_TRIM_GB=$SIM_TRIM_GB): erasing it and booting it once (~1 min)" >&2
    bounded 60 xcrun simctl shutdown "$UDID" >/dev/null || true
    bounded 300 xcrun simctl erase "$UDID" && sim_prewarm "$UDID"
  fi
  exit "$STATUS"
fi

[ $# -ge 1 ] || { echo "usage: $0 <command> [args...]" >&2; exit 64; }
for k in $(seq 1 "$SIZE"); do  # an outer caller already holds a slot: use it
  case " ${LACARTE_HELD_LOCKS:-} " in *" $(slot_lock "$k") "*) exec "$0" --on-slot "$k" "$@" ;; esac
done
export LACARTE_LOCK_LABEL="${LACARTE_LOCK_LABEL:-$({ bounded 5 ps -o command= -p $PPID || true; } | cut -c1-120)}"
TIMEOUT="${LOCK_TIMEOUT:-3600}"
MARK="$(mktemp)"; trap 'rm -f "$MARK" "$MARK.stuck" "$MARK.wedged"' EXIT   # removed by the locked command once it starts
export POOL_MARK="$MARK"   # --on-slot recreates it (+ .stuck) when it refuses a stuck device: try the next slot
STUCK=""                   # slots refused this run
holders() { for k in $(seq 1 "$SIZE"); do printf '\n  %s: %s' "$(slot_lock "$k")" \
  "$(cat "$DIR/$(slot_lock "$k").lock.holder" 2>/dev/null || echo '?')"; done; }
WAITING=""
while :; do
  for k in $(seq 1 "$SIZE"); do
    case " $STUCK " in *" $k "*) continue ;; esac
    NAME="$(slot_lock "$k")"; FILE="$DIR/$NAME.lock"
    HOLDER="${LACARTE_AGENT:-unnamed agent} · $LACARTE_LOCK_LABEL · pid $$ · since $(date +%H:%M:%S)"
    : >"$MARK"
    set +e
    # shellcheck disable=SC2016  # $1..$3 expand inside the child shell
    LACARTE_HELD_LOCKS="${LACARTE_HELD_LOCKS:-} $NAME" lockf -s -k -t 0 "$FILE" \
      /bin/sh -c 'rm -f "$1"; printf "%s\n" "$2" >"$3.holder"; shift 3; exec "$@"' \
      sh "$MARK" "$HOLDER" "$FILE" "$0" --on-slot "$k" "$@"
    STATUS=$?
    set -e
    [ -e "$MARK" ] || exit "$STATUS"   # the command ran on this slot: its exit code is ours
    if [ -e "$MARK.wedged" ]; then exit 70; fi   # simctl hung: no other slot can do better
    if [ -e "$MARK.stuck" ]; then rm -f "$MARK.stuck"; STUCK="$STUCK $k"; fi
  done
  if [ "$(echo $STUCK | wc -w)" -ge "$SIZE" ]; then
    echo "❌ every $KIND-test simulator is unusable (stuck audio service, or didn't boot within ${SIM_BOOT_TIMEOUT}s):" \
      "run scripts/unstick.sh; it says whether to restart CoreSimulatorService or reboot (docs/dev-velocity.md)" >&2
    exit 70
  fi
  if [ -z "$WAITING" ]; then
    WAITING=$SECONDS
    echo "🔒 all $SIZE $KIND-test simulators busy, waiting (up to ${TIMEOUT}s), held by:$(holders)" >&2
  elif [ $((SECONDS - WAITING)) -ge "$TIMEOUT" ]; then
    echo "🔒 gave up after ${TIMEOUT}s waiting for a $KIND-test simulator, held by:$(holders)" >&2
    exit 75
  fi
  sleep 2
done
