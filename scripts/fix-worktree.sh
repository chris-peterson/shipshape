#!/usr/bin/env bash
# The worktree an upgrade's fixes land in, one per repo per upgrade.
#
# An upgrade's fix to a declared repo used to be written into that repo's
# checkout, which the user's other sessions share: the fix mixed with their
# diffs, their commits read as the run's, and one /anchor:commit away it landed
# under someone else's message. So a fix lands on its own branch in a worktree,
# where it is committed and opened as a draft change request, and the worktree
# is removed once the branch is pushed.
#
# The worktree lives at <repo>/.claude/worktrees/shipshape-cc-<version>, on
# branch shipshape/cc-<version>, off origin's default branch. Not the session
# scratchpad, which Claude Code may clear with an unpushed fix in it; not the
# plugin data dir, which isn't a trusted folder, so every git read there asks.
# Under the repo it inherits the repo's trust. The path is added to the repo's
# .git/info/exclude, so the shared checkout's `git status` doesn't list it.
#
# A second `open` for the same repo and version reuses the worktree, so several
# fixes in one run share one branch and one change request.
#
# Usage:  fix-worktree.sh open <repo> <version>
#         fix-worktree.sh close <worktree>
#
# open:   WORKTREE=<path>  BRANCH=shipshape/cc-<version>  BASE=origin/<default>
#         STATE=created | reused
# close:  REMOVED=<path>  BRANCH=<branch>
#
# Exit:   0 = ok
#         1 = git missing, or <repo> isn't a git work tree
#         2 = usage error
#         3 = refused: no origin remote, origin's default branch can't be
#             resolved, the branch already exists without this worktree, the
#             path is held by something else; on close, a path that isn't one
#             of these worktrees, uncommitted changes, or commits origin lacks
#         4 = the worktree couldn't be made: the fetch, the exclude write, or
#             `git worktree add` failed. A sandboxed shell can't write the
#             repo's .git/, so this is the sandbox's answer; git's own message
#             follows on stderr.

# covers: VERSION-45, VERSION-46, VERSION-47
set -euo pipefail
. "${BASH_SOURCE[0]%/*}/platform.sh"

die() { printf 'fix-worktree: %s\n' "$1" >&2; exit "${2:-1}"; }

type -P git >/dev/null || die "git is not on PATH"

cmd="${1:-}"
[ $# -gt 0 ] && shift

# The branch a worktree path holds, from `git worktree list --porcelain`; empty
# when the path isn't one of the repo's worktrees.
branch_at() {  # $1 repo  $2 path
  git -C "$1" worktree list --porcelain | awk -v p="$2" '
    /^worktree / { cur = substr($0, 10); next }
    /^branch / && cur == p { sub(/^branch refs\/heads\//, ""); print; exit }
  '
}

case "$cmd" in
open)
  [ $# -eq 2 ] || die "usage: fix-worktree.sh open <repo> <version>" 2
  repo="$1"; version="$2"
  case "$version" in
    ''|*[!A-Za-z0-9._-]*) die "version '$version' isn't a version" 2 ;;
  esac
  top=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) \
    || die "$repo is not a git work tree"
  git -C "$top" remote get-url origin >/dev/null 2>&1 \
    || die "$top has no origin remote, so a fix there can't become a change request" 3

  branch="shipshape/cc-$version"
  path="$top/.claude/worktrees/shipshape-cc-$version"

  held=$(branch_at "$top" "$path")
  if [ -n "$held" ]; then
    [ "$held" = "$branch" ] || die "$path already holds branch $held" 3
    base=$(git -C "$path" config --get "branch.$branch.shipshape-base" 2>/dev/null || echo -)
    printf 'WORKTREE=%s\nBRANCH=%s\nBASE=%s\nSTATE=reused\n' "$path" "$branch" "$base"
    exit 0
  fi
  [ -e "$path" ] && die "$path already exists and isn't this run's worktree" 3

  if def=$(git -C "$top" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null); then
    def=${def#origin/}
  else
    def=$(git -C "$top" ls-remote --symref origin HEAD 2>/dev/null \
      | awk '$1 == "ref:" { sub(/^refs\/heads\//, "", $2); print $2; exit }') || def=
  fi
  [ -n "$def" ] || die "origin's default branch can't be resolved in $top" 3

  git -C "$top" show-ref -q --verify "refs/heads/$branch" \
    && die "branch $branch already exists in $top" 3
  remote=$(git -C "$top" ls-remote --heads origin "refs/heads/$branch") \
    || die "origin can't be reached from $top" 4
  [ -z "$remote" ] || die "branch $branch already exists on origin for $top" 3

  git -C "$top" fetch -q origin "$def" >&2 || die "fetching origin/$def in $top failed" 4

  if ! git -C "$top" check-ignore -q "$path" 2>/dev/null; then
    exclude=$(git -C "$top" rev-parse --git-path info/exclude)
    case "$exclude" in /*|?:*) ;; *) exclude="$top/$exclude" ;; esac
    { mkdir -p "${exclude%/*}" && printf '/.claude/worktrees/\n' >> "$exclude"; } 2>/dev/null \
      || die "writing $exclude failed" 4
  fi

  mkdir -p "${path%/*}" 2>/dev/null || die "creating ${path%/*} failed" 4
  git -C "$top" worktree add -q --no-track -b "$branch" "$path" "origin/$def" >&2 \
    || die "git worktree add failed in $top" 4
  git -C "$path" config "branch.$branch.shipshape-base" "origin/$def"
  printf 'WORKTREE=%s\nBRANCH=%s\nBASE=%s\nSTATE=created\n' "$path" "$branch" "origin/$def"
  ;;

close)
  [ $# -eq 1 ] || die "usage: fix-worktree.sh close <worktree>" 2
  wt=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) \
    || die "$1 is not a git work tree" 3
  case "$wt" in
    */.claude/worktrees/shipshape-cc-*) ;;
    *) die "$wt isn't a worktree fix-worktree.sh made" 3 ;;
  esac
  top=$(git -C "$wt" worktree list --porcelain | awk '/^worktree / { print substr($0, 10); exit }')
  [ "$top" != "$wt" ] && [ -n "$top" ] || die "can't find the checkout $wt belongs to" 3
  branch=$(branch_at "$top" "$wt")
  case "$branch" in
    shipshape/cc-*) ;;
    *) die "$wt isn't on a shipshape/cc-* branch" 3 ;;
  esac
  [ -z "$(git -C "$wt" status --porcelain --untracked-files=all)" ] \
    || die "$wt has uncommitted changes; commit or discard them first" 3
  upstream=$(git -C "$wt" rev-parse -q --verify "refs/remotes/origin/$branch" 2>/dev/null) \
    || die "$branch was never pushed; keep $wt until it is" 3
  [ -z "$(git -C "$wt" rev-list "$upstream..HEAD")" ] \
    || die "$branch has commits origin lacks; push them before removing $wt" 3

  git -C "$top" worktree remove "$wt" >&2
  git -C "$top" config --unset "branch.$branch.shipshape-base" 2>/dev/null || true
  printf 'REMOVED=%s\nBRANCH=%s\n' "$wt" "$branch"
  ;;

*) die "usage: fix-worktree.sh open <repo> <version> | close <worktree>" 2 ;;
esac
