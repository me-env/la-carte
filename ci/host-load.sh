#!/usr/bin/env bash
# CI only: sample what loads the runner while a UI/E2E step runs, so a stall (API requests of 60–120 s, XCUITest
# queries of 30–60 s) can be traced to a process instead of guessed (docs/ci-cd.md → E2E host load).
# Every INTERVAL s (5) one block: time, load average, CPU use, memory (free / compressed / swap used, pageins + swapouts
# since the last sample) and the top 6 processes by CPU (%CPU, scheduling priority, RSS MB, command; simulator
# processes such as LaCarte, SpringBoard, backboardd are host processes too), then one `mem` line: resident memory
# (RSS) per group, to tell the app's own growth apart from pressure on the whole machine: the app (LaCarte, its
# widget and other extensions), the UI test runner, the APIs (Python + their uv parents), the rest of the simulator
# (CoreSimulator processes), xcodebuild, and the 3 largest processes. Runs until killed.
#
#   ci/host-load.sh <log> &     # start (the workflow kills it, or it stops when its parent step ends)
#   ci/host-load.sh --summary <log>   # the 10 worst samples by load (on the run's page, `if: always()`)
set -uo pipefail
if [[ ${1:-} == --summary ]]; then
  log=${2:?usage: ci/host-load.sh --summary <log>}
  out=${GITHUB_STEP_SUMMARY:-/dev/stdout}
  [[ -f "$log" ]] || { echo "### Host load"$'\n'"No log \`${log##*/}\`." >>"$out"; exit 0; }
  {
    echo "### Host load (worst 10 samples by 1-min load; full log in the artifact: ${log##*/})"
    echo '```'
    awk '/^== / { print }' "$log" | sort -t'|' -k2 -rn | head -10
    echo '```'
  } >>"$out"
  exit 0
fi
log=${1:?usage: ci/host-load.sh <log>}
INTERVAL=${INTERVAL:-5}
mkdir -p "$(dirname "$log")"
page=$(sysctl -n hw.pagesize) ncpu=$(sysctl -n hw.ncpu)
{
  echo "host: $ncpu CPUs, $(( $(sysctl -n hw.memsize) / 1048576 )) MB RAM, page $page B"
  echo "this job's shell: priority $(ps -o pri= -p $PPID), nice $(ps -o nice= -p $PPID) (the APIs and xcodebuild inherit it)"
} >>"$log"
prev_in=0 prev_out=0
while :; do
  vm=$(vm_stat)
  pages() { awk -v k="$1" -F: '$1 == k { gsub(/[ .]/, "", $2); print $2 }' <<<"$vm"; }
  free=$(( ($(pages "Pages free") + $(pages "Pages speculative")) * page / 1048576 ))
  comp=$(( $(pages "Pages occupied by compressor") * page / 1048576 ))
  ins=$(pages "Pageins") outs=$(pages "Swapouts")
  swap=$(sysctl -n vm.swapusage | awk '{ print $6 }')  # "used = 123.45M": the 6th field
  load=$(sysctl -n vm.loadavg | awk '{ print $2 }')
  cpu=$(ps -Ao pcpu= | awk -v n="$ncpu" '{ s += $1 } END { printf "%d", s / n }')  # % of all CPUs, ps' recent average
  # "== HH:MM:SS | load | CPU % | free MB | compressed MB | swap used | pageins | swapouts (since the last sample)"
  printf '== %s | %s | cpu %3d%% | free %d MB | compressed %d MB | swap %s | pageins +%d | swapouts +%d\n' \
    "$(date -u +%H:%M:%S)" "$load" "$cpu" "$free" "$comp" "$swap" $(( prev_in ? ins - prev_in : 0 )) \
    $(( prev_out ? outs - prev_out : 0 )) >>"$log"
  prev_in=$ins prev_out=$outs
  ps -Ao pcpu=,pri=,rss=,comm= -r | head -6 \
    | awk '{ c = $4; for (i = 5; i <= NF; i++) c = c " " $i; n = split(c, p, "/")
             printf "   %5.1f%% pri %2d %5d MB  %s\n", $1, $2, $3 / 1024, p[n] }' >>"$log"
  # comm is the full path on macOS: simulator processes live under …/CoreSimulator/… or a .simruntime bundle.
  ps -Ao rss=,comm= | awk '
    { mb = $1 / 1024; c = $2; for (i = 3; i <= NF; i++) c = c " " $i; n = split(c, p, "/"); name = p[n]
      if (c ~ /LaCarteUITests-Runner/) runner += mb
      else if (c ~ /\/LaCarte[^\/]*\.app\//) app += mb
      else if (tolower(name) ~ /^(python|uvicorn|uv$)/) api += mb
      else if (c ~ /CoreSimulator|\.simruntime/) sim += mb
      else if (name == "xcodebuild") xcb += mb
      # the 3 largest processes (insertion into top[1..3])
      for (k = 1; k <= 3; k++) if (mb > top[k]) { for (j = 3; j > k; j--) { top[j] = top[j-1]; tn[j] = tn[j-1] }
                                                  top[k] = mb; tn[k] = name; break } }
    END { printf "   mem MB: app %d | test runner %d | APIs %d | simulator (rest) %d | xcodebuild %d | largest:",
                 app, runner, api, sim, xcb
          for (k = 1; k <= 3; k++) printf " %s %d", tn[k], top[k]; print "" }' >>"$log"
  sleep "$INTERVAL"
done
