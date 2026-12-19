#!/usr/bin/env bash
# Hermetic tests for fix-worktree.sh.
#
# Builds a bare origin and a clone of it, opens the fix worktree the way an
# upgrade run does, and checks each refusal: no origin, a branch that already
# exists, a path held by something else, and on close, uncommitted or unpushed
# work.

set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/fix-worktree.sh"
ROOT=$(mktemp -d)
trap 'chmod -R u+w "$ROOT" 2>/dev/null; rm -rf "$ROOT"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1 HOME="$ROOT/home"
mkdir -p "$HOME"

pass=0; fail=0
check() {  # $1 label  $2 actual  $3 expected
  if [ "$2" = "$3" ]; then echo "  ok: $1"; pass=$((pass + 1))
  else printf '  FAIL: %s\n    got:  %s\n    want: %s\n' "$1" "$2" "$3"; fail=$((fail + 1)); fi
}
has() {  # $1 label  $2 haystack  $3 needle line
  if printf '%s\n' "$2" | grep -qxF -- "$3"; then echo "  ok: $1"; pass=$((pass + 1))
  else printf '  FAIL: %s\n    missing: %s\n    in:\n%s\n' "$1" "$3" "$2"; fail=$((fail + 1)); fi
}
mkclone() {  # $1 name -> prints the clone's top
  git init -q --bare -b main "$ROOT/$1.git"
  git clone -q "$ROOT/$1.git" "$ROOT/$1" 2>/dev/null
  printf 'a\n' > "$ROOT/$1/a.txt"
  git -C "$ROOT/$1" add -A; git -C "$ROOT/$1" commit -qm init
  git -C "$ROOT/$1" push -q origin main 2>/dev/null
  git -C "$ROOT/$1" remote set-head origin main >/dev/null
  git -C "$ROOT/$1" rev-parse --show-toplevel
}

A=$(mkclone a)
WT="$A/.claude/worktrees/shipshape-cc-1.2.3"

# Opening: a branch off origin's default, in a path the checkout doesn't list.
out=$(bash "$SCRIPT" open "$A" 1.2.3)
check "open exits 0" "$?" "0"
has "the worktree is under .claude/worktrees" "$out" "WORKTREE=$WT"
has "the branch is named for the upgrade"     "$out" "BRANCH=shipshape/cc-1.2.3"
has "the base is origin's default branch"     "$out" "BASE=origin/main"
has "a new worktree says so"                  "$out" "STATE=created"
check "it starts at origin's tip" "$(git -C "$WT" rev-parse HEAD)" "$(git -C "$A" rev-parse origin/main)"
check "the shared checkout doesn't list it" "$(git -C "$A" status --porcelain)" ""
check "the branch has no upstream yet" \
  "$(git -C "$WT" rev-parse -q --verify '@{u}' >/dev/null 2>&1 || echo none)" "none"

# A second fix in the same run shares the worktree and its branch.
out=$(bash "$SCRIPT" open "$A" 1.2.3)
check "a second open exits 0" "$?" "0"
has "a second open reuses it" "$out" "STATE=reused"
has "and keeps its base"      "$out" "BASE=origin/main"
has "and its path"            "$out" "WORKTREE=$WT"

# Closing refuses while the fix isn't safely on origin.
printf 'fix\n' >> "$WT/a.txt"
bash "$SCRIPT" close "$WT" >/dev/null 2>&1
check "close refuses uncommitted changes" "$?" "3"
git -C "$WT" commit -qam fix
bash "$SCRIPT" close "$WT" >/dev/null 2>&1
check "close refuses a branch never pushed" "$?" "3"
git -C "$WT" push -q -u origin shipshape/cc-1.2.3 2>/dev/null
printf 'more\n' >> "$WT/a.txt"; git -C "$WT" commit -qam more
bash "$SCRIPT" close "$WT" >/dev/null 2>&1
check "close refuses commits origin lacks" "$?" "3"
git -C "$WT" push -q 2>/dev/null
out=$(bash "$SCRIPT" close "$WT")
check "close exits 0 once pushed" "$?" "0"
has "close names what it removed" "$out" "REMOVED=$WT"
has "close names the branch"      "$out" "BRANCH=shipshape/cc-1.2.3"
check "the worktree is gone" "$([ -e "$WT" ] && echo present || echo gone)" "gone"
check "the branch survives it" "$(git -C "$A" show-ref -q --verify refs/heads/shipshape/cc-1.2.3 && echo kept)" "kept"

# Close touches only a worktree this script made.
bash "$SCRIPT" close "$A" >/dev/null 2>&1
check "close refuses the main checkout" "$?" "3"
git -C "$A" worktree add -q "$ROOT/other" -b other 2>/dev/null
bash "$SCRIPT" close "$ROOT/other" >/dev/null 2>&1
check "close refuses someone else's worktree" "$?" "3"

# Opening refuses where the branch already exists.
bash "$SCRIPT" open "$A" 1.2.3 >/dev/null 2>&1
check "open refuses a local branch that exists" "$?" "3"
git -C "$A" push -q origin "main:refs/heads/shipshape/cc-2.0.0" 2>/dev/null
bash "$SCRIPT" open "$A" 2.0.0 >/dev/null 2>&1
check "open refuses a branch already on origin" "$?" "3"

# Opening refuses a path something else holds.
mkdir -p "$A/.claude/worktrees/shipshape-cc-3.0.0"
bash "$SCRIPT" open "$A" 3.0.0 >/dev/null 2>&1
check "open refuses an occupied path" "$?" "3"

# Without origin/HEAD, the default branch comes from origin itself.
git -C "$A" symbolic-ref --delete refs/remotes/origin/HEAD
out=$(bash "$SCRIPT" open "$A" 4.0.0)
check "open reads the default branch from origin" "$?" "0"
has "and bases on it" "$out" "BASE=origin/main"

# No origin, no change request.
mkdir -p "$ROOT/local"; git -C "$ROOT/local" init -q
git -C "$ROOT/local" commit -q --allow-empty -m init
bash "$SCRIPT" open "$ROOT/local" 1.0.0 >/dev/null 2>&1
check "open refuses a repo with no origin" "$?" "3"

# An origin that can't be reached is a worktree that can't be made.
B=$(mkclone b)
git -C "$B" remote set-url origin "$ROOT/missing.git"
bash "$SCRIPT" open "$B" 1.0.0 >/dev/null 2>&1
check "an unreachable origin exits 4" "$?" "4"

# A .git the shell can't write, as under the Bash sandbox.
C=$(mkclone c)
chmod -R a-w "$C/.git"
if [ -w "$C/.git" ]; then
  echo "  skip: this platform ignores the read-only bit"
else
  bash "$SCRIPT" open "$C" 1.0.0 >/dev/null 2>&1
  check "an unwritable .git exits 4" "$?" "4"
  check "and leaves no worktree behind" \
    "$([ -e "$C/.claude/worktrees/shipshape-cc-1.0.0/.git" ] && echo present || echo none)" "none"
fi
chmod -R u+w "$C/.git"

# Usage.
bash "$SCRIPT" open "$ROOT/nowhere" 1.0.0 >/dev/null 2>&1
check "a dir that isn't a repo exits 1" "$?" "1"
bash "$SCRIPT" open "$A" '../x' >/dev/null 2>&1
check "a version with a slash is a usage error" "$?" "2"
bash "$SCRIPT" open "$A" >/dev/null 2>&1
check "open without a version is a usage error" "$?" "2"
bash "$SCRIPT" frobnicate >/dev/null 2>&1
check "a bad subcommand is a usage error" "$?" "2"

echo
echo "fix-worktree: pass=$pass fail=$fail"
[ "$fail" = 0 ]
