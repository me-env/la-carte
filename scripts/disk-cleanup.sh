#!/usr/bin/env bash
# Ages out la-carte's regenerable disk outputs and warns when a disk runs low. Run by unstick.sh (hourly cron in the
# manager session), or by hand. "Disk cleanup" in docs/dev-velocity.md.
#
#   scripts/disk-cleanup.sh [--dry-run]
#
# Deletes only what is ours, old and regenerable (ages in days, env overrides):
# 1. Xcode DerivedData named LaCarte-* / LaCarteKit-* (machine-wide location: IDECustomDerivedDataLocation or the
#    default), when nothing in it changed for CLEAN_DD_DAYS (2), or its checkout is gone (worktree removed), or it is
#    a test-only folder (no info.plist: one per `test-without-building` run) older than 1 day. Other projects' folders
#    are never touched; Xcode's shared caches only by step 6.
# 2. In $LA_CARTE_SCRATCH (scripts/.local.env): qa-results/<checkout>/* (xcresults, split work) unchanged for
#    CLEAN_RESULTS_DAYS (7), and empty checkout folders; scratch-*/ and dd-*/ folders unchanged for CLEAN_DD_DAYS.
# 3. Git worktrees (git worktree remove, then prune) whose branch is merged into main, that are not locked, have no
#    uncommitted or untracked files, no process inside, and no git activity for CLEAN_WT_DAYS (2).
# 4. Local branches merged into main, not checked out anywhere, last commit older than CLEAN_BRANCH_DAYS (14)
#    (`git branch -d`, which also refuses a branch not merged into its upstream). Remote
#    branches are left to the manager (open PRs, running CI).
# 5. Simulator devices whose runtime is gone (`simctl delete unavailable`), except the team's own images in
#    $LA_CARTE_SIM_DEVICES, and only when every installed runtime is Ready (not mid-install or mid-update).
# 6. Xcode's shared caches in the DerivedData location (ModuleCache.noindex, SDKExplicitPrecompiledModules,
#    CompilationCache.noindex), all three at once, when together over CLEAN_XCACHE_GB (50) and no xcodebuild,
#    swift-build or swift-frontend runs (any project). Moved aside first (one rename), so a build starting meanwhile
#    gets a fresh cache. The next build of every project is cold (a few minutes).
# 7. Warns when free space on the scratch disk or the internal disk is under CLEAN_WARN_GB (30).
# "Unchanged" = no file or folder modified within 3 levels (a build or test writes there all the time).
# Prints at most 3 lines; always exits 0. One run at a time (lockf); a second one exits at once.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/_proc.sh"
DRY=""; case "${1:-}" in --dry-run) DRY=1 ;; "") ;; *) echo "usage: $0 [--dry-run]" >&2; exit 64 ;; esac
LOCKF="${LOCK_DIR:-/tmp/la-carte-locks}/disk-cleanup"; mkdir -p "$(dirname "$LOCKF")"
[ -n "${CLEAN_LOCKED:-}" ] || CLEAN_LOCKED=1 exec lockf -s -t 0 "$LOCKF" "$0" "$@" || exit 0
DD_DAYS="${CLEAN_DD_DAYS:-2}"; RES_DAYS="${CLEAN_RESULTS_DAYS:-7}"; WT_DAYS="${CLEAN_WT_DAYS:-2}"; WARN_GB="${CLEAN_WARN_GB:-30}"
XC_GB="${CLEAN_XCACHE_GB:-50}"; BR_DAYS="${CLEAN_BRANCH_DAYS:-14}"
MAIN_ROOT="$(cd "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"
for f in "$ROOT/scripts/.local.env" "$MAIN_ROOT/scripts/.local.env"; do
  if [ -z "${CI:-}" ] && [ -f "$f" ]; then source "$f"; break; fi
done
SCRATCH=""; [ -n "${LA_CARTE_SCRATCH:-}" ] && [ -d "$LA_CARTE_SCRATCH" ] && SCRATCH="$LA_CARTE_SCRATCH"
DD="$(defaults read com.apple.dt.Xcode IDECustomDerivedDataLocation 2>/dev/null || echo "$HOME/Library/Developer/Xcode/DerivedData")"

FREED=0; N=0; KEPT=""
kb() { du -sk "$1" 2>/dev/null | cut -f1; }
recent() { [ -n "$(find "$1" -maxdepth 3 -mmin -"$(( $2 * 1440 ))" -print 2>/dev/null | head -1)" ]; }  # <path> <days>
drop() {  # <path> <why>
  local k; k="$(kb "$1")"; FREED=$((FREED + ${k:-0})); N=$((N + 1))
  if [ -n "$DRY" ]; then echo "would delete ($2): $1" >&2; else rm -rf "$1"; fi
}

# 1. DerivedData
for d in "$DD"/LaCarte-* "$DD"/LaCarteKit-*; do
  [ -d "$d" ] || continue
  if [ -f "$d/info.plist" ]; then
    ws="$(plutil -extract WorkspacePath raw "$d/info.plist" 2>/dev/null)"
    if [ -n "$ws" ] && ! [ -e "$ws" ]; then drop "$d" "DerivedData, checkout gone"
    elif ! recent "$d" "$DD_DAYS"; then drop "$d" "DerivedData, idle ${DD_DAYS}d"; fi
  elif ! recent "$d" 1; then drop "$d" "test-run DerivedData"; fi
done

# 2. Scratch disk
if [ -n "$SCRATCH" ]; then
  for c in "$SCRATCH"/qa-results/*; do
    [ -e "$c" ] || continue
    if [ -d "$c" ] && [ "${c%.xcresult}" = "$c" ]; then
      for r in "$c"/*; do [ -e "$r" ] && ! recent "$r" "$RES_DAYS" && drop "$r" "results ${RES_DAYS}d"; done
      [ -n "$DRY" ] || rmdir "$c" 2>/dev/null || true
    elif ! recent "$c" "$RES_DAYS"; then drop "$c" "results ${RES_DAYS}d"; fi
  done
  for s in "$SCRATCH"/scratch-* "$SCRATCH"/dd-*; do
    [ -d "$s" ] && ! recent "$s" "$DD_DAYS" && drop "$s" "scratch ${DD_DAYS}d"
  done
fi

# 3. Worktrees of merged branches
CWDS="$(bounded 30 lsof -d cwd -Fn | sed -n 's/^n//p')"
WT=0
git -C "$MAIN_ROOT" worktree list --porcelain | awk '/^worktree /{p=substr($0,10)} /^HEAD /{h=$2} /^locked/{l=1}
  /^$/{if (p != "") print (l?"L":"-") "\t" h "\t" p; l=0; p=""} END{if (p != "") print (l?"L":"-") "\t" h "\t" p}' | while IFS=$'\t' read -r lk head path; do
  [ "$path" = "$MAIN_ROOT" ] && continue
  [ "$lk" = L ] && continue
  [ -d "$path" ] || continue
  git -C "$MAIN_ROOT" merge-base --is-ancestor "$head" main 2>/dev/null || continue
  gd="$(git -C "$path" rev-parse --absolute-git-dir 2>/dev/null)" || continue
  [ -n "$(find "$gd/logs/HEAD" "$gd/HEAD" -mmin -$((WT_DAYS * 1440)) 2>/dev/null | head -1)" ] && continue
  [ -z "$(git -C "$path" status --porcelain 2>/dev/null | head -1)" ] || continue
  printf '%s\n' "$CWDS" | grep -qF "$path" && continue
  k="$(kb "$path")"
  if [ -n "$DRY" ]; then echo "would remove worktree (merged, idle ${WT_DAYS}d): $path" >&2
  else git -C "$MAIN_ROOT" worktree remove "$path" 2>/dev/null || continue; fi
  echo "${k:-0}" >>"${TMPDIR:-/tmp}/la-carte-clean.$$"
done
[ -n "$DRY" ] || git -C "$MAIN_ROOT" worktree prune
if [ -f "${TMPDIR:-/tmp}/la-carte-clean.$$" ]; then
  WT="$(wc -l <"${TMPDIR:-/tmp}/la-carte-clean.$$" | tr -d ' ')"
  FREED=$((FREED + $(paste -sd+ "${TMPDIR:-/tmp}/la-carte-clean.$$" | bc)))
  rm -f "${TMPDIR:-/tmp}/la-carte-clean.$$"
fi

# 4. Merged local branches
BR=0; NOW="$(date +%s)"
while IFS=$'\t' read -r b t wt; do
  [ "$b" = main ] && continue
  [ -n "$wt" ] && continue
  [ $((NOW - t)) -lt $((BR_DAYS * 86400)) ] && continue
  if [ -n "$DRY" ]; then echo "would delete branch (merged, idle ${BR_DAYS}d): $b" >&2; BR=$((BR + 1))
  elif git -C "$MAIN_ROOT" branch -q -d "$b" 2>/dev/null; then BR=$((BR + 1)); fi
done < <(git -C "$MAIN_ROOT" for-each-ref --merged main --format='%(refname:short)%09%(committerdate:unix)%09%(worktreepath)' refs/heads)

# 5. Simulators whose runtime is gone
SIMS=0
if [ -z "$(bounded 30 xcrun simctl runtime list | grep -E '^iOS .* - [0-9A-F-]{36} \(' | grep -v '(Ready)')" ]; then
  for u in $(bounded 30 xcrun simctl list devices unavailable | grep -oE '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}'); do
    [ -n "${LA_CARTE_SIM_DEVICES:-}" ] && [ -e "$LA_CARTE_SIM_DEVICES/$u.sparsebundle" ] && continue
    if [ -n "$DRY" ]; then echo "would delete simulator (runtime gone): $u" >&2; SIMS=$((SIMS + 1))
    elif bounded 60 xcrun simctl delete "$u"; then SIMS=$((SIMS + 1)); fi
  done
fi

# 6. Xcode's shared caches, over the cap and idle
XC=0
for c in "$DD"/ModuleCache.noindex "$DD"/SDKExplicitPrecompiledModules "$DD"/CompilationCache.noindex; do
  [ -d "$c" ] && XC=$((XC + $(kb "$c")))
done
XC_NOTE=""
if [ $((XC / 1048576)) -ge "$XC_GB" ]; then
  if bounded 5 pgrep -x xcodebuild >/dev/null || bounded 5 pgrep -x swift-build >/dev/null \
    || bounded 5 pgrep -x swift-frontend >/dev/null; then
    XC_NOTE="; Xcode caches $((XC / 1048576)) GB kept (a build is running)"
  else
    for c in "$DD"/ModuleCache.noindex "$DD"/SDKExplicitPrecompiledModules "$DD"/CompilationCache.noindex; do
      [ -d "$c" ] || continue
      if [ -n "$DRY" ]; then drop "$c" "Xcode cache, over ${XC_GB} GB"
      elif mv "$c" "$c.trash-$$" 2>/dev/null; then drop "$c.trash-$$" "Xcode cache"; fi
    done
  fi
fi

# 7. Free space
free_gb() { df -k "$1" 2>/dev/null | awk 'NR == 2 { print int($4 / 1048576) }'; }
LOW=""
for v in ${SCRATCH:+"$SCRATCH"} "$HOME"; do
  g="$(free_gb "$v")"; [ -n "$g" ] && [ "$g" -lt "$WARN_GB" ] && LOW="$LOW, $(df -k "$v" | awk 'NR == 2 { print $NF }') ${g} GB free"
done
echo "disk-cleanup $(date +%H:%M)${DRY:+ (dry run)}: $([ -n "$DRY" ] && echo would free || echo freed) $((FREED / 1048576)) GB ($N folders, $WT worktrees, $BR branches, $SIMS simulators)$XC_NOTE"
[ -z "$LOW" ] || echo "⚠️  low disk (< $WARN_GB GB):${LOW#,}. Run scripts/disk-cleanup.sh --dry-run and see \"Disk cleanup\" in docs/dev-velocity.md"
exit 0
