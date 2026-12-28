#!/usr/bin/env bash
# Re-runs the failed/cancelled jobs of a run when GitHub cancelled at least one of them without ever giving it a
# runner ("The job was not acquired by Runner of type hosted even after multiple attempts": xcode-27 capacity,
# docs/ci-cd.md → Runner and Xcode). Real test failures are never re-run: a run is re-run only if a job has that
# annotation and no runner, and no job that had a runner failed. Called by .github/workflows/rerun-unacquired.yml.
#   ci/rerun-unacquired.sh <run-id> [--dry-run]     (needs GH_TOKEN with actions:write; GH_REPO or a checkout)
set -euo pipefail

RUN_ID="${1:?usage: ci/rerun-unacquired.sh <run-id> [--dry-run]}"
DRY_RUN="${2:-}"
MAX_ATTEMPTS="${MAX_ATTEMPTS:-3}"  # the run's attempts in total, the first one included
REPO="${GH_REPO:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"

read -r attempt branch sha < <(gh api "repos/$REPO/actions/runs/$RUN_ID" --jq '"\(.run_attempt) \(.head_branch) \(.head_sha)"')
if [ "$attempt" -ge "$MAX_ATTEMPTS" ]; then
  echo "run $RUN_ID is on attempt $attempt of $MAX_ATTEMPTS: not re-running"
  exit 0
fi
# A branch that moved on gets a newer run anyway (ci/changes.sh diffs from the last green one); tags have no branch.
# $branch is used unencoded on purpose: ref names are URL-safe enough, and a fork's branch only makes this lookup miss.
tip=$(gh api "repos/$REPO/branches/$branch" --jq .commit.sha 2>/dev/null || true)
if [ -n "$tip" ] && [ "$tip" != "$sha" ]; then
  echo "run $RUN_ID tested $sha, $branch is now at $tip: not re-running"
  exit 0
fi

all_jobs=$(gh api "repos/$REPO/actions/runs/$RUN_ID/jobs?per_page=100" --paginate \
  --jq '.jobs[] | "\(.id) \(.conclusion) \(.runner_name // "")"')
# `gh run rerun --failed` re-runs every failed job: a real failure (a job that had a runner) must stay red.
failed=$(awk '$2 == "failure" && $3 != "" {print $1}' <<<"$all_jobs")
if [ -n "$failed" ]; then
  echo "run $RUN_ID: job(s) $(echo $failed) failed on a runner, a real failure: not re-running"
  exit 0
fi
# Jobs of the latest attempt that ended without a runner.
jobs=$(awk '($2 == "cancelled" || $2 == "failure") && $3 == "" {print $1}' <<<"$all_jobs")

unacquired=0
for job in $jobs; do
  # Captured first: `gh … | grep -q` under pipefail can fail through SIGPIPE when grep exits early.
  messages=$(gh api "repos/$REPO/check-runs/$job/annotations" --jq '.[].message')
  if grep -q "not acquired by Runner of type hosted" <<<"$messages"; then
    echo "job $job: never got a runner"
    unacquired=$((unacquired + 1))
  fi
done

if [ "$unacquired" -eq 0 ]; then
  echo "run $RUN_ID: no job without a runner, nothing to re-run"
  exit 0
fi
echo "run $RUN_ID (attempt $attempt): $unacquired job(s) never got a runner, re-running its failed jobs"
if [ "$DRY_RUN" = "--dry-run" ]; then
  echo "dry run: gh run rerun $RUN_ID --failed"
else
  gh run rerun "$RUN_ID" --failed
fi
