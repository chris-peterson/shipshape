# Changelog

## Unreleased

### Changed

- **Upgrade fixes land on their own branch as a draft change request, not in your checkout.** After an upgrade, a fix to a repo you marked "fix it in the source" used to be written straight into that repo's working tree. Your other sessions work in the same checkout, so the fix mixed with their uncommitted changes, their commits showed up in "Changed this run" as the run's own, and their next commit could take the fix along under its own message. Now each repo's fixes land together on a `shipshape/cc-<version>` branch, in a worktree under the repo's `.claude/worktrees/` that `git status` in the checkout doesn't list. With anchor installed, `/anchor:commit` shows you the diff before committing and pushing, `/anchor:prepare-review` opens it as a draft, and the worktree is removed. "Changed this run" lists the repo once, with the change request's link. Without anchor, the fix is committed on the branch, the worktree is kept, and the run ends with the command that pushes it. Where the worktree can't be made, as when the Bash sandbox blocks writes to the repo's `.git/`, or the repo has no `origin`, the fix lands in the checkout as before and its row says why. A fix to shipshape itself, made from shipshape's own checkout, still lands there, since `claude --plugin-dir .` loads it from that checkout.

### Fixed

- **The reconcile no longer uninstalls a plugin your organization moved.** Claude Code 2.1.352 added a managed `pluginRedirects` setting that moves you from `foo@old-marketplace` to a vetted copy at `foo@new-marketplace`. Claude Code rewrites your `enabledPlugins` key to the new id only at certain moments, and a settings file put back to the old key (a dotfile restore, a second machine) left it naming the old id while the vetted copy was installed under the new one. The reconcile read that as one plugin to install and one to uninstall, and the uninstall removed the vetted copy for good. Both ends of a redirect now stay out of the reconcile. Each gets a `🔀` row saying your organization moved it. The vetted copy is still updated like any other plugin. When the cleanup step asks about the data dir the plugin left under its old id, the question says that's where the data stayed. The redirects are read from every managed source shipshape can reach: the server-managed cache, `managed-settings.json` and its drop-ins, and a macOS configuration profile. If one of them is present but can't be read, the reconcile stops and says which.

## 1.5.0

### Changed

- **The auto-update hook no longer overrides your organization's marketplace settings.** Where managed settings already set `autoUpdate` for a marketplace, `true` or `false`, the session-start hook leaves it out: no `~/.claude/settings.json` entry is written, so a settings file you deploy from source stops drifting every session, and an admin's `false` stands. It reads the server-managed settings cache (`remote-settings.json`), then the OS `managed-settings.json` and its `managed-settings.d/` drop-ins, in the order Claude Code ranks them. User entries already there are kept. The hook also follows `CLAUDE_CONFIG_DIR` where it's set, and the banner shown when no `jq` can be had now says shipshape can't turn auto-update on rather than that it's off.
- **A marketplace your organization manages no longer reads as auto-updating just because your own settings say so.** Managed settings outrank `~/.claude/settings.json` and can leave a marketplace without automatic updates. The plugin report now marks a marketplace declared in managed settings `managed: see /status`, pointing at the Marketplace auto-update row Claude Code 2.1.329 added there, which names the marketplaces that get no automatic updates and why.
- **Turning on auto-update keeps the rest of `settings.json` as you wrote it.** The session-start hook used to rewrite the whole file to set one flag, dropping blank lines and re-indenting everything, which erased the blank-line groups rig reads in `enabledPlugins` and gave a source-controlled settings file a whole-file diff. It now edits the file in place: a marketplace entry you already have gains only `"autoUpdate": true`, and nothing outside the edited entries changes. Where the edit can't be placed cleanly, or the file isn't valid JSON, you get a message and the file is left as it was.
- **The reload step is just `/reload-plugins`.** The closing no longer tells you to rerun it with `--force` if it warns.
- **A run that only installed plugins no longer asks you to reload.** Since Claude Code 2.1.339, every open session loads a newly installed plugin on its own, so `/reload-plugins` did nothing there. On 2.1.339 or later, an install-only run closes by saying the plugins are already loaded. A run that updated or uninstalled a plugin, or pruned a cache, still ends on `/reload-plugins`, and on an older Claude Code an install still asks for it.
- **A plugin you enabled but don't have installed is installed without asking.** Since Claude Code 2.1.347, Claude Code itself installs a plugin your own `enabledPlugins` enables at the next session start, so the reconcile's "install it?" question no longer kept it off. On 2.1.347 or later, the reconcile runs the install and reports how it went, which surfaces the error when Claude Code's own install couldn't finish. To keep a plugin off, remove it from `enabledPlugins`. On an older Claude Code, it still asks first.
- **An uninstall that leaves saved options or secrets behind says so.** Since Claude Code 2.1.346, `claude plugin uninstall` warns when a plugin's saved options or secrets may not have been deleted. The plugin report now carries that warning's next step on the uninstalled plugin's row, since keeping the plugin's data dir is all the uninstall's `--keep-data` covers.
- **Upgrade findings are filed from one review, not one question at a time.** After an upgrade, `/maintain-harness` used to ask "file it or fix it now?" for every finding. Now fixes land in the working tree of repos you marked "fix it in the source", and every drafted issue for repos you marked "file an issue" opens in one review, where you keep, edit, or drop each draft. With anchor installed, that review is `/anchor:issue`'s batch, which files the drafts you keep. Without anchor, the drafts are markdown files in a folder the run opens for you. Once you've finished editing, you get one link per remaining draft that opens your forge's new-issue form (GitHub or GitLab) already filled in. A draft too long for a link fills in just the title and names the file to paste the body from. shipshape never files an issue itself and still needs nothing beyond `jq`.

## 1.4.0

### Changed

- **The plugin report says when each plugin was last updated.** With marketplace auto-update on, nearly every row of the updates table read `✅ current`, which said nothing about whether a plugin moved an hour ago or hasn't in months. Each row now has a **Last updated** column (`just now`, `5h ago`, `3d ago`, `4mo ago`), read from the install manifest, and the table shows on every run, an all-current one included.
- **The plugin report no longer splits plugins by enabled state.** The run already updated every installed plugin; the opening and closing lines now say `📦 30 installed · updating all 30` instead of counting enabled and disabled plugins, and a disabled plugin's row no longer carries `, disabled`.

## 1.3.3

### Changed

- **The plugin report says when a plugin's Claude Code version range held it back.** Since Claude Code 2.1.323, a plugin can state the Claude Code versions it works on, and Claude Code won't install, update, or load it outside that range. Such a plugin used to read as `✅ current` or enabled. It now gets a `⏸️` row naming the range: held at its version, updated short of the newest, not installed, or not loaded. Where Claude Code says to run `claude update`, the closing steps list it.
- **Plugin manager output the report doesn't recognize is shown to you, not read as success.** An update or install that prints a warning, refusal, or anything else the reconcile doesn't know reads `⚠️` with the line quoted. That includes the warning Claude Code 2.1.323 prints in place of success when a plugin's install command writes to stderr, which the reconcile now checks against the install manifest.

### Other

- The docs site and the marketplace description now match what `/maintain-harness` does, including the `guide` argument and a banner that repeats until you acknowledge the version.

## 1.3.2

### Changed

- **The plugin report lists a dependency an update installed.** Since Claude Code 2.1.319, `claude plugin update` installs a dependency that a plugin's new version adds. The report gives that plugin its own `➕ installed (dependency)` row, a plugin the update pass removed gets a `➖ removed by an update` row, and a run that did either asks you to reload.

## 1.3.1

### Changed

- **The plugin report spells out a disabled plugin's state.** Every plugin the run updates gets its own row, disabled ones included, and a disabled one reads `✅ current, disabled` (or `⬆️ updated, disabled`) in place of the 💤 marker.

## 1.3.0

### Added

- **`/maintain-harness` ends with everything the run changed.** The closing lists each file it changed in your repos (uncommitted or committed), each issue it filed, the version it recorded, and the caches it pruned, followed by the steps left for you, or "Nothing left to run." Only the run's own changes are listed: it snapshots each repo before writing to it, so work your other sessions left in the same checkout stays out, and a file that already had changes is marked.

### Changed

- **The first upgrade asks a clearer question about your plugins.** It asks whether you maintain each author's plugins. The ones you don't are ignored: never examined and never reported. For each one you do, it asks whether to fix what it finds in your checkout or file an issue. The old `skip` answer, which read like "don't update this plugin", is now `ignore`, and decisions you've already recorded carry over.

### Other

- shipshape's icon shows in marketplace catalogs and the plugin directory.

## 1.2.3

### Fixed

- **`/maintain-harness plugins` removes dependencies nothing needs any more.** A plugin Claude Code installs because another plugin depends on it stays enabled after that plugin is uninstalled, so the reconcile kept it, and kept updating it. It now uninstalls those dependencies and keeps their data dirs, asking before it deletes one that holds files. `claude plugin prune` removes the same plugins but deletes their data dirs without asking, so shipshape doesn't use it.

## 1.2.2

### Fixed

- **`/maintain-harness` no longer rejects honest replies as offers.** Its reply check blocked a tally of changelog entries that had all been walked ("the other 34 are harness-internal"), any reply quoting a blocked phrase in double quotes, and ordinary sentences containing "happy to" or "on request". Those now pass; a reply that offers more work instead of doing it is still blocked.

### Other

- The docs site deploys from each release.

## 1.2.1

### Fixed

- **shipshape keeps itself and your plugins updated on a machine without `jq`.** Claude Code leaves auto-update off for marketplaces outside Anthropic's own, and shipshape's session-start hook needs `jq` to turn it on. Without `jq`, shipshape stayed on the version you first installed, along with your other plugins. It now downloads `jq` 1.8.2 into its data directory, checked against a pinned SHA-256. If that fails, a banner tells you to install `jq` or turn auto-update on in `/plugin` → **Marketplaces**.
- **An upgrade asks about your claude.ai-synced skills once.** Answering that you maintain none of them now records each as `skip`, and a recorded skill stays out of the question, so the next upgrade doesn't ask again.
- Plugin reports show `n/a` when a plugin has no version number.

## 1.2.0

### Fixed

- **A plugin installed into a settings file that doesn't load is reported as not enabled.** Claude Code 2.1.295 and later warns after an install when the settings file it wrote to doesn't load, and ignores that whole file, so the plugin isn't running. `/maintain-harness plugins` now marks it 🔧 with the file and what's wrong with it, and the closing steps start with fixing that file (plus `claude plugin enable` where the enable didn't land) ahead of `/reload-plugins`.
- **`/maintain-harness plugins` shows its progress on models without the task tools.** Claude Code offers its task list to a fixed set of models, so on a current model the reconcile ran silent through its updates and prunes. It now posts a checklist there and re-posts it as each group finishes, and uses the task list wherever it's offered.
- **On Windows, the cache prune keeps the versions your running sessions use.** Claude Code on Windows records a session's start time in a form git-bash's `ps` can't read, so shipshape read every lease as expired and could prune a version a live session had loaded. It now reads those start times through PowerShell, and treats a lease as in use wherever it can't read one. The scan also matches the install paths Claude Code records on Windows (`C:\…`) against the cache dirs it finds, and reads `jq` output without the carriage returns a Windows `jq` adds.

### Other

- The test suites run on Windows (git-bash) in CI, alongside Linux and macOS.

- When an upgrade pass repairs shipshape's own checkout, it runs the fixes, `just test`, and `just generate` before asking you to restart with `--plugin-dir`. With the Bash sandbox on, the restarted session can't write into the checkout.

## 1.1.0

### Changed

- **The Claude Code version banner is opt-in.** Sessions no longer open with a line announcing a version change unless you set `SHIPSHAPE_VERSION_NOTICE` in the `env` block of `~/.claude/settings.json` to `1` or `true` (`on` and `yes` work too, in any case). `/maintain-harness` still finds a pending upgrade and walks it when you run it, and marketplace auto-update stays enabled as before. If you'd set the variable to `off`, you can remove it.
- **A run's reply ends with the commands you run, and nothing after them.** Each step is the exact command, in the order it has to run, with no reason attached. `/reload-plugins` comes ahead of any plugin's installer, and the reload step names `--force` and your other sessions up front.
- **The Claude Code status line shows the two versions**, plus anything that needs your action.

### Fixed

- **An update blocked on a marketplace-declared command goes straight to your terminal.** Claude Code ignores `--accept-command` inside a session as it does `-y`, so shipshape quotes the line to run in your own shell instead of trying either flag.

### Other

- The upgrade report labels each changelog entry with a category and each target with an action.
- The plugin manifest links the docs site as its documentation.

## 1.0.0

### Breaking

- **`/plugin-maintenance` and `/claude-code-version` are now `/maintain-harness plugins` and `/maintain-harness claude-code`.** The old names no longer resolve; type the new ones instead.
- **Only you start `/maintain-harness`.** A run updates, uninstalls, and prunes your plugins, so Claude no longer runs it when you ask about a Claude Code upgrade; it names the command for you to type.

### Added

- **`/maintain-harness` brings your whole harness current in one run.** It handles a pending Claude Code upgrade, then reconciles your plugins; `/maintain-harness all` does the same. `/maintain-harness claude-code` runs the upgrade alone, `/maintain-harness plugins` runs the plugin reconcile alone, and `/maintain-harness guide` shows, changes, or sets up your guide without running either. The version banner names `/maintain-harness`.
- **One guide holds your own steps for both halves.** `harness-maintenance-guide.md` in shipshape's data dir has a section for after a Claude Code upgrade and one for after plugins change, and each half carries out only its own. A `###` subheading, one per plugin say, stays inside its section. Commands only you can type, like `/reload-plugins` or a plugin's CLI installer, close the report as a numbered list in the order you wrote them. The first run that finds no guide offers to write it, starting from the CLI installers your plugins ship. Run `/maintain-harness guide` to show or change it.

### Changed

- **One maintenance lock covers a whole `/maintain-harness` run**, so a second session's run stops and names the first instead of interleaving with either half.
- **Steps in `on-claude-code-version-change.md` move into the new guide.** The next `/maintain-harness` run puts them under the upgrade heading, drops any `/plugin-maintenance` step (the plugins section covers it), and removes the old file.

### Fixed

- **Plugins synced from claude.ai are left alone.** A `<name>@synced` plugin is governed in claude.ai, so `/maintain-harness plugins` no longer offers to uninstall it, counts it as missing, or tries to update it. It gets its own row in the report, marked as managed in claude.ai. A plugin from any origin that isn't a registered marketplace is treated the same way. (#15)
- **The what-changed walk names the versions the Claude Code changelog skips.** Some releases ship with no changelog entry. The walk now lists those versions as having none instead of guessing what was in them. When the version you're running is one of them, it says so instead of walking an older entry. (#19)

## 0.13.0

### Added

- **A shipshape reply can't end by offering more instead of doing it.** Once `/claude-code-version` or `/plugin-maintenance` runs, a `Stop` hook checks every reply for the rest of the session. It blocks phrases like "let me know if", "I can walk those", or "the other 79 are…", and Claude rewrites the reply. A phrase quoted in code doesn't count, and a rewrite that still matches goes through with the phrase named to you instead of looping.

### Changed

- **A maintenance report describes a marketplace's auto-update as enabled**, the word the rest of shipshape uses.

### Fixed

- **A version-change guide can run `/plugin-maintenance`.** Acknowledging carries out each step of your guide, and the step shipshape's own example suggests was one Claude could not invoke, so the run stopped there and left the upgrade pending. Claude can now call the skill, which puts its description back in every session's skill listing; it still confirms before it deletes anything.
- **What changed walks every entry.** The report leads with what you'd act on, then gives every other entry one line grouped by area, where it used to offer to walk the rest.
- **An uninstall that Claude Code refuses is reported with its reason.** Since Claude Code 2.1.282, an uninstall stops when a settings file still enables the plugin or can't be read, and names that file. A reconcile now reports the extra as skipped with that file.

## 0.12.0

### Added

- **A maintenance run now examines the skills and plugins your claude.ai account syncs in.** They carry no install-manifest row, so a run used to report full coverage over a lane it had never opened. `--drift` names what it can name and counts what it cannot, and a bucket file that does not parse is reported unreadable rather than empty.
- **Leftovers Claude Code strands are reported with their size.** A scratch clone at the top of the plugin cache arrives as one line naming the directory Claude Code created, rather than one line per directory inside it, and a download left behind by a failed auto-update is named for you to clear.

### Changed

- **The version banner takes the shape the other plugins' banners use** — `<source>: <resolution>  # <reasoning>` — so the command to type sits where your eye lands across every line a session opens with.
- **A version-change run no longer tallies the plugins you leave to their own maintainers**, and it delivers its findings as a set you walk one at a time instead of one offer to file everything.
- **A pass that starts inside shipshape's own checkout repairs shipshape first.** Every later verdict is reached against the changelog, the install manifest and the plugin cache, so a release that moves one of those would leave the rest of the run reading a stale map.

### Fixed

- **A `--plugin-dir` session reads the state an installed session wrote.** Your acknowledged version, your version-change guide and your deep-scan declaration live in a data directory whose name changes when the plugin is mounted from a checkout, so the built-in guide's own advice to restart that way used to land you on what looked like a machine shipshape had never run on. Where the install manifest can't settle which lane to read, the session stays in its own and says why.
- **A reconcile whose inputs arrive in an awkward order no longer exits without a word.** A recorded checkout that has moved, a marketplace manifest that does not parse, and the last plugin in the outstanding list each used to drop out silently; each now reaches the report.
- **Reading what changed works without the GitHub CLI.** The changelog walk pulls the file from its raw URL, so `/claude-code-version` reports what an upgrade contains on a machine with no `gh` installed and without an expired token stopping the run. Reading the first-party examples an entry implicates still uses `gh`.
- **A what-changed summary no longer tells you it left nothing out.** Where every changelog entry made the one-screen summary, the summary is the whole account, so the run states how many entries it omitted only when it omitted some.

## 0.11.2

### Fixed

- **The docs say what happens when you acknowledge an upgrade.** shipshape's own check runs whether or not you have written a version-change document, so an empty document is a finished configuration rather than an unfinished one. The site now names that check, what it asks on a first run, and what each answer does with a finding.
- A version-change run no longer stalls looking for the script that lists the repos you have declared. The commands that read those repos, and the one that drops a decision you no longer want, sit where the run needs them.

## 0.11.1

### Fixed

- **`/claude-code-version` tells a first run from a configured machine.** It now reads whether you have a declaration, and how many repos it examines and skips, so a machine you have already configured isn't walked back through the setup questions. A declaration that is on disk but unreadable reads as unknown rather than missing, so a corrupt file can't restart them either.

## 0.11.0

### Added

- **shipshape now includes a default guide.** Acknowledging used to carry out your version-change document and nothing else, so with none written an upgrade only cleared a banner. The built-in guide runs every time: it reads every changelog entry and the first-party examples they implicate, checks your `~/.claude` rules, skills, hooks and settings, and works through the repos you've declared. Your own guide adds to it instead of replacing it, so yours can shrink to the part only your machine knows.
- **The first run asks what it needs, then shows you what it will do.** `/claude-code-version` on an unconfigured machine walks your installed plugins a repo owner at a time — one question each, not one per plugin — finds each checkout itself and asks you to confirm it rather than asking for a path, then previews the run your answers produce before asking whether anything is missing.
- Each declared target carries **what should happen to a finding in it**: fix it in place, write it up so you can file it, or just report it. Where a repo you have set to fix-in-place deploys into `~/.claude`, the fix goes to the repo — one written into the deployed copy is discarded the next time your sync runs.

### Changed

- A version-change guide run reports the outcome of each step rather than every command it took to get there. A multi-step guide used to arrive as thirty greps and directory listings surfaced one at a time, with the handful of results you could act on buried among them.
- A file the run writes for its own bookkeeping goes to a scratch path, never into a repo your guide names. Where your guide asks for a document and doesn't say where, it lands in scratch with its path reported, rather than untracked at the root of a repo you share with your other sessions. A path your guide does name is still honored.

## 0.10.0

### Added

- `/claude-code-version` asks once which of your plugins you **maintain**, and analyzes only those when your version-change guide calls for a pass over them. A plugin you only use is its own maintainer's errand, reported as a count rather than examined. Your answers are recorded, so later upgrades ask only about a plugin you've since installed or removed, or a source checkout that has moved. A repo that ships as no plugin — the tool that builds them, your rules repo — goes in under a name you pick, since no install manifest will ever name it.

### Changed

- Acknowledging an upgrade accounts for every changelog entry between the version you acknowledged and the one you're running, each with a line saying whether it touches your artifacts. The one-screen summary still leads, so the decision in front of you stays short; behind it, nothing goes unread — your guide runs against what changed, and an entry nobody read is an artifact nobody checked.
- A guide step that fans out over several repos comes back with one verdict per candidate, anchored at the file and line that establishes or disproves it, and the report carries the count. Findings arrive together rather than one at a time, because the decision is which of them to act on.
- The changelog walk reads the whole file, preferring a local checkout of `anthropics/claude-code` where you have one, rather than the single release the status URL anchors at.

### Other

- The docs site sidebar names each skill by what you type — `/plugin-maintenance` and `/claude-code-version`.
- Local and CI builds run the same projection, so a preview renders the site that deploys.

## 0.9.1

### Changed

- `/claude-code-version` answers a step of your version-change guide that asks for findings by checking the code the step names, rather than by writing down what the changelog implies, and fans out over independent targets in parallel. The version is recorded once every step has landed a result you can act on.

### Other

- The docs site favicon is a red ship's wheel with a green hub.

## 0.9.0

### Added

- `/plugin-maintenance` reclaims a `cache/<marketplace>/<plugin>/` directory once its last version has been pruned.

### Changed

- Pruning runs from scripts shipped with the plugin. A maintenance run no longer writes a throwaway delete script, no longer stops to ask permission to run it, and removes only what one of your registered marketplaces put there; a plugin you synced from claude.ai is reported and left alone.
- `/claude-code-version` closes with a two-option question, acknowledge and run your guide or leave it pending, where it used to close with a sentence offering to. Where your guide is filled in, up to three lines above the question say what acknowledging will run.

### Fixed

- Two maintenance runs can no longer reconcile at once. A lock whose age could not be read counted as decades stale, so a second run stole a lock the first had just taken and both proceeded against the same install manifest and caches.
- A half-written `.in_use` lease no longer costs a live session its plugin. A lease the prune could not parse read as no lease at all, and the cache directory another session was running from was deleted.

## 0.8.0

### Fixed

- A plugin whose install or update needs a command only you can accept — a marketplace's `headersHelper`, which mints the headers for the plugin's archive fetch, or a `command` source, which prints the plugin directory — now comes back as ⌨️ **needs your terminal**, quoting the line to run in your own shell. `/plugin-maintenance` used to read that refusal as a transient failure and retry it, which printed the same warning and left the plugin neither installed nor updated. Passing `-y` doesn't reach it either: Claude Code ignores the flag inside a session.

### Other

- The `/plugin-maintenance` skill and its output-format reference each state the output model once, so the emoji vocabulary and the report layout have a single home. `AGENTS.md` points at `SPEC.md` for the glossary rather than restating it.

## 0.7.0

### Added

- `/claude-code-version` opens with what changed on every path but the guide. Acknowledging an upgrade now summarizes the release before it runs your instructions and clears the banner, so what a version holds reaches you whether or not you think to ask for it.

### Changed

- The what's-new summary is one screen: the handful of items you'd act on, one line each with the version each landed in, and the per-release walk on request rather than printed by default.
- The docs and the version hook describe Claude Code's self-update as it works. The update installs in the background while a session runs, and the new version takes effect at your next launch.

## 0.6.0

### Fixed

- Running `/plugin-maintenance` no longer destroys a plugin's data directory. Uninstalling from a plugin's last scope deletes `${CLAUDE_PLUGIN_DATA}` by default, and the reconcile was doing that in its uninstall step, ahead of the confirmation meant to ask you first. Uninstalls now pass `--keep-data`, so accumulated state survives to be reported and you decide whether it goes.
- `/plugin-maintenance` tells you to rerun `/reload-plugins --force` when a reload warns and skips over the prompt cache, so a reconcile can no longer read as applied while nothing was reloaded.
- The auto-update report reads your registered marketplaces from `known_marketplaces.json`. A marketplace with no settings entry now shows as not yet armed, where it used to show as nothing at all.
- The docs site said plugins update in parallel. They update one at a time, which is what keeps two plugins from the same marketplace colliding over its clone.
- The docs site said an uninstall leaves cache and data directories behind. Claude Code deletes the data directory as part of the uninstall and sweeps a superseded version cache about 14 days later, so what shipshape changes is the timing.

### Changed

- Your version-change guide runs when you acknowledge an upgrade through `/claude-code-version`, not automatically at the first session start after one. 0.5.0's notes described the earlier behavior. The banner still repeats every session until you acknowledge it.
- The docs site reaches its own pages: the two skills, the hooks, the spec, and the coverage ledger are in the sidebar, and the home page carries the version and the skill listing. Its in-page links resolve, and the example transcripts show figures from real runs.

### Added

- `/claude-code-version` handles a Claude Code version change in one place: read or write the instructions you want run on an upgrade, walk the changelog entries between the version you acknowledged and the one you're running, or acknowledge, which runs your instructions and clears the banner.

### Other

- Local `just docs` and `just check` builds were pinned to a stale generator, so a preview rendered a different site than the one deployed. Contributors now build with the same version CI does.
- Each requirement in `SPEC.md` is anchored at the code that implements it with a `covers:` marker, so `STATUS.md` cites the file and a grep finds the spot.

## 0.5.0

### Added
- shipshape now tells you when **Claude Code itself** changed version, and runs whatever you want done about it. A new `SessionStart` hook opens the session with one line naming both versions and linking that release's changelog entry (`Claude Code 2.1.226 → 2.1.227 · …#21227`). It repeats every session until you've acknowledged it, so an update can't scroll past unread in a session you opened for something else — and acknowledging it in conversation, asking what changed, or reading the entry together is what clears it. There's nothing to type. Installing shipshape records the version you're already on, so the first session is quiet.
- On that same version change, Claude is handed a document you wrote about what to do next. Your rules, skills, hooks, and plugin manifests were written against a particular Claude Code, and an upgrade can quietly invalidate a hook event's schema, a settings key, or a frontmatter field. Write the commands you want run into `~/.claude/plugins/data/shipshape-<marketplace>/on-claude-code-version-change.md` (it's created for you, and one holding only comments runs nothing) and they're carried out at the top of the first session after an upgrade. The document reaches Claude as you wrote it, so it can carry the reasoning for a step, not just the command. Silence the whole thing with `SHIPSHAPE_VERSION_NOTICE=off` in the `env` block of `~/.claude/settings.json`.

### Changed
- The docs site now carries shipshape's requirements at [`/spec`](https://chris-peterson.github.io/shipshape/#/spec), backed by a new `SPEC.md` written in [EARS syntax](https://alistairmavin.com/ears) and a `STATUS.md` recording where each of the 56 requirements is implemented. If you want to know what shipshape promises about pruning a cache a live session still holds, or when it refuses to uninstall something, that's now written down rather than inferred from the skill prompt.
- The maintenance report's worked examples use invented marketplace and plugin names, so nothing in the documentation reads as a real plugin being flagged as an orphan.

### Other
- Build tooling moved to [shipyard](https://github.com/chris-peterson/shipyard): `plugin.json`, the hook registration, and most of the docs site are generated from `plugin.yml` and `hooks/hooks.yml`, and a preview gate on every PR shows the pending projection. For contributors this replaces the hand-maintained artifacts and the pre-commit hook — edit the source, run `just generate`.
- Contributor conventions moved into `AGENTS.md` (the same file the agents read), with `CLAUDE.md` pointing at it.

## 0.4.4

### Changed
- The `plugin-maintenance` final report now lists **every enabled plugin on its own row** — name, version (or a `from → to` transition for a plugin that moved), and result — rather than collapsing a marketplace's unnamed remainder into a count (`beacon +5`) or a block of unchanged plugins into `13 others`. A maintenance report exists to let the reader confirm each plugin's disposition; a collapsed count defeated that, forcing a re-run of `claude plugin list` to answer "did my plugin get handled?". The composition line, emoji vocabulary, and reconcile/updates/cache/data structure are unchanged, and caches stay reported by exception. (#7)

## 0.4.3

### Changed
- The `plugin-maintenance` skill's output spec — the emoji vocabulary, the three surface layouts, and the worked examples — moved into a `references/output-format.md` companion. The procedure (Steps 0–6) now leads the file instead of sitting behind ~90 lines of formatting, and the two guardrails and the `.in_use` section no longer restate the scripts that own their logic.
- The skill description no longer advertises "Triggers on ..." phrases. With `disable-model-invocation` set, the skill is user-invoked only, so the description now reads as the `/plugin-maintenance` command it is rather than listing triggers that can never fire.

### Other
- The `SessionStart` hook is registered with an explicit `"matcher": "*"`, matching the documented convention.
- Documented the auto-update hook's "takes effect on the next launch" output line in the README, and added a hermetic test suite for `enforce-autoupdate.sh` — arm only a pending marketplace, preserve unrelated settings keys, no churn at steady state, and a conservative no-op when `jq` is absent.

## 0.4.2

### Changed
- `plugin-maintenance` now declares the enabled/disabled split up front. A composition line (installed · enabled · disabled) leads both the opening inventory and the closing report, so "enabled" is no longer introduced only at the end. A disabled plugin is framed as a deliberate state the run leaves alone, not drift.
- The final report is now a scannable, emoji-tagged status block (composition → reconcile → updates → cache → data) instead of prose, grouped and counted rather than one row per plugin. A shared emoji vocabulary ties the plan and the report together.

### Fixed
- `-inline` data dirs are no longer flagged for judgment on every run. They're benign artifacts of testing a plugin locally, not orphans — the skill now ignores them entirely.

## 0.4.1

### Fixed
- `plugin-maintenance` output no longer leaks internal dialog. The 0.4.0 render-surface redesign (plan table, task list, refreshed table) never governed the *voice* between the surfaces, so a run still narrated a preamble before every command and walked the user through its own `.in_use` investigation. The skill now adds a **Voice** section: do the reasoning silently, no per-tool-call preambles, no narrated investigation (report the conclusion in one line), stay in scope, and keep the final summary short.
- The `.in_use` guidance is now "act on the verdict, don't audit it" — an all-in-use run is normal (background spares and long-lived sessions pin the versions they loaded), not a cue to go verify `plugin-cache-in-use.sh` with ad-hoc `ps` calls. Pinned stale caches collapse to a one-line count instead of a who-holds-what roster.
- The update task label drops its plugin count. `Update plugins (N)` read as N updates when most were no-ops; since `claude plugin update` has no dry-run, the count can't be known up front, so the real updated-vs-current tally lands in the refreshed table instead.
- Dropped the "kept" adjective for plugins throughout — it implied the others were lesser; "Update plugins" reads the same without the ranking.

## 0.4.0

### Fixed
- `plugin-maintenance` no longer races on the shared plugin state that `claude plugin` mutates without locking (#2):
  - **Within a run** — updates were run in parallel, and plugins sharing a marketplace each re-cloned it concurrently, colliding (`destination path already exists`) so some updates failed with `Plugin not found` and were silently skipped. The skill now refreshes all marketplaces once up front (`claude plugin marketplace update`), then updates **serialized**, surfacing and retrying any failure instead of losing it in parallel output.
  - **Across runs** — a new advisory lock (`scripts/plugin-maintenance-lock.sh`, keyed on the Claude Code session) guards the whole reconcile. A second overlapping run bails instead of interleaving on the manifest and caches; a crashed run's lock self-clears once stale. Re-entrant within a session, mutually exclusive across.

### Other
- Added a hermetic test suite for the lock (`scripts/tests/plugin-maintenance-lock.test.sh`); `just test` now runs every `scripts/tests/*.test.sh`.

## 0.3.1

### Other
- Maintenance release — no functional changes. Cut to validate `release.yml` end-to-end after restoring the `MARKETPLACE_DISPATCH_TOKEN` repo secret, whose absence had failed the marketplace-dispatch step on the prior three releases (#5).

## 0.3.0

### Features
- The `plugin-maintenance` skill now presents its run as three stable surfaces instead of a scroll of per-plugin one-liners: a **plan table** up front (what will be updated/installed/removed), the **native task list** for progress (scoped to the action groups that actually have work), and a **refreshed table** at the end with outcomes and version transitions.

### Fixed
- The `.in_use` cache-lease check no longer risks pruning a version dir out from under a live session. It previously matched on PID alone, but the OS recycles PIDs — a dead session's PID handed to an unrelated process would false-positive as "in use" and wedge a stale cache forever. The check now also compares the lease's `procStart` against the running process's actual start time (tolerant of the UTC/local gap and of GNU vs BSD `date`), so recycled PIDs are correctly treated as dead and stale caches get pruned.
- The lease check is **conservative by construction**: a missing or unparseable `procStart`, or `jq` being absent, reports "in use" (with a loud stderr warning for the `jq` case) so uncertainty never prunes.

### Other
- Extracted the lease-liveness logic from skill prose into a real, testable artifact, `scripts/plugin-cache-in-use.sh`, invoked by the skill.
- Added a hermetic regression suite (`scripts/tests/plugin-cache-in-use.test.sh`, run via `just test`) covering the parse, PID-reuse, and conservative-safety paths.

## 0.2.2

### Other
- The `plugin-maintenance` skill is now marked `disable-model-invocation`, dropping its description from every session's always-resident context. Still available via `/`; Claude no longer auto-loads it.

## 0.2.1

### Other
- Trimmed the `plugin-maintenance` skill's `description` frontmatter to cut the always-resident context cost. Kept the "sync plugins" / "update my plugins" cues; dropped the name-echo and redundant trigger phrases.

## 0.2.0

### Features
- Plugin reconciliation now guards against uninstalling a plugin shared by two registered marketplaces. When `claude plugin list` shows two rows for one plugin but `installed_plugins.json` records a single shared install, the extra is skipped — surfaced with the manifest evidence for you to resolve — instead of being uninstalled and taking the enabled copy down with it. Real uninstalls are verified against the manifest afterward, since `claude plugin uninstall` reports success regardless of effect.

## 0.1.1

### Changed
- Sharpened the description ("all your AI plugins" → "your Claude Code plugins") and aligned the marketplace suite metadata with the bridge.ai schema: group slug, declared `activations`, and dropped the derived accent, the passive flag, and the spoke flag.

## 0.1.0

Initial entry.
