#!/bin/bash
#
# update_deps.sh -- the whole round on the Mac: update this branch, fetch the
# dependencies, commit them and push them one commit at a time.
#
#   ./update_deps.sh [fetch_deps_macos.sh options]
#   ./update_deps.sh --push-only     push commits left over from an earlier run
#     e.g. ./update_deps.sh --skip-rakpios
#          ./update_deps.sh --rakpios-image ~/Downloads/2026xxxx-rakpios-1.1.0-arm64.img.xz
#
# Stops at the first failure, so nothing half-fetched is pushed.
#
set -euo pipefail
cd "$(dirname "$0")"
BRANCH=newvmi-deps
[ "$(git rev-parse --abbrev-ref HEAD)" = "$BRANCH" ] || { echo "ERROR: not on branch $BRANCH." >&2; exit 1; }

PUSH_ONLY=0
[ "${1:-}" = --push-only ] && { PUSH_ONLY=1; shift; }

echo "== updating the branch"
# --rebase: if the branch moved on GitHub meanwhile (script changes), local deps
# commits are replayed on top; they touch only deps/, so they never conflict.
git pull --rebase origin "$BRANCH"
if [ "$PUSH_ONLY" -eq 0 ]; then
    ./fetch_deps_macos.sh --commit "$@"
fi

echo
echo "== pushing (one commit at a time: GitHub refuses a single push over 2 GB)"
git fetch -q origin "$BRANCH"
commits="$(git rev-list --reverse "origin/$BRANCH..HEAD")"
if [ -z "$commits" ]; then
    echo "nothing new to push"
    exit 0
fi
n=0; total="$(echo "$commits" | wc -l | tr -d ' ')"
for c in $commits; do
    n=$((n + 1))
    echo "[$n/$total] $(git log -1 --format='%h %s' "$c")"
    for try in 1 2 3; do
        git push -q origin "${c}:refs/heads/${BRANCH}" && break
        [ "$try" -eq 3 ] && { echo "ERROR: push failed three times; rerun ./update_deps.sh to continue." >&2; exit 1; }
        echo "   push failed, retrying in 30 s"; sleep 30
    done
done
echo "== done: origin/$BRANCH is $(git rev-parse --short HEAD)"
