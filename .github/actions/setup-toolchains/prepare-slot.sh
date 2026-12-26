#!/usr/bin/env bash
set -euo pipefail

# Do not take over an existing home. The runner install and the work tree have separate lifetimes.
home="${HOME%/*}/runner-$1"
dir="$HOME/eph-r$1"
sudo mkdir -m 700 "$home"
sudo chown "$(id -u):$(id -g)" "$home"
mkdir "$dir" "$dir/_log" "$home/.bun" "$home/.bun/bin"
install -m 755 "$(dirname "$0")/job-started.sh" "$home/.job-started.sh"
install -m 755 "$(dirname "$0")/git-template.sh" "$home/.git-template.sh"

# setup-bun looks here and may replace the binary. Never hardlink mutable files between slots.
if [[ "$(uname -s)" == Darwin ]]; then
  cp -cR "$POOL_ROOT/base/." "$dir/"
  cp -c /usr/local/bin/bun "$home/.bun/bin/bun"
else
  cp -a --reflink=auto "$POOL_ROOT/base/." "$dir/"
  cp --reflink=auto /usr/local/bin/bun "$home/.bun/bin/bun"
fi
