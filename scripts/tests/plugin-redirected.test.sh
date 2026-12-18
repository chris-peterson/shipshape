#!/usr/bin/env bash
# Hermetic tests for plugin-redirected.sh.
#
# Stubs `claude plugin list --json` with a fixture (CLAUDE_CLI), and builds a
# throwaway settings file (CLAUDE_SETTINGS_FILE), server-managed cache
# (CLAUDE_CONFIG_DIR), and OS managed-settings directory
# (SHIPSHAPE_MANAGED_SETTINGS_DIR). The plugin list rows copy what Claude Code
# 2.1.352 printed with a managed redirect from foo@mkt-a to foo@mkt-b in force,
# probed in a Linux container whose /etc/claude-code held the redirect:
#
#   window   the redirect is in force but no session has started since: the
#            user's settings still enable foo@mkt-a, and the list shows
#            foo@mkt-a disabled.
#   moved    a session start fetched foo@mkt-b and rewrote both the settings
#            key and the install manifest to it.
#   restored the settings key was put back to foo@mkt-a afterwards (a dotfile
#            restore): the list shows foo@mkt-b, enabled, and the desired set
#            names foo@mkt-a, so a plain diff reads one as missing and the
#            other as extra.

set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/plugin-redirected.sh"

pass=0; fail=0
ok()   { echo "  ok: $1"; pass=$((pass + 1)); }
bad()  { echo "  FAIL: $1"; fail=$((fail + 1)); }
eq()   { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (got '$1', want '$2')"; fi; }
has()  { case "$OUT" in *"$1"*) ok "$2" ;; *) bad "$2 (missing '$1')" ;; esac; }
hasnt(){ case "$OUT" in *"$1"*) bad "$2 (found '$1')" ;; *) ok "$2" ;; esac; }

ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT

export CLAUDE_CONFIG_DIR="$ROOT/config"
export CLAUDE_SETTINGS_FILE="$CLAUDE_CONFIG_DIR/settings.json"
export CLAUDE_CLI="$ROOT/claude"
export SHIPSHAPE_MANAGED_SETTINGS_DIR="$ROOT/managed"
export SHIPSHAPE_MANAGED_PREFS_DIR="$ROOT/prefs"
MANAGED="$SHIPSHAPE_MANAGED_SETTINGS_DIR/managed-settings.json"
mkdir -p "$CLAUDE_CONFIG_DIR" "$SHIPSHAPE_MANAGED_SETTINGS_DIR"

cat > "$CLAUDE_CLI" <<SH
#!/usr/bin/env bash
[ "\$*" = "plugin list --json" ] || { echo "unexpected args: \$*" >&2; exit 64; }
cat "$ROOT/list.json"
SH
chmod +x "$CLAUDE_CLI"

REDIRECT='{ "pluginRedirects": { "foo@mkt-a": "foo@mkt-b" } }'

echo "== restored: the old key desired, the new key installed"
echo "$REDIRECT" > "$MANAGED"
cat > "$ROOT/list.json" <<'JSON'
[
  { "id": "foo@mkt-b",   "scope": "user", "enabled": true },
  { "id": "alpha@mkt-a", "scope": "user", "enabled": true }
]
JSON
echo '{ "enabledPlugins": { "foo@mkt-a": true, "alpha@mkt-a": true } }' > "$CLAUDE_SETTINGS_FILE"
OUT=$(bash "$SCRIPT"); rc=$?
eq "$rc" 0 "exits 0 when it can classify"
has   "foo@mkt-b|installed|user|enabled|foo@mkt-a|foo@mkt-b" "the redirect's target is listed, never an extra to uninstall"
has   "foo@mkt-a|desired|-|true|foo@mkt-a|foo@mkt-b"         "the redirect's source is listed, never a missing install"
hasnt "alpha@mkt-a"                                          "another plugin from the source marketplace is not listed"

echo "== window: the redirect is in force, no session has moved it yet"
echo '[{ "id": "foo@mkt-a", "scope": "user", "enabled": false }]' > "$ROOT/list.json"
echo '{ "enabledPlugins": { "foo@mkt-a": true } }' > "$CLAUDE_SETTINGS_FILE"
OUT=$(bash "$SCRIPT"); rc=$?
eq "$rc" 0 "exits 0"
has "foo@mkt-a|installed|user|disabled|foo@mkt-a|foo@mkt-b" "the source's install is listed"
has "foo@mkt-a|desired|-|true|foo@mkt-a|foo@mkt-b"          "the source's enable is listed"

echo "== moved: Claude Code rewrote the key and the manifest"
echo '[{ "id": "foo@mkt-b", "scope": "user", "enabled": true }]' > "$ROOT/list.json"
echo '{ "enabledPlugins": { "foo@mkt-b": true } }' > "$CLAUDE_SETTINGS_FILE"
OUT=$(bash "$SCRIPT"); rc=$?
eq "$rc" 0 "exits 0"
has "foo@mkt-b|installed|user|enabled|foo@mkt-a|foo@mkt-b" "the moved install is listed, so its row can say who moved it"
has "foo@mkt-b|desired|-|true|foo@mkt-a|foo@mkt-b"         "its enable is listed"

echo "== ids compare without regard to letter case"
echo '{ "pluginRedirects": { "Foo@Mkt-A": "Foo@Mkt-B" } }' > "$MANAGED"
OUT=$(bash "$SCRIPT"); rc=$?
has "foo@mkt-b|installed|user|enabled|Foo@Mkt-A|Foo@Mkt-B" "a redirect written in another case still matches"

echo "== every managed source is read"
rm "$MANAGED"
OUT=$(bash "$SCRIPT"); rc=$?
eq "$rc" 0 "no managed source exits 0"
eq "$OUT" "" "  and lists nothing"

mkdir -p "$SHIPSHAPE_MANAGED_SETTINGS_DIR/managed-settings.d"
echo "$REDIRECT" > "$SHIPSHAPE_MANAGED_SETTINGS_DIR/managed-settings.d/10-plugins.json"
OUT=$(bash "$SCRIPT"); rc=$?
has "foo@mkt-b|installed|user|enabled|foo@mkt-a|foo@mkt-b" "a managed-settings.d drop-in's redirect is read"
rm "$SHIPSHAPE_MANAGED_SETTINGS_DIR/managed-settings.d/10-plugins.json"

echo "$REDIRECT" > "$CLAUDE_CONFIG_DIR/remote-settings.json"
OUT=$(bash "$SCRIPT"); rc=$?
has "foo@mkt-b|installed|user|enabled|foo@mkt-a|foo@mkt-b" "the server-managed cache's redirect is read"
rm "$CLAUDE_CONFIG_DIR/remote-settings.json"

echo '{ "pluginRedirects": { "foo@mkt-a": "foo@mkt-c" } }' > "$CLAUDE_CONFIG_DIR/remote-settings.json"
echo "$REDIRECT" > "$SHIPSHAPE_MANAGED_SETTINGS_DIR/managed-settings.d/10-plugins.json"
echo '[{ "id": "foo@mkt-c", "scope": "user", "enabled": true }, { "id": "foo@mkt-b", "scope": "user", "enabled": false }]' > "$ROOT/list.json"
OUT=$(bash "$SCRIPT"); rc=$?
has "foo@mkt-c|installed|user|enabled|foo@mkt-a|foo@mkt-c"  "two sources redirecting one id: the first source's target is listed"
has "foo@mkt-b|installed|user|disabled|foo@mkt-a|foo@mkt-b" "  and so is the second's"
rm "$CLAUDE_CONFIG_DIR/remote-settings.json" "$SHIPSHAPE_MANAGED_SETTINGS_DIR/managed-settings.d/10-plugins.json"
echo '[{ "id": "foo@mkt-b", "scope": "user", "enabled": true }]' > "$ROOT/list.json"

echo '{ "pluginRedirects": { "foo@mkt-a": "foo@mkt-b" }, "enabledPlugins": { "foo@mkt-b": true } }' > "$CLAUDE_SETTINGS_FILE"
OUT=$(bash "$SCRIPT"); rc=$?
eq "$OUT" "" "a redirect in the user's own settings is not honored, so it is not listed"
echo '{ "enabledPlugins": { "foo@mkt-b": true } }' > "$CLAUDE_SETTINGS_FILE"

if command -v plutil >/dev/null 2>&1; then
  mkdir -p "$SHIPSHAPE_MANAGED_PREFS_DIR"
  cat > "$ROOT/prefs.xml" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>pluginRedirects</key><dict><key>foo@mkt-a</key><string>foo@mkt-b</string></dict>
</dict></plist>
PLIST
  plutil -convert binary1 -o "$SHIPSHAPE_MANAGED_PREFS_DIR/com.anthropic.claudecode.plist" "$ROOT/prefs.xml"
  OUT=$(bash "$SCRIPT"); rc=$?
  has "foo@mkt-b|installed|user|enabled|foo@mkt-a|foo@mkt-b" "a configuration profile's redirect is read"
  echo 'not a plist' > "$SHIPSHAPE_MANAGED_PREFS_DIR/com.anthropic.claudecode.plist"
  OUT=$(bash "$SCRIPT" 2>&1); rc=$?
  eq "$rc" 1 "an unreadable configuration profile exits 1"
  rm -r "$SHIPSHAPE_MANAGED_PREFS_DIR"
else
  echo "  skip: no plutil, so the configuration profile cases don't run here"
fi

echo "== unreadable inputs are not empty ones"
echo 'not json' > "$MANAGED"
OUT=$(bash "$SCRIPT" 2>&1); rc=$?
eq "$rc" 1 "an unparseable managed-settings.json exits 1"
has "managed-settings.json" "  and names the file"
hasnt "|installed|" "  and lists nothing"

echo '{ "pluginRedirects": ["foo@mkt-a"] }' > "$MANAGED"
OUT=$(bash "$SCRIPT" 2>&1); rc=$?
eq "$rc" 1 "a pluginRedirects that is not an object exits 1"
echo "$REDIRECT" > "$MANAGED"

echo 'not json' > "$CLAUDE_SETTINGS_FILE"
OUT=$(bash "$SCRIPT" 2>&1); rc=$?
eq "$rc" 1 "an unparseable settings file exits 1"
echo '{ "enabledPlugins": { "foo@mkt-b": true } }' > "$CLAUDE_SETTINGS_FILE"

cp "$ROOT/list.json" "$ROOT/list.ok.json"
echo 'not json' > "$ROOT/list.json"
OUT=$(bash "$SCRIPT" 2>&1); rc=$?
eq "$rc" 1 "unparseable plugin list output exits 1"
cp "$ROOT/list.ok.json" "$ROOT/list.json"

echo "== a missing settings file is an empty desired set"
rm "$CLAUDE_SETTINGS_FILE"
OUT=$(bash "$SCRIPT"); rc=$?
eq "$rc" 0 "exits 0"
eq "$OUT" "foo@mkt-b|installed|user|enabled|foo@mkt-a|foo@mkt-b" "  and lists the install alone"

echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
