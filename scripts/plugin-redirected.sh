#!/usr/bin/env bash
# List the installed and desired plugins that are either end of a managed
# pluginRedirects entry: the ones the reconcile leaves to the organization.
#
# A managed `pluginRedirects` entry (Claude Code 2.1.352 and later) moves users
# from `<plugin>@<old>` to `<plugin>@<new>`. Claude Code makes the move itself at
# the next session start, rewriting the user's enabledPlugins key and the
# install manifest to the new id, and until then the list shows the old id
# disabled. Diffed by exact key, any moment the two disagree reads as drift: a
# settings file put back to the old key (a dotfile restore, a second machine)
# makes the old id a missing install and the vetted new copy an extra, and
# `claude plugin uninstall` then removes the copy the organization chose, for
# good. So neither end enters the diff, and each one's row says who moved it.
#
# Every managed source Claude Code reads is read, and an entry is listed
# whether or not Claude Code would honor it yet (a target that isn't
# registered, a chain): setting a plugin aside is the safe side of doubt.
#
#   <key>|installed|<scope>|<enabled|disabled>|<from>|<to>
#   <key>|desired|-|<true|false>|<from>|<to>
#
# Usage:  plugin-redirected.sh
# Exit:   0 = classified (with or without rows)
#         1 = jq missing, or an input unreadable: nothing classified. A managed
#             source that is there but can't be read may hold the redirect that
#             keeps a plugin from being uninstalled, so it stops the reconcile
#             rather than reading as empty; so does an unreadable list or
#             settings file, which would hide rows.
#
# Env:    CLAUDE_CONFIG_DIR               ~/.claude, for remote-settings.json
#         CLAUDE_SETTINGS_FILE            override <config>/settings.json (tests)
#         CLAUDE_CLI                      override the `claude` binary (tests)
#         SHIPSHAPE_MANAGED_SETTINGS_DIR  override the OS managed-settings dir (tests)
#         SHIPSHAPE_MANAGED_PREFS_DIR     override /Library/Managed Preferences (tests)

# covers: RECON-23
set -euo pipefail
. "${BASH_SOURCE[0]%/*}/platform.sh"

config="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
settings="${CLAUDE_SETTINGS_FILE:-$config/settings.json}"
claude="${CLAUDE_CLI:-claude}"
managed_dir="$(managed_settings_dir)"
prefs_dir="${SHIPSHAPE_MANAGED_PREFS_DIR:-}"
case "${OSTYPE:-}" in darwin*) prefs_dir="${prefs_dir:-/Library/Managed Preferences}" ;; esac

die() { echo "plugin-redirected: $*" >&2; exit 1; }

command -v jq >/dev/null 2>&1 || die "jq not on PATH; cannot classify plugins"

# One managed document's redirects, as [from, to] pairs. A document with no
# pluginRedirects has none; one that doesn't parse, or whose pluginRedirects
# isn't an object, can't be told apart from one that redirects.
redirects_of() { # <label> <json text>
  printf '%s' "$2" | jq -ce '
    if type != "object" then error("not an object")
    else (.pluginRedirects // {}) | if type == "object" then . else error("pluginRedirects is not an object") end
    end
    | [to_entries[] | select(.value | type == "string") | [.key, .value]]' 2>/dev/null \
    || die "managed settings at $1 do not parse"
}

# The redirects of every managed source, kept as pairs rather than merged by
# key. Claude Code takes them from one source by rank, unless the top source
# merges; every pair of every source is a superset of whichever applies, which
# is the safe side here.
all='[]'
add() { all=$(jq -cn --argjson a "$all" --argjson b "$1" '$a + $b'); }

sources=("$config/remote-settings.json" "$managed_dir/managed-settings.json")
for f in "$managed_dir"/managed-settings.d/*.json; do [ -e "$f" ] && sources+=("$f"); done
for f in "${sources[@]}"; do
  [ -e "$f" ] || continue
  [ -r "$f" ] || die "managed settings at $f cannot be read"
  r=$(redirects_of "$f" "$(cat "$f")") || exit 1
  add "$r"
done

# A macOS configuration profile (MDM), device-level then per-user, read as JSON
# through plutil.
if [ -n "$prefs_dir" ]; then
  for f in "$prefs_dir/com.anthropic.claudecode.plist" "$prefs_dir/${USER:-$(id -un)}/com.anthropic.claudecode.plist"; do
    [ -e "$f" ] || continue
    doc=$(plutil -convert json -o - "$f" 2>/dev/null) \
      || die "configuration profile at $f cannot be read"
    r=$(redirects_of "$f" "$doc") || exit 1
    add "$r"
  done
fi

[ "$all" = '[]' ] && exit 0

list=$("$claude" plugin list --json) || die "\`claude plugin list --json\` failed"
printf '%s' "$list" | jq -e 'type == "array"' >/dev/null 2>&1 \
  || die "\`claude plugin list --json\` did not print a JSON array"

desired='{}'
if [ -f "$settings" ]; then
  desired=$(jq -ce '.enabledPlugins // {}' "$settings" 2>/dev/null) \
    || die "settings file at $settings does not parse"
fi

# Claude Code matches plugin ids without regard to letter case.
printf '%s' "$list" | jq -r --argjson pairs "$all" --argjson desired "$desired" '
  def ends($k): ($k | ascii_downcase) as $k
    | $pairs | unique[] | select(map(ascii_downcase) | index($k));
  (.[] | . as $p | ends($p.id)
       | "\($p.id)|installed|\($p.scope)|\(if $p.enabled then "enabled" else "disabled" end)|\(.[0])|\(.[1])"),
  ($desired | to_entries[] | . as $d | ends($d.key)
       | "\($d.key)|desired|-|\($d.value)|\(.[0])|\(.[1])")'
