#!/usr/bin/env bash
# Called with "restore" before the agent, and without arguments by the runner's completion hook.
set -euo pipefail
export PATH=/usr/bin:/bin GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_NO_LAZY_FETCH=1
repo=${GITHUB_REPOSITORY_ID:-}
workspace=${GITHUB_WORKSPACE:-}
[[ $repo =~ ^[0-9]+$ && -n ${RUNNER_TOOL_CACHE:-} && -d $workspace && ${GITHUB_REF:-} == refs/heads/main ]] || exit 0
[[ ${GITHUB_SHA:-} =~ ^[0-9a-f]{40}$ ]] || exit 0
root="$RUNNER_TOOL_CACHE/git-templates"
template="$root/$repo"
if [[ ${1:-} == restore ]]; then
  # Only the review job is known to check out full history in the root workspace.
  [[ ${GITHUB_JOB:-} == agent && ${GITHUB_WORKFLOW_REF:-} == "${GITHUB_REPOSITORY:-}/.github/workflows/agent.yml@refs/heads/main" ]] || exit 0
  [[ -f "$template/HEAD" && -f "$template/refs/remotes/origin/main" && -z "$(ls -A "$workspace")" ]] || exit 0
  [[ ! -e "$template/config" && ! -e "$template/hooks" && ! -e "$template/objects/info" ]] || exit 0
else
  [[ ! -e $template && -d "$workspace/.git/objects" && ! -f "$workspace/.git/shallow" && ! -f "$workspace/.git/objects/info/alternates" ]] || exit 0
fi

# Only use events where GITHUB_SHA names main. Never publish the PR head or a synthetic merge.
case ${GITHUB_EVENT_NAME:-} in
  push|issue_comment|issues|workflow_dispatch) ;;
  pull_request_target)
    jq -e --arg id "$repo" '(.pull_request.head.repo.id | tostring) == $id' "${GITHUB_EVENT_PATH:-}" >/dev/null 2>&1 || exit 0 ;;
  *) exit 0 ;;
esac

# A cache failure must leave checkout free to fetch normally and never change the job result.
cleanup() {
  local status=$?
  if [[ -n ${tmp:-} ]]; then rm -rf "$tmp" || true; fi
  if [[ $status != 0 ]]; then echo "::warning::Skipping Git template"; fi
  exit 0
}
tmp=
trap cleanup EXIT
if [[ ${1:-} == restore ]]; then
  # Keep the template local to this init. A job-wide GIT_TEMPLATE_DIR would also seed unrelated clones.
  tmp=$(mktemp -d "$workspace/.seed.XXXXXXXX")
  git init -q --template="$template" "$tmp"
  git -C "$tmp" rev-parse --verify --quiet 'HEAD^{commit}' >/dev/null
  git -C "$tmp" fsck --connectivity-only --no-dangling
  git -C "$tmp" remote add origin "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY"
  mv "$tmp/.git" "$workspace/.git"
  echo "Seeded checkout from cached main history"
else
  mkdir -p "$root"
  tmp=$(mktemp -d "$root/.seed.XXXXXXXX")
  # Read only objects through a clean Git directory, ignoring the checkout's config, hooks and replace refs.
  git init -q --bare --template= "$tmp/view"
  mkdir -p "$tmp/$repo/objects/pack" "$tmp/$repo/refs/remotes/origin"
  GIT_OBJECT_DIRECTORY="$workspace/.git/objects" git -C "$tmp/view" pack-objects --threads=1 --revs "$tmp/$repo/objects/pack/pack" <<<"$GITHUB_SHA" >/dev/null
  # checkout needs a detached HEAD for reset. Fetch negotiates from refs, so HEAD alone saves no transfer.
  echo "$GITHUB_SHA" > "$tmp/$repo/HEAD"
  echo "$GITHUB_SHA" > "$tmp/$repo/refs/remotes/origin/main"
  git --git-dir="$tmp/$repo" fsck --strict --no-dangling
  # Publish once per repository per VM. Simultaneous first jobs may finish in either order.
  if mv "$tmp/$repo" "$root/" 2>/dev/null; then echo "Cached main history for checkout"; else [[ -d $template ]]; fi
fi
