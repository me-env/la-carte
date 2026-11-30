#!/usr/bin/env bash
# web-render.sh: full-page WebKit renders of the API's web pages (spec 030h), with a boxes.json per render for
# `design-review.py --mode web`. Owner: tooling-lead (render method agreed with design-lead and qa-validator).
#
#   scripts/web-render.sh --out DIR [--root CHECKOUT] [--only landing|privacy|support|connect] [--width 390[,1280]]
#                         [--scheme light|dark] [--state set|unset] [--reduce-motion] [--viewport] [--jobs N]
#                         [--details-open]
#   scripts/web-render.sh --out DIR --url http://127.0.0.1:8000 [--state set] [filters]   # an already running server
#   scripts/web-render.sh --out DIR --file diagram.svg [--file page.html] [--width 680]    # local files
#
# Default: pages / /privacy /support /connect (slugs landing, privacy, support, connect) x widths 320,390,1280 x schemes light,dark x
# states unset,set = 36 renders. Each state is the REAL API (`uv run --project <root>/api uvicorn ...`) on a free
# loopback port with a temp SQLite DB, cwd a temp dir (so api/.env is never read) and every inherited LA_CARTE_* var
# dropped: `unset` = no page settings, `set` = LA_CARTE_SUPPORT_EMAIL=help@example.com,
# LA_CARTE_APP_STORE_URL=https://apps.apple.com/app/id0, LA_CARTE_OPERATOR_NAME=Example. Stopped on exit, error, Ctrl-C.
# --root: the checkout whose api/ is served (default this repo); printed with its short HEAD (+ "-dirty" when api/ has
# uncommitted changes) and stored in every boxes.json. QA writes to qa/screenshots/<run>/web/.
#
# Output: DIR/<slug>-<width>-<scheme>-<state>[-reduce][-open].png at exactly 2x CSS px (whatever the screen), the whole
# document height (--viewport: just the first screen: 844 tall at 390, 693 at 320, 800 from 600 wide), plus
# <same name>.boxes.json (url, root, head, css size, scrollWidth/clientWidth, every img/picture/video/svg/figure/
# section/header/footer/nav/h1-h3/p/li/a/button: CSS path, rect, natural size, currentSrc, object-fit, colour, effective
# background, font, lines and max characters per line; overflow and broken images). --file: <stem>-<width>-<scheme>.
# --reduce-motion adds a -reduce render of each case with prefers-reduced-motion: reduce forced on (matchMedia shim +
# CSSMediaRule rewrite; WebKit has no switch for it).
# --details-open adds an -open render of each case with every <details> opened by a user script (render-only: the page
# file and what the API serves are unchanged); boxes.json says details_open. A page without <details> prints
# "<name>-open: no <details>, skipped" and writes nothing. boxes.json also lists pre/code/details/summary (pre/code with
# overflow_x: content wider than the box).
# Per case: fresh non-persistent WebKit store (no HTTP cache: the pages are max-age=300), waits for load, fonts,
# images, videos (paused on the poster), animations finished, 2 animation frames; 10 s timeout (WEB_RENDER_TIMEOUT).
# One WebKit process renders every case, --jobs at a time (default 4). The Swift half (scripts/web-render.swift) is
# compiled into build/web-render/ when the source is newer.
# Exit: 0 clean; 1 overflow (scrollWidth > clientWidth, or an element past the left/right edge) or a broken image,
# printed after ALL PNGs are written; 2 a case failed (timeout, HTTP error) or the API didn't start.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit "${1:-64}"; }

OUT="" ROOT="$REPO" URL="" FILES=() ONLY="" WIDTHS="320,390,1280" SCHEMES="light,dark" STATES="" REDUCE=0 VIEWPORT=0
OPEN=0 JOBS="${WEB_RENDER_JOBS:-4}"
while [ $# -gt 0 ]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --root) ROOT="$2"; shift 2 ;;
    --url) URL="${2%/}"; shift 2 ;;
    --file) FILES+=("$2"); shift 2 ;;
    --only) ONLY="$2"; shift 2 ;;
    --width) WIDTHS="$2"; shift 2 ;;
    --scheme) SCHEMES="$2"; shift 2 ;;
    --state) STATES="$2"; shift 2 ;;
    --reduce-motion) REDUCE=1; shift ;;
    --viewport) VIEWPORT=1; shift ;;
    --details-open) OPEN=1; shift ;;
    --jobs) JOBS="$2"; shift 2 ;;
    -h|--help) usage 0 ;;
    *) echo "web-render: unknown argument $1" >&2; usage ;;
  esac
done
[ -n "$OUT" ] || { echo "web-render: --out DIR is required" >&2; usage; }
case "$SCHEMES" in light|dark|light,dark|dark,light) ;; *) echo "web-render: --scheme light|dark" >&2; exit 64 ;; esac
case "${STATES:-x}" in x|set|unset|set,unset|unset,set) ;; *) echo "web-render: --state set|unset" >&2; exit 64 ;; esac
ROOT="$(cd "$ROOT" && pwd)"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

# Build the Swift half when its source is newer (atomic: parallel runs don't see a half-written binary).
BIN="$REPO/build/web-render/web-render"
if [ ! -x "$BIN" ] || [ "$HERE/web-render.swift" -nt "$BIN" ]; then
  mkdir -p "$(dirname "$BIN")"
  swiftc -O -swift-version 5 -o "$BIN.$$" "$HERE/web-render.swift" && mv -f "$BIN.$$" "$BIN"
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/web-render.XXXXXX")"
PIDS=()
cleanup() {
  local p
  for p in "${PIDS[@]:-}"; do
    [ -n "$p" ] || continue
    pkill -TERM -P "$p" 2>/dev/null || true   # uvicorn under `uv run`
    kill -TERM "$p" 2>/dev/null || true
  done
  for p in "${PIDS[@]:-}"; do  # not our children (started in $(...)): no `wait`; up to 5 s each, then SIGKILL
    [ -n "$p" ] || continue
    for _ in $(seq 1 50); do kill -0 "$p" 2>/dev/null || break; sleep 0.1; done
    kill -KILL "$p" 2>/dev/null || true
  done
  rm -rf "$TMP"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

free_port() { python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }

# start_api <state>: starts it in the background; prints "<state> <base url> <pid>" (run in $(...): the caller records
# the pid for the trap and waits for /health).
start_api() {
  local state="$1" port dir
  port="$(free_port)"; dir="$TMP/api-$state"; mkdir -p "$dir"
  local envs=(LA_CARTE_DATABASE_URL="sqlite:///$dir/web.db")
  [ "$state" = set ] && envs+=(LA_CARTE_SUPPORT_EMAIL=help@example.com
    LA_CARTE_APP_STORE_URL=https://apps.apple.com/app/id0 LA_CARTE_OPERATOR_NAME=Example)
  # shellcheck disable=SC2046
  (cd "$dir" && exec env $(env | sed -n 's/^\(LA_CARTE_[A-Za-z0-9_]*\)=.*/-u \1/p') "${envs[@]}" \
    uv run --project "$ROOT/api" uvicorn la_carte_api.app:create_app --factory --host 127.0.0.1 --port "$port" \
    >"$dir/api.log" 2>&1) &
  echo "$state http://127.0.0.1:$port $!"
}

HEAD="-"
if git -C "$ROOT" rev-parse --short HEAD >/dev/null 2>&1; then
  HEAD="$(git -C "$ROOT" rev-parse --short HEAD)"
  [ -z "$(git -C "$ROOT" status --porcelain -- api 2>/dev/null)" ] || HEAD="$HEAD-dirty"
fi

JOBFILE="$TMP/jobs.tsv"
: >"$JOBFILE"
add_jobs() {  # add_jobs <url> <slug> <state|""> <source>
  local url="$1" slug="$2" state="$3" src="$4" w s r o name reduces=0 opens=0
  [ "$REDUCE" = 1 ] && reduces="0 1"
  [ "$OPEN" = 1 ] && opens="0 1"
  for w in ${WIDTHS//,/ }; do
    for s in ${SCHEMES//,/ }; do
      for r in $reduces; do
        for o in $opens; do
          name="$slug-$w-$s${state:+-$state}"
          [ "$r" = 0 ] || name="$name-reduce"
          [ "$o" = 0 ] || name="$name-open"
          printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$url" "$w" "$s" "$r" "$VIEWPORT" "$OUT/$name.png" \
            "$ROOT" "$HEAD" "${state:-file}" "$src" "$o" >>"$JOBFILE"
        done
      done
    done
  done
}
add_pages() {  # add_pages <base> <state> <source>
  local page slug
  for page in /:landing /privacy:privacy /support:support /connect:connect; do
    slug="${page#*:}"
    [ -z "$ONLY" ] || case ",$ONLY," in *",$slug,"*) ;; *) continue ;; esac
    add_jobs "$1${page%%:*}" "$slug" "$2" "$3"
  done
}

if [ "${#FILES[@]}" -gt 0 ]; then
  for f in "${FILES[@]}"; do
    [ -f "$f" ] || { echo "web-render: no such file $f" >&2; exit 64; }
    f="$(cd "$(dirname "$f")" && pwd)/$(basename "$f")"
    stem="$(basename "$f")"; stem="${stem%.*}"
    add_jobs "$f" "$stem" "" file
  done
  echo "web-render: ${#FILES[@]} file(s) -> $OUT"
elif [ -n "$URL" ]; then
  add_pages "$URL" "${STATES:-url}" "$URL"
  echo "web-render: $URL -> $OUT"
else
  echo "web-render: root $ROOT @ $HEAD -> $OUT"
  APIS=()
  STATES="${STATES:-unset,set}"
  for st in ${STATES//,/ }; do APIS+=("$(start_api "$st")"); done   # both start at once
  for a in "${APIS[@]}"; do
    read -r st base pid <<<"$a"
    PIDS+=("$pid")   # start_api ran in a subshell: record its pid here for the trap
    ok=0
    for _ in $(seq 1 150); do  # up to 30 s (a cold `uv run` syncs the venv first)
      curl -sf "$base/health" >/dev/null 2>&1 && { ok=1; break; }
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.2
    done
    if [ "$ok" != 1 ]; then
      echo "web-render: the API ($st) did not start; its log:" >&2
      tail -20 "$TMP/api-$st/api.log" >&2 || true
      exit 2
    fi
    echo "web-render: API ($st) on $base"
    add_pages "$base" "$st" "api"
  done
fi

[ -s "$JOBFILE" ] || { echo "web-render: nothing to render (check --only / --width)" >&2; exit 64; }
status=0
"$BIN" "$JOBFILE" --jobs "$JOBS" --timeout "${WEB_RENDER_TIMEOUT:-10}" || status=$?
exit "$status"
