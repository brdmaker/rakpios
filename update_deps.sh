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
# Push with whatever GitHub login this Mac has, never a password prompt: the gh CLI's
# login, else an SSH key, else git's own HTTPS credentials (macOS Keychain).
export GIT_TERMINAL_PROMPT=0
export GIT_SSH_COMMAND="ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
    PUSH_TO=(-c credential.helper= -c 'credential.helper=!gh auth git-credential' push origin)
    echo "   login: gh"
elif ssh_out="$(ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -T git@github.com 2>&1 || true)";
     # ssh -T exits 1 even after a successful login (GitHub offers no shell): read its text.
     case "$ssh_out" in *"successfully authenticated"*) true ;; *) false ;; esac; then
    PUSH_TO=(push git@github.com:brdmaker/rakpios.git)
    echo "   login: SSH key"
else
    PUSH_TO=(push origin)
    echo "   login: git credential helper"
fi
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
        git "${PUSH_TO[@]}" -q "${c}:refs/heads/${BRANCH}" && break
        [ "$try" -eq 3 ] && { echo "ERROR: push failed three times; rerun ./update_deps.sh --push-only to continue." >&2
                              echo "       No GitHub login? Run 'gh auth login' once, or add an SSH key to GitHub." >&2; exit 1; }
        echo "   push failed, retrying in 30 s"; sleep 30
    done
done
echo "== done: origin/$BRANCH is $(git rev-parse --short HEAD)"
