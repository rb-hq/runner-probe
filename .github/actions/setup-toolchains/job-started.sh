#!/usr/bin/env bash
# The slot can wait for the listener directly. Record even short jobs before any checkout or cache work.
if [[ -d "$HOME/work" && -n ${GITHUB_REPOSITORY:-} && -n ${GITHUB_RUN_ID:-} ]]; then
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$GITHUB_REPOSITORY" "$GITHUB_RUN_ID" "${GITHUB_WORKFLOW:--}" "${GITHUB_JOB:--}" "${GITHUB_HEAD_REF:-${GITHUB_REF_NAME:--}}" \
    > "$HOME/work/.pool-job" || echo "::warning::Could not record pool job"
fi

if [[ ${GITHUB_JOB:-} == agent ]]; then bash "$HOME/.git-template.sh" restore || echo "::warning::Could not seed checkout"; fi

# Scope downloads to a repository and either main or same-repository PRs. Slots still share a user
# and must trust one another. A failed or skipped hook leaves job-local defaults.
python3 -I - <<'PY' || echo "::warning::Could not prepare shared package caches"
import json
import os
import re
from pathlib import Path

env = os.environ
repo = env.get("GITHUB_REPOSITORY_ID", "")
tools = env.get("RUNNER_TOOL_CACHE")
if not tools or not re.fullmatch("[0-9]+", repo):
    raise SystemExit
event, ref = env.get("GITHUB_EVENT_NAME"), env.get("GITHUB_REF", "")
pr = re.fullmatch("refs/pull/([0-9]+)/merge", ref)
if event == "push" and ref == "refs/heads/main":
    scope = "main"
elif event == "pull_request" and pr:
    try:
        with open(env["GITHUB_EVENT_PATH"], encoding="utf-8") as payload:
            pull = json.load(payload)["pull_request"]
        if str(pull["number"]) != pr[1] or str(pull["head"]["repo"]["id"]) != repo:
            raise SystemExit
    except (KeyError, OSError, TypeError, ValueError):
        raise SystemExit
    scope = "pr"
else:
    raise SystemExit

root = Path(tools) / "packages" / repo / scope
home = Path.home()

# Deno also keeps application data and history. Share just npm downloads.
for name in ("uv", "bun", "deno/npm"):
    local = home / "work/_cache" / name
    local.parent.mkdir(parents=True, exist_ok=True)
    (root / name).mkdir(parents=True, exist_ok=True)
    if not local.exists() and not local.is_symlink():
        local.symlink_to(root / name)
PY
