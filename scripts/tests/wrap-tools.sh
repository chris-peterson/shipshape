# Sourced by the suites that run a script with PATH set to a fixture dir, so
# only the tools a case names are reachable. A tool this machine doesn't have is
# left out, the way it would be missing from a real PATH.
#
# Each wrapper runs its tool under the PATH it was found on. The tool found can
# be a stand-in that searches PATH for the next real one, like Claude Code's rm
# guard. Under the fixture PATH, that search finds this wrapper, which runs the
# stand-in again, so the case never ends.

wrap_tools() {  # $1 dir  $2.. tool names
  local dir="$1" t p q; shift
  q=$(printf '%s' "$PATH" | sed "s/'/'\\\\''/g")
  for t; do
    p=$(type -P "$t") || continue
    printf '#!/bin/sh\nPATH='\''%s'\'' exec "%s" "$@"\n' "$q" "$p" > "$dir/$t"
    chmod +x "$dir/$t"
  done
}
