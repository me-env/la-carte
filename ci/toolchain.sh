#!/usr/bin/env bash
# CI only (first step after setup-xcode in every macOS job): print the runner image and the selected Xcode, and keep
# them in $RUNNER_TEMP/toolchain.txt. ci/boot-simulator.sh appends the simulator runtime it booted; ci/summary.sh puts
# the file on the run's page (failure summary and test time), so a failure can be matched to an image or toolchain.
# Xcode and the runtime are pinned in the workflows (env XCODE, OS); the image is GitHub's choice (docs/ci-cd.md →
# Runner and Xcode).
#   ci/toolchain.sh
set -euo pipefail
OUT="${RUNNER_TEMP:-/tmp}/toolchain.txt"
{
  echo "runner image: ${ImageOS:-?} ${ImageVersion:-?} (macOS $(sw_vers -productVersion), $(sysctl -n hw.ncpu) CPUs, $(($(sysctl -n hw.memsize) / 1073741824)) GB)"
  echo "xcode: $(xcodebuild -version | tr '\n' ' ' | sed 's/ *$//') at $(xcode-select -p)"
} | tee "$OUT"
if [ -n "${XCODE:-}" ] && ! xcodebuild -version | head -1 | grep -qE "^Xcode ${XCODE//./\\.}(\.0)?$"; then
  echo "::error title=Wrong Xcode::expected Xcode $XCODE (env XCODE), got $(xcodebuild -version | head -1)"
  exit 1
fi
