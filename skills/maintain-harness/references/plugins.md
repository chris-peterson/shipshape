
# Plugin Maintenance

Reconcile installed Claude Code plugins against the **desired set** declared in `~/.claude/settings.json` (`enabledPlugins`), then update what stays, install what's missing, uninstall what doesn't belong, and prune stale caches and data dirs.

Claude Code clears both directories on its own schedule, and what this skill changes is the timing. An uninstall deletes the plugin's data dir right away without asking, so Step 3 passes `--keep-data` to keep it for Step 5 to ask about. A superseded version cache it only marks orphaned, and a background sweep removes it around 14 days later, so pruning here reclaims two weeks of disk the user would otherwise carry. Confirmation before deletion is the point: data dirs may hold user state worth preserving.

## Source of truth

- **Desired plugins:** `~/.claude/settings.json` → `enabledPlugins` (a map of `<plugin>@<marketplace>` → bool). This is the set you've declared should be enabled; the disk state may have drifted from it.
- **Installed plugins:** `claude plugin list` output. Format: each entry has `<plugin>@<marketplace>`, `Version`, `Scope` (user/project/local), `Status` (enabled/disabled).
- **Managed plugins:** only keys whose `@<origin>` is a registered marketplace (a key of `~/.claude/plugins/known_marketplaces.json`). `<name>@synced` is a plugin turned on in claude.ai and governed there: nothing local installed it, and no local marketplace can update or reinstall it. A key from any unregistered origin, on either side, stays out of the reconcile and is reported as not managed (Step 1).
- **Redirected plugins:** a managed `pluginRedirects` entry (Claude Code 2.1.352 and later) moves users from `<plugin>@<old>` to `<plugin>@<new>`, and Claude Code makes the move itself: the first session start with the new copy fetched rewrites the `enabledPlugins` key in the user's own settings and the install manifest to the new id, and `claude plugin list` and `claude plugin update` of the new id rewrite a key put back to the old one. Until the move, the list shows the old id disabled. Either end of a redirect stays out of the install/uninstall diff and is reported as moved by the organization (Step 1), because any moment the two disagree reads as drift: with the settings naming the old id and the list the new one, the diff calls the vetted copy an extra and `claude plugin uninstall` removes it for good.

## Guardrail: a plugin shared by two marketplaces
<!-- covers: GUARD-03 -->

The same plugin can be published to more than one marketplace — a public marketplace and a separate mirror, say. When both are registered (common while migrating from one to the other), `claude plugin list` shows two rows for that plugin — `foo@marketplace-a` and `foo@marketplace-b` — but `installed_plugins.json` records the install **once**, under whichever marketplace it was installed from. The other row points at that same on-disk install.

`claude plugin uninstall foo@marketplace-a` then removes the plugin's only install record, uninstalling `foo` entirely — including the copy that was enabled and in use — and returns a success message regardless, so the command's exit can't confirm the intended "remove just this marketplace copy" effect.

**The tell:** a `<plugin>@<marketplace>` row in `claude plugin list` that has no matching key in `installed_plugins.json`, while another row for the same plugin name does. That row shares the single on-disk install — uninstalling it deletes the shared copy.

So gate every extra uninstall on the install manifest, not on `claude plugin list` plus the desired set alone (Step 3). A plugin with genuinely independent install records per marketplace — a key present in the manifest for each marketplace — is reconciled as before.

## Flow

```mermaid
%%{ init: { 'look': 'handDrawn' } }%%
flowchart TD
    Start(["/maintain-harness plugins"]) --> Lock{Re-acquire maintenance lock}
    Lock -->|held by another run| Bail([Bail: another reconcile active])
    Lock -->|acquired| List["claude plugin list"]
    List --> Read["Read enabledPlugins from settings.json"]
    Read --> Diff["Diff installed vs desired"]
    Diff --> Refresh["claude plugin marketplace update (once)"]
    Refresh --> Update["Update plugins (serialized)"]
    Update --> Reconcile{Reconcile diffs}
    Reconcile -->|extras| Uninstall["Uninstall extras (skip project-scope + shared installs)"]
    Reconcile -->|missing| Install["Install missing"]
    Uninstall --> Deps["Uninstall unused dependencies"]
    Deps --> Scan
    Install --> Scan
    Scan["Scan caches + data dirs"] --> Report["Report orphans + stale versions"]
    Report --> Confirm{Delete?}
    Confirm -->|empty caches| Auto["Delete without prompting"]
    Confirm -->|non-empty data| Ask["Ask before each non-empty data dir"]
    Auto --> Unlock["Release lock"]
    Ask --> Unlock
    Unlock --> Reload["/reload-plugins"]
    Reload --> Changed{Plugins changed?}
    Changed -->|yes| Guide["Carry out the guide plugins section"]
    Changed -->|no| Done([Done])
    Guide --> Done
```

## Output model: composition-first, scannable surfaces

The run is presented on three surfaces: an inventory summary + plan table up front, a progress surface (the native task list where the session offers it), and a scannable final report at the end. **[output-format.md](output-format.md)** is the source of truth for all three: the shared emoji vocabulary, the composition line both the summary and the report lead with, the per-surface layouts, and the terminal-is-append-only reasoning behind them. Read it before rendering; the rest of this file assumes that vocabulary.

### Voice: report outcomes, not your reasoning
<!-- covers: REPORT-06, REPORT-07 -->

The user cares about **what changed and what they must do next** — not how you figured it out. Do the reasoning silently and emit only results.

- **No per-tool-call preambles.** Don't announce each command before running it ("Now let me refresh the marketplaces…", "Lock's held and inventory's in…"). Run the tool; let its result and the tables speak. Between steps, stay silent unless you hit something the user must decide.
- **No narrated investigation.** If a check surprises you — a lease reads as in-use, a version looks off — resolve it with silent tool calls, then report the *conclusion* in one line. Never walk the user through your hypotheses, your `ps` spelunking, or your "that's almost certainly wrong… actually it's correct" reversals. That is internal dialog; it belongs in no message.
- **Trust the skill's own tooling.** The lock script and `plugin-cache-in-use.sh` return verdicts you act on, not verdicts you audit out loud (see Step 4). If the script says a dir is in use, it's in use — report it and move on.
- **Stay in scope.** Report only this run's plugin maintenance. Don't append status on unrelated parked work, other sessions' tasks, or what you were doing before the skill was invoked.
- **The final summary is an emoji-tagged status block, not prose.** Emit surface 3 as the reference defines it, ending with the steps the user takes as exact commands (`/reload-plugins`, the line saying installs are already loaded, or "nothing changed"), and nothing after them.

## Step 0: Take the maintenance lock
<!-- covers: RECON-01, RECON-02, RECON-03 -->

`claude plugin` has **no concurrency control**: install/update/uninstall all mutate the same shared state — the install manifest, the per-marketplace git clones, the per-version caches — with no locking. Two reconciles, or a reconcile overlapping another session's plugin operations, can interleave and leave that state in a mix neither intended (an uninstall in one session racing an update in another). The router took the cooperative maintenance lock before either half ran; acquire it again here, which refreshes it for this half:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/maintenance-lock.sh" acquire
```

- **Exit 0** — lock acquired (or already yours; it's re-entrant within a session). Proceed.
- **Exit 3** — another live session holds it. **Stop.** Tell the user another maintenance run is active (the script names the holding session and when it started on stderr) and that they should let it finish or, if it's a crashed run, wait for the lock to go stale. Don't reconcile past this.

Release it in Step 6, on every exit path. The lock self-clears if this run crashes (a lock older than the stale threshold is treated as abandoned and stolen by the next run), so a missed release degrades to a stale-lock steal, not a permanent block.

## Step 1: Inventory
<!-- covers: RECON-05, RECON-06, RECON-16, RECON-20, RECON-23, AUTO-06 -->

These are read-only reads of disk state — safe to run in parallel (the concurrency hazard is only among *mutating* `claude plugin` operations, handled in Step 2):

```bash
claude plugin list
```

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/jq.sh" '.enabledPlugins' ~/.claude/settings.json
```

Then set aside what isn't shipshape's to reconcile:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-unmanaged.sh"
```

It prints one row per key whose origin is not a registered marketplace, from either side: `<key>|installed|<scope>|<enabled|disabled>` or `<key>|desired|-|<true|false>`. No rows is the common case. Remove every listed key from both sets before diffing, so it is never an extra to uninstall nor a missing install, and never pass one to `claude plugin update`. Each listed install still gets its row in the final report (output-format.md). **A non-zero exit stops the half**: it means the registry, the plugin list, or the settings file couldn't be read, and reconciling without knowing which plugins are managed is the guess this step exists to prevent. Report the script's stderr line and release the lock.

Then set aside what the organization moved:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-redirected.sh"
```

It reads every managed source Claude Code takes a `pluginRedirects` entry from (the server-managed `~/.claude/remote-settings.json`, the OS `managed-settings.json` and `managed-settings.d/*.json`, and on macOS a configuration profile) and prints one row per installed or desired key that is either end of one: `<key>|installed|<scope>|<enabled|disabled>|<from>|<to>` or `<key>|desired|-|<true|false>|<from>|<to>`. No rows is the common case. Remove every listed key from both sets before diffing, so neither end is an extra to uninstall nor a missing install, whichever key the settings name at the moment you read them. Never pass a `<from>` key to `claude plugin update`: Claude Code moves it at the next session start. An installed `<to>` key is the copy the organization chose, so it goes through Step 2 like any other plugin. Each listed key gets its row in the final report (output-format.md), and a data dir named for a `<from>` key is where Claude Code left the plugin's data when it moved it (Step 5). **A non-zero exit stops the half**, for the same reason as above: a managed source that is there but can't be read may hold the redirect that keeps the vetted copy installed. Report the script's stderr line and release the lock.

Build two sets of `<plugin>@<marketplace>` keys: **installed** (with scope) and **desired**. Once you've diffed them (Step 3's classification), render the **inventory summary + plan table** (surface 1 in output-format.md) — the composition line (installed / updating) the user sees before anything changes.

Installed is not the same as running. A plugin whose Claude Code version range the running Claude Code is outside stays installed but isn't loaded, and `claude plugin list` says so on its row: `not loaded: needs Claude Code <range>, this is <running>`. Note each one: its Updates row reads ⏸️ **not loaded** with the range in place of ✅ current, unless the update pass moves it to a version that fits (output-format.md).

Also read the install manifest — Step 3 gates uninstalls on it (see "a plugin shared by two marketplaces"):

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/jq.sh" '.plugins | keys' ~/.claude/plugins/installed_plugins.json
```

The manifest keys by the same `<plugin>@<marketplace>` form. A `claude plugin list` row whose key is absent here shares another marketplace's single on-disk install.

While you have the marketplace state, note **auto-update** coverage for the final report. The registered marketplaces are the keys of `~/.claude/plugins/known_marketplaces.json`; a marketplace is auto-updating when `extraKnownMarketplaces.<name>.autoUpdate` is `true` in `~/.claude/settings.json`. Read the two together, the way the hook does, so a marketplace that has no settings entry at all still gets a row:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/jq.sh" -rn --slurpfile k ~/.claude/plugins/known_marketplaces.json --slurpfile s ~/.claude/settings.json '
  (($s[0].extraKnownMarketplaces // {}) as $ex
   | $k[0] | keys[] | "\(.): \(($ex[.].autoUpdate // false))")'
```

Enumerating `extraKnownMarketplaces` alone would report the wrong set and fail on the state that matters most: a marketplace missing from it is the one the hook is about to enable, and it shows up as no row rather than `false`, while a settings file with no such key at all makes the whole expression error.

**A marketplace declared in managed settings reads `managed: see /status`, not its user flag.** Managed policy outranks `~/.claude/settings.json`, and it can leave a marketplace with no automatic updates whatever the user-level `autoUpdate` says, so `true` there is no evidence it updates. Claude Code 2.1.329's `/status` has a **Marketplace auto-update** row that names each such marketplace and why; that is where the effective state lives. The managed declarations are the `extraKnownMarketplaces` keys of the OS's `managed-settings.json` (macOS `/Library/Application Support/ClaudeCode/`, Linux `/etc/claude-code/`, Windows `C:\Program Files\ClaudeCode\`), any `managed-settings.d/*.json` beside it, and `~/.claude/remote-settings.json` (server-managed). A file that isn't there declares nothing; one that is there but can't be read is reported, not taken as empty.

shipshape's `SessionStart` hook enforces this — it enables any marketplace missing the flag, effective next launch — so the skill only **reports** status here; it doesn't write. Surface any marketplace still showing `false` so the user knows the hook will pick it up. The hook leaves alone a marketplace whose managed entry sets `autoUpdate`, `true` or `false` (AUTO-07): that row stays `managed: see /status`, and its `false` is the org's, not one the hook will fix.

## Step 2: Update plugins
<!-- covers: RECON-07, RECON-08, RECON-09, RECON-14, RECON-19, RECON-20, RECON-22, REPORT-14 -->

**Update every plugin in the installed set, enabled or not.** A disabled plugin is still installed, and one left behind comes back stale the day it's turned on. Don't sort the set by enabled state, and don't report it: the reconcile treats an installed plugin the same either way.

**Do not blanket-parallelize updates.** `claude plugin update` refreshes the plugin's marketplace by re-cloning it; run several updates for plugins from the *same* marketplace at once (the common case) and the clones collide (`destination path already exists and is not an empty directory`), so some updates fail with `Plugin not found` and are silently skipped in the parallel output. The marketplace isn't damaged — a sequential retry succeeds immediately — but the failure hides in the noise.

Instead, **refresh every marketplace once, up front** (one command, internally sequential), so the per-plugin updates that follow aren't each re-cloning:

```bash
claude plugin marketplace update
```

Then update each plugin **serialized** — one at a time, not a parallel batch:

```bash
claude plugin update <plugin>@<marketplace>
```

**A marketplace-declared command is a hard stop, not a retry.** A catalog entry may declare a `headersHelper` (a command that mints the HTTP headers for the plugin's archive fetch) or a `command` source (a command that prints the plugin directory). Claude Code runs either one only against the user's explicit acceptance, and it will not take that acceptance from inside a session: this pass has no TTY to prompt on, so the command is printed, not accepted, and the update fails with `fetches its archive through a headersHelper command that was not run` or `… has not been reviewed yet, so it was not run`. The plugin was not updated.

No flag reaches it. `-y` and `--accept-command <sha256>` both hit the same guard, which ignores either one inside a Claude Code session (`-y/--yes is ignored inside a Claude Code session`, `--accept-command is ignored inside a Claude Code session`), so passing one changes only which warning prints. Report the plugin ⌨️ **needs your terminal** and quote the one line for the user to run in their own shell, where the prompt appears and they can review the command before accepting it. Don't retry it as a transient failure: the refusal is a standing consent gap, and a retry prints the same warning.

Updates are fast and network-bound, and with the marketplaces already refreshed each one is cheap; the clone-collision cost far outweighs the parallelism. (If speed ever matters on a large set, the only safe parallelism is across *distinct* marketplaces — never two updates of the same marketplace at once.)

**A plugin's Claude Code version range can hold it back.** A plugin can state the Claude Code versions it works on (`engines["claude-code"]` in its `plugin.json`), and Claude Code 2.1.323 and later never moves a plugin outside that range: an update picks the newest version that fits. Neither case fails, so read each update's whole message rather than its exit:

```text
Skipped — <plugin> stays at <version>. Version <newer> needs Claude Code <range>, this is <running>. Run `claude update`.
<the usual update line> It's the newest that works on your version: <newer> needs Claude Code <range>, this is <running>.
```

The first left the plugin where it was: report it ⏸️ **held**, naming the version it was held from and the range. The second updated it, but not to the newest version: report it ⬆️ updated and ⏸️ held below `<newer>`. Either message can end in `A newer version of the plugin may fit.` instead of `Run \`claude update\`.`; only the `claude update` ending adds that step to the closing (output-format.md). Neither is transient, so don't retry it.

<!-- covers: RECON-21 -->
A plugin installed from a local directory prints `<plugin> is read from its folder, <path>: nothing to update.` ahead of its success line. It is ✅ current: edits in that folder load at the next session start or reload, so no update applies.

**An outcome you don't recognize is not a success.** The plugin manager's wording moves between Claude Code releases, and this file only knows the ones it names. Where an update or install prints anything besides the success line and the outcomes this file names, a warning, a refusal, a line in a shape you haven't seen, report that plugin ⚠️ with the line quoted, rather than as current, updated, or installed. A shipshape older than the Claude Code it runs on can only stay accurate by passing unrecognized output through to the user.

**Surface and retry failures — never lose one in the output.** If an update reports `Plugin not found` or another transient error, retry it once serially and reflect the real outcome in the final report. An update that stays failed is a row the user needs to see, not a silent gap.

**An update can install a plugin.** Where a new version adds a dependency, `claude plugin update` installs it and writes it into `enabledPlugins`, so it lands on disk without ever being in Step 1's sets. Once the last update finishes, re-read the manifest keys and compare them with the installed set Step 1 built:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/jq.sh" '.plugins | keys' ~/.claude/plugins/installed_plugins.json
```

Each new key gets its own row in the final report as installed by an update, and each key Step 1 listed that the manifest no longer holds gets one as removed by an update (output-format.md). Either counts as a change for the reload step. A dependency the new version no longer needs but leaves installed is Step 3's unused-dependency pass.

Then read when each plugin was last updated, for the report's **Last updated** column:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-last-updated.sh"
```

It prints `<key>|<lastUpdated>|<age>` per manifest key, the age already worked out (`just now`, `5h ago`, `3d ago`, `2w ago`, `4mo ago`, `1y ago`, or `unknown`). Copy the age onto the plugin's row as printed; don't recompute it from the timestamp. Read it after Step 3 too where Step 3 installed something, so a new install's row carries its own age. A non-zero exit means the manifest couldn't be read: the report leaves the column out and says why (output-format.md), and the run carries on, since nothing is decided from it.

Track the pass on the progress surface (section 2 in output-format.md): the `Update plugins` item opens before the first update and closes after the last. Don't emit a line per plugin; the results land in the final report (Step 3).

## Step 3: Reconcile differences
<!-- covers: RECON-10, RECON-11, RECON-11a, RECON-11b, RECON-14, RECON-17, RECON-18, RECON-20, RECON-21, GUARD-01, GUARD-02 -->

- **Extras** (installed, not desired):
  - **Shared on-disk install** (see the guardrail above — the extra's key is absent from `installed_plugins.json` while another row for the same plugin name is present) → **do not uninstall.** Removing this marketplace key deletes the plugin's only install record, taking the enabled copy with it. Surface it as a warning with the manifest-vs-list evidence and let the user resolve it deliberately (re-point `enabledPlugins`, or uninstall and reinstall from the desired marketplace). Report as "skipped (shared install)".
  - **User-scope** → `claude plugin uninstall <plugin>@<marketplace> -y --keep-data`, then confirm against the manifest: re-read `installed_plugins.json` and check the key is gone. Verify the effect rather than trusting the message. Where the uninstall stops and names a settings file that still enables the plugin, or one it couldn't read, report the extra as skipped with that file: it's enabled somewhere outside the desired set, and that file is the user's to change. Where the uninstall warns that the plugin's saved options or secrets may not have been deleted (Claude Code 2.1.346 and later), the uninstall still happened: report the row as uninstalled and carry the warning's next step into its note, since `--keep-data` keeps the data dir and nothing else, and those leftovers are the user's to clear.

    `--keep-data` is not optional. Uninstalling from a plugin's last remaining scope deletes its `${CLAUDE_PLUGIN_DATA}` directory, so without the flag Step 3 destroys accumulated user state before Step 5 gets to ask about it. Keeping the dir hands it to Step 4, which classifies it as an orphan, and to Step 5, which asks before removing anything non-empty. A data dir the user agrees to lose is one they were shown first.
  - **Project-scope** → **do not uninstall.** These are checked into a repo's `.claude/settings.json` and shared with the team, so they aren't yours to remove. Skip with a warning ("team-shared via repo settings; remove from the repo's `.claude/settings.json` instead") and report as "skipped (team-shared)". User-scope plugins are the personal ones, safe to reconcile.
- **Unused dependencies** (auto-installed for another plugin that no installed plugin needs now). Claude Code writes a dependency into `enabledPlugins` when it installs one, so the diff counts it as desired after the plugin that needed it is gone. Once the extras are uninstalled, list them:

  ```bash
  CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-orphan-deps.sh"
  ```

  It prints `<key>|<version>` per unused dependency, and nothing in the common case. Uninstall each one as a user-scope extra: `claude plugin uninstall <plugin>@<marketplace> -y --keep-data`, then confirm the key is gone from `installed_plugins.json`. **Never run `claude plugin prune` for this.** It deletes each dependency's data dir and has no flag to keep it, so Step 5 would never get to ask.

  Exit 1 means the list can't be trusted: a Claude Code without `prune`, an unreadable registry or manifest, or `prune --dry-run` output the script doesn't recognize. Report its stderr line, leave every dependency installed, and continue the run.
- **Missing** (desired, not installed):
  - On Claude Code 2.1.347 or later (`claude --version`), install it without asking: `claude plugin install <plugin>@<marketplace>`. Claude Code itself installs a plugin your own `enabledPlugins` enables at the next session start, so declining wouldn't keep it off, and one still missing here is usually an install Claude Code tried and couldn't finish. Running it surfaces that error on the row. Since 2.1.349 Claude Code skips that startup install when only a project declares the plugin's marketplace, or the project sets custom environment variables, and says to run `claude plugin install`, which is this step. Where the user doesn't want the plugin, the fix is removing it from `enabledPlugins`; say so on the row.
  - On an earlier version, offer to install and ask before installing: the desired set may be aspirational or out-of-date, and nothing installs it but this run.
  - If the install fails on a marketplace-declared command (see Step 2), report it ⌨️ **needs your terminal** with the same line for the user's own shell. Their yes to the offer can't stand in for the acceptance Claude Code requires at the prompt.
  - If the install is refused for the plugin's Claude Code range (`"<plugin>" was not installed: it needs Claude Code <range>, this is <running>.`), nothing was installed: report it ⏸️ **not installed**, with the range, and add `claude update` to the closing where the message ends in `Run \`claude update\``.
  - **An install whose own command wrote to stderr reads as a warning, not a success** (Claude Code 2.1.323 and later). The plugin may well be installed, so check the manifest for its key before deciding: present is ➕ installed with the warning quoted on the row, absent is the ⚠️ outcome Step 2 describes.
  - **Read the install's whole output, not its exit or its first line.** When the settings file the install writes its enable into is one Claude Code won't load, the install (Claude Code 2.1.295 and later) still exits 0 and prints `✔ Successfully installed plugin: …` on stdout, then a second line naming the file:

    ```text
    ⚠ /Users/you/.claude/settings.json does not load (its "cleanupPeriodDays" is not valid), so Claude Code ignores the whole file, including anything this command wrote there. Fix the file, then run this command again if its change is missing. If a newer Claude Code wrote the file, update Claude Code instead.
    ```

    The install record exists, but the enable has no effect, so the plugin isn't running. Report it 🔧 **needs your fix**, not ➕ installed, quoting the path and the parenthesized reason from that line. Then check whether the enable landed in the named file:

    ```bash
    CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/jq.sh" -e --arg k '<plugin>@<marketplace>' '.enabledPlugins[$k] == true' '<file>'
    ```

    A file with an invalid value took the write, so fixing it is the whole step. A file that isn't a JSON object took nothing, so where the check fails the closing adds `claude plugin enable <plugin>@<marketplace>` after the fix (output-format.md). That step is only for a plugin the desired set enables (`true` in `enabledPlugins`). A plugin the user keeps disabled (`false`) gets the file fix alone, so the run never turns on what they turned off. When the named file is `~/.claude/settings.json`, it's the file Step 1 read the desired set from, so Claude Code is ignoring every plugin enabled there, not only this one: say so once, on the row.

The reconcile outcomes feed the **final report** (surface 3 in output-format.md), which defines the emoji each status maps to. If nothing changed at all, the report is the composition line, the Updates table, and a one-line "nothing to reconcile."

## Step 4: Scan caches and data dirs
<!-- covers: PRUNE-01, PRUNE-02, PRUNE-03, PRUNE-04, PRUNE-05, PRUNE-12, PRUNE-16 -->

One call walks both directories and classifies everything in them:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-cache-scan.sh"
```

It reports by exception — a row per entry that is **not** part of a current install, then a `#totals` line:

```text
cache/chris-peterson/beacon/2.3.0|stale|prunable|3.1M
cache/chris-peterson/beacon/2.4.0|stale|in-use|3.2M
cache/mp/gone-plugin/1.0.0|orphan|prunable|2.1M
cache/mp/gone-plugin|empty-plugin|prunable|0K
cache/synced/helper/2.0.0|unknown-origin|skipped|1.4M
cache/temp_git_1789618947828_sf5wyr|scratch-clone|skipped|592K
data/old-plugin-old-mp|orphan-data|nonempty|412K
staging/claude-2.1.277-abc123|staged-download|skipped|84M
#totals stale=1 stale_in_use=1 orphan=1 orphan_in_use=0 empty_plugin=1 orphan_data=1 unknown_origin=2 reclaimable=5.2M staged=1
```

The fields are `path|class|verdict|size`, and the path is the form Step 5 hands back.

| class | What it is |
|---|---|
| `stale` | the plugin is installed on a different version; every update leaves one |
| `orphan` | nothing installed claims this cache at all |
| `empty-plugin` | a `cache/<mp>/<plugin>/` dir whose versions are all gone |
| `orphan-data` | a data dir matching no installed plugin |
| `unknown-origin` | its origin is not a marketplace in `known_marketplaces.json` |
| `scratch-clone` | a `cache/temp_git_*` or `cache/temp_subdir_*.clone` Claude Code left behind |
| `staged-download` | an entry in `~/.cache/claude/staging` from a failed auto-update |

`verdict` is `prunable`, `in-use`, or `skipped` for a cache dir, and `empty` or `nonempty` for a data dir. **`prunable` is Step 5's input; nothing else is.**

**A `scratch-clone` is one row for one leftover.** Claude Code clones into `cache/temp_git_*` and `cache/temp_subdir_*.clone` while it resolves a marketplace, and a failed run leaves the clone. The scan reports the directory Claude Code created, not the directories inside it, so a leftover clone reads as one finding with its real size. Like `unknown-origin`, it is never pruned; report the count and size with the stale-cache line.

**A `staged-download` is outside `~/.claude/plugins`, so shipshape only names it.** A failed auto-update leaves its download in `~/.cache/claude/staging`. `plugin-cache-prune.sh` accepts cache and data paths only, and that guard is worth more than the space, so report the path and size and let the user clear it. Say the size when there is one; a `staged=0` line is bookkeeping.

**An `unknown-origin` entry is never pruned.** The top level of `cache/` is a marketplace name everywhere except where Claude Code puts something else there: `synced` holds plugins the user turned on in claude.ai, which nothing local installed and nothing local can reinstall. Those carry no manifest row, so the manifest alone would read them as orphans. They are reported rather than hidden because the same class covers what a marketplace the user removed left behind, and that is worth seeing. Fold the count into the stale-cache line; a row of its own is warranted only where the user asked about one.

**The scan is the classification — don't redo it.** It reads `installed_plugins.json`, whose rows record the exact `installPath` behind each install, so a dir is current because the manifest points at it. That settles the shared-install case (see the guardrail above) without comparing version strings. Entries backing a current install are omitted, and a `-inline` data dir never appears at all — it's an artifact of testing a plugin locally, not drift. Don't run your own `find`, don't re-check a verdict, and don't add a row the scan didn't print.

Exit 1 means `jq` is missing or there's no install manifest: nothing was classified. Report that and skip Step 5 rather than pruning off a partial picture.

### Respect `.in_use` leases
<!-- covers: PRUNE-06, PRUNE-07, PRUNE-08, REPORT-05 -->

Each version dir carries an `.in_use/` directory in which every running session drops a lease file — `{"pid":<n>,"procStart":"<ts>"}`. It's a reference count: the dir is **live** while any lease names a running process whose start time still matches that lease's `procStart`. A live-leased dir is never deleted — another session loaded that version at startup, and pruning it breaks that session until it restarts.

`plugin-cache-in-use.sh` owns the comparison, and both scripts call it for you: the scan to set the `in-use` verdict, the prune to re-check immediately before each delete. It's conservative by design — a missing or unparseable `procStart`, or a `date` dialect it can't read, all count as in use, so uncertainty never prunes. Its header is the source of truth for how the comparison works.

**Act on the verdict; don't audit it.** A run where every stale dir reads as in-use is normal (background spares and long-lived sessions pin the versions they loaded); it is **not** a signal to go verify the script with your own `ps` calls. If you genuinely suspect a bug, that's a note to file against this skill later — not a live investigation narrated into the run.

**Report by exception here too.** Stale-version caches are routine — every update leaves one — and they're auto-deletable, so they don't warrant a row each. Roll them into a single line, count and total size, straight off `#totals`. Reserve table rows for the class that needs user judgment: a genuine **orphan** cache or data dir. If there are none, a one-line summary is the whole report.

```text
Stale-version caches: 12 dirs, ~70M — auto-pruned.
```

When some or all are pinned by a live lease, say so in the same one line — a count, not a roster of which sessions hold what. The holders' PIDs, start times, and command lines are internal; the user needs only that they're pinned and clear on their own:

```text
Stale-version caches: 22 dirs, ~10M — skipped, pinned by live sessions (they free up as those sessions exit).
```

When a genuine orphan is present, table only those:

```text
| Path                                     | Class       | Size |
|------------------------------------------|-------------|------|
| ~/.claude/plugins/data/old-plugin-old-mp | orphan data | 412K |
| ~/.claude/plugins/cache/mp/gone-plugin   | orphan cache| 2.1M |
```

## Step 5: Clean up (with confirmation)
<!-- covers: PRUNE-09, PRUNE-10, PRUNE-11, PRUNE-13, PRUNE-14, PRUNE-15, PRUNE-16 -->

Hand the prune script every `prunable` path the scan printed, as arguments:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-cache-prune.sh" cache/mp/plugin/1.0.0 cache/mp/plugin/1.1.0 cache/mp/gone-plugin
```

It prints a line per path and a `pruned=… skipped=… freed=…` total, and clears any plugin dir its own deletes left empty.

**Never hand-roll the loop** — no `rm -rf` of your own, no `find -delete`, no one-off script written for the run. The guarantees live in this script: it refuses anything that isn't a cache version dir, a cache plugin dir, or a data dir, which is what puts `cache/<mp>/`, `cache/`, and `data/` out of reach at any depth; it skips any entry whose origin is not a registered marketplace, so a `synced` plugin survives even if one reaches the call; it clears an empty plugin dir with `rmdir` rather than a recursive delete; and it re-checks each lease at delete time instead of trusting a scan that may be minutes old.

**A `nonempty` orphan data dir is the one thing to ask about first.** It may hold accumulated user state — settings, history, context. Quote its size and a sample of file names, and pass the flag only on a yes:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-cache-prune.sh" --data-confirmed data/old-plugin-old-mp
```

Without the flag the script skips it and says why, so a forgotten ask degrades to "nothing happened" rather than to a deleted dir.

<!-- covers: RECON-23 -->
**A data dir named for a redirect's `<from>` key (Step 1) is the moved plugin's own data.** Claude Code moves the plugin to its new id but leaves its data dir and secrets under the old one, so the plugin no longer reads them. Say that in the question, naming both ids, so the user decides knowing the data didn't follow the plugin.

An `in-use` path needs no handling — leave it out of the call and report it as skipped. Passing one anyway is safe (the script re-checks and skips it), but the report should say pinned, not pruned.

Exit 2 means a path was refused as malformed. That's a bug in what you passed rather than something the user acts on: the reason is on stderr, nothing at that path was touched, and the valid paths in the same call still went through.

## Step 6: Reload plugins
<!-- covers: RECON-04, RECON-12, RECON-13, RECON-13a -->

**First, release the maintenance lock from Step 0** — the mutating work is done, so hold it no longer than necessary (the reload is a human action outside this run):

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/maintenance-lock.sh" release
```

Release on every exit path, including the early ones — if you bailed out mid-reconcile after acquiring the lock, release it before you stop. (A missed release isn't fatal: the lock goes stale and the next run steals it, but an explicit release frees a waiting session immediately.)

Uninstalls and updates change plugins on disk but don't take effect in the running session: Claude Code keeps the plugin set it loaded until it reloads. `/reload-plugins` re-reads it in place (no restart). An install is the exception from Claude Code 2.1.339 on: every open session loads a newly installed plugin on its own, including one installed from another terminal (2.1.337). So a run whose only change was installs, on 2.1.339 or later (`claude --version`), closes without the reload ask, with the line output-format.md gives for it. On an earlier version, an install asks for the reload like any other change. It's a built-in command that only a human can type: there's no CLI flag, hook, or skill that triggers a reload, and no way to reload across sessions — each running session is an independent process. So the reconcile only lands where the user runs the reload, and the ask is the closing step in output-format.md, worded as the command alone:

```text
Run /reload-plugins here and in your other sessions.
```

The reasons behind the ask stay out of the report; the closing carries the command, not its rationale:

- **Other running sessions still need their own reload.** This reconcile only landed in the session that ran it; every other live session keeps the plugin set it loaded at startup until it reloads or restarts. (Their *loaded* version dirs were protected from pruning by the `.in_use` check in Step 5 — they're stale, not broken.)
- **Auto-update makes reloads routine, not rare.** Claude Code checks for marketplace and plugin updates *after* a session starts, with a random delay of up to ten minutes, so a session launches on whatever was on disk and picks the new versions up either through a reload it prompts for or at the next launch. With shipshape's `SessionStart` hook enabling auto-update, expect that prompt in ordinary sessions — this step isn't only for the session that ran a manual reconcile.

Skip this entirely if Step 3 made no changes and Step 5 pruned nothing — there's nothing to reload.

## Step 7: Carry out the guide's plugins section
<!-- covers: GUIDE-07, GUIDE-09, GUIDE-10, GUIDE-11 -->

The user can write instructions for what follows a run that changed their plugins, under the **After plugins change** heading of their [harness maintenance guide](guide.md): refreshing a plugin's CLI wrapper, re-running a setup command, notifying something. Start from the guide's state:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/harness-guide.sh" --status
```

**`present` false: set it up first,** on every run whether or not plugins changed, per [guide.md](guide.md#set-it-up). Then continue below with what it now holds.

**Carry it out only when plugins changed:** at least one ⬆️ updated, an install, or an uninstall. A run that refreshed, pruned, or skipped only leaves the section unread. Where `plugins.filled` is false there's nothing to carry out; say nothing about it. Otherwise read the section:

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/harness-guide.sh" --section plugins
```

Carry it out in the order written, once the lock is released. A step that writes to a repo snapshots it first with `run-changes.sh start`, per SKILL.md's **Track what the run changes**. A step that names the installers the plugins ship takes its list from `harness-guide.sh --installers`; any other step that asks Claude to find things reads the install manifest's `installPath`s for the current versions, not the `${CLAUDE_PLUGIN_ROOT}` this session loaded.

**A command only the user can type is listed, not attempted.** `/reload-plugins` is built in, and a command with `disable-model-invocation: true` refuses the Skill tool. Collect those in the section's order and close the report with them as one numbered list of exact commands (see the closing in output-format.md). Where the section names `/reload-plugins`, it replaces Step 6's reload ask rather than joining it, so the reload appears once and in the position the guide put it. On a run Step 6 closes without a reload (installs alone, on 2.1.339 or later), the section's `/reload-plugins` is left out of the list too.

## CLI reference

```bash
claude plugin list                                    # inventory
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-unmanaged.sh"   # keys from an unregistered origin (`@synced`), left out of the reconcile
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-redirected.sh"   # keys at either end of a managed pluginRedirects entry, left out of the diff
claude plugin marketplace update                       # refresh all marketplaces once (do before updates)
claude plugin update <plugin>@<marketplace>           # update (run serialized, not in parallel)
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-last-updated.sh"   # each plugin's last-updated age, for the report (Step 2)
claude plugin install <plugin>@<marketplace>          # install; read the whole output: a "does not load" line, a version-range refusal, or a warning (Step 3)
claude plugin uninstall <plugin>@<marketplace> -y --keep-data   # uninstall, keeping the data dir for Step 5 to ask about
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash "${CLAUDE_PLUGIN_ROOT}/scripts/plugin-orphan-deps.sh"   # unused auto-installed dependencies, from `prune --dry-run` (Step 3)
claude plugin --help                                  # full subcommand list (includes prune, enable, disable)
```

`claude plugin prune` removes unused auto-installed dependencies along with their data dirs, and leaves their caches. Step 3 uninstalls the same plugins with `--keep-data` instead.

## Paths

```text
Settings:              ~/.claude/settings.json  (enabledPlugins = desired set)
Cache:                 ~/.claude/plugins/cache/<marketplace>/<plugin>/<version>/
Data:                  ~/.claude/plugins/data/<plugin>-<marketplace>/
Known marketplaces:    ~/.claude/plugins/known_marketplaces.json
Installed manifest:    ~/.claude/plugins/installed_plugins.json
Maintenance lock:      ~/.claude/plugins/.harness-maintenance.lock
```
