#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export RUNNER_TOOL_CACHE="$tmp/tools"
start() {
  export HOME="$tmp/runner-$1" GITHUB_REPOSITORY_ID="$2" GITHUB_EVENT_NAME="$3" GITHUB_REF="$4"
  export GITHUB_EVENT_PATH="$HOME/event.json"
  mkdir -p "$HOME"
  rm -rf "$HOME/work"
  mkdir "$HOME/work"
  printf '%s\n' "${5-}" > "$GITHUB_EVENT_PATH"
  bash -eo pipefail "$(dirname "$0")/job-started.sh"
}

pr() {
  printf '{"pull_request":{"number":%s,"head":{"repo":{"id":%s}}}}' "$1" "$2"
}

# First jobs may start concurrently on a fresh VM.
export GITHUB_REPOSITORY=owner/repo GITHUB_RUN_ID=123 GITHUB_WORKFLOW="UI checks" GITHUB_JOB=test GITHUB_HEAD_REF=feature GITHUB_REF_NAME=7/merge
start 1 42 pull_request refs/pull/7/merge "$(pr 7 42)" & a=$!
start 2 42 pull_request refs/pull/8/merge "$(pr 8 42)" & b=$!
wait "$a"
wait "$b"
IFS=$'\t' read -r started repo run wf job ref < "$tmp/runner-1/work/.pool-job"
[[ $started =~ ^[0-9]+$ && $repo == owner/repo && $run == 123 && $wf == "UI checks" && $job == test && $ref == feature ]]
for path in uv bun deno/npm; do
  touch "$tmp/runner-1/work/_cache/$path/package"
  [[ -f "$tmp/runner-2/work/_cache/$path/package" ]]
done
touch "$tmp/runner-1/work/_cache/deno/history"
[[ ! -e "$tmp/runner-2/work/_cache/deno/history" ]]

GITHUB_HEAD_REF="" GITHUB_REF_NAME=main start 1 42 push refs/heads/main
[[ $(<"$HOME/work/.pool-job") == *$'\tmain' ]]
[[ ! -e "$HOME/work/_cache/uv/package" ]]
touch "$HOME/work/_cache/uv/main"
start 2 43 pull_request refs/pull/7/merge "$(pr 7 43)"
[[ ! -e "$HOME/work/_cache/bun/package" ]]
start 2 42 pull_request refs/pull/9/merge "$(pr 9 42)"
[[ -f "$HOME/work/_cache/uv/package" && ! -e "$HOME/work/_cache/uv/main" ]]

# Forks, missing or mismatched metadata and unrelated events stay job-local.
for event in "$(pr 7 43)" "$(pr 8 42)" '{"pull_request":{"head":{"repo":null},"number":7}}' '{}' ''; do
  start 2 42 pull_request refs/pull/7/merge "$event"
  [[ ! -e "$HOME/work/_cache" ]]
done
start 2 42 pull_request_target refs/heads/main "$(pr 7 42)"
[[ ! -e "$HOME/work/_cache" ]]
start 2 42 pull_request refs/pull/../../merge "$(pr 7 42)"
[[ ! -e "$HOME/work/_cache" ]]
