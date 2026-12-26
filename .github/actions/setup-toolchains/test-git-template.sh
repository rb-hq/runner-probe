#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
hook="$(dirname "$0")/git-template.sh"
export HOME="$tmp/home" RUNNER_TOOL_CACHE="$tmp/tools" GITHUB_WORKSPACE="$tmp/source"
export GITHUB_REPOSITORY_ID=42 GITHUB_REPOSITORY=owner/repo GITHUB_SERVER_URL=https://github.com
export GITHUB_JOB=agent GITHUB_EVENT_NAME=pull_request_target GITHUB_REF=refs/heads/main GITHUB_EVENT_PATH="$tmp/event"
export GITHUB_WORKFLOW_REF="$GITHUB_REPOSITORY/.github/workflows/agent.yml@$GITHUB_REF"
mkdir "$HOME" "$tmp/dest"
git init -q --template= "$GITHUB_WORKSPACE"
source_git() { git -C "$GITHUB_WORKSPACE" "$@"; }
commit() { source_git -c user.name=Test -c user.email=test@example.org commit -qm "$1" --allow-empty; }
commit base
GITHUB_SHA=$(source_git rev-parse HEAD)
export GITHUB_SHA
commit private
head=$(source_git rev-parse HEAD)
source_git config http.extraHeader private
mkdir "$GITHUB_WORKSPACE/.git/hooks"
touch "$GITHUB_WORKSPACE/.git/hooks/post-checkout"

template="$RUNNER_TOOL_CACHE/git-templates/42"
echo '{"pull_request":{"head":{"repo":{"id":43}}}}' > "$GITHUB_EVENT_PATH"
bash "$hook"
echo '{"pull_request":{"head":{"repo":{"id":42}}}}' > "$GITHUB_EVENT_PATH"
GITHUB_REF=refs/heads/feature bash "$hook"
touch "$GITHUB_WORKSPACE/.git/shallow"
bash "$hook"
rm "$GITHUB_WORKSPACE/.git/shallow"
[[ ! -e $template ]]

bash "$hook" & a=$!
bash "$hook" & b=$!
wait "$a"
wait "$b"
[[ -f "$template/HEAD" && ! -e "$template/42" ]]

export GITHUB_WORKSPACE="$tmp/dest"
GITHUB_JOB=build bash "$hook" restore
GITHUB_REPOSITORY_ID=43 GITHUB_EVENT_NAME=push bash "$hook" restore
echo '{}' > "$GITHUB_EVENT_PATH"
bash "$hook" restore
echo '{"pull_request":{"head":{"repo":{"id":42}}}}' > "$GITHUB_EVENT_PATH"
touch "$tmp/dest/existing"
bash "$hook" restore
rm "$tmp/dest/existing"
[[ ! -e "$tmp/dest/.git" ]]

bash "$hook" restore
[[ $(git -C "$tmp/dest" rev-parse HEAD) == "$GITHUB_SHA" ]]
[[ $(git -C "$tmp/dest" remote get-url origin) == https://github.com/owner/repo ]]
[[ ! -e "$tmp/dest/.git/hooks/post-checkout" ]]
if git -C "$tmp/dest" config --get http.extraHeader || git -C "$tmp/dest" cat-file -e "$head"; then exit 1; fi

# An unreadable seed leaves an empty directory for a normal checkout.
rm -rf "$tmp/dest/.git" "$template/objects"
message=$(bash -e "$hook" restore)
[[ $message == *"Skipping Git template"* ]]
[[ -z $(ls -A "$tmp/dest") ]]
