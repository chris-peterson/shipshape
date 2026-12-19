# shipshape

A Claude Code plugin that keeps a user's **harness** current and tells them
what's changing in it:

- **Claude Code itself**: walking the changelog delta, running the instructions
  they wrote for an upgrade, and announcing a version change to users who opt in.
- **Their AI artifacts**: on an upgrade, checking the rules, skills, hooks, and
  settings in `~/.claude` and in the repos they declared against what changed.
- **Their marketplaces**: enabling auto-update.
- **Their other plugins**: reconciling what's installed against what they
  declared, updating it, and pruning the stale version caches an update leaves
  behind and the data dirs an uninstall would have deleted unasked.

What the skills do for a *user* lives on the docs site
(https://chris-peterson.github.io/shipshape); this file is for working on the
plugin itself.

`SPEC.md` is the requirement source of record and `STATUS.md` is its coverage
ledger. A change to behavior updates the requirement and the ledger in the same
commit, not as a follow-up.

## This code deletes things

shipshape removes directories from under a user's other plugins, and the machine
it runs on is usually running several Claude Code sessions at once. Every safety
rule here exists because the naive version of the check was wrong in a way that
lost data:

- **Never prune on doubt.** `plugin-cache-in-use.sh` answers *in use* whenever
  liveness can't be disproven — a lease yielding no pid, an unparseable
  `procStart`, a `date` dialect it can't read, a `ps` that can't report a start
  time (git-bash's), `jq` missing entirely. The absent
  signal is surfaced on stderr, not swallowed, and never read as "safe to
  delete". **An unreadable input is not an absent one**, and the same holds for
  the lock: an age no `stat` dialect can read leaves the holder in place rather
  than counting as old enough to steal.
- **A lease is a PID *and* a process start time.** The OS recycles PIDs, so
  `ps -p <pid>` succeeding proves nothing on its own; comparing start times is
  what rejects the reuse and lets genuinely stale caches be pruned at all. On
  Windows the lease holds `procStartFt`, a FILETIME for the Windows pid, which
  only PowerShell can read back.
- **Uninstalls gate on the install manifest**, not on `claude plugin list` and
  the desired set. A key absent from the manifest while another row names the
  same plugin means a shared on-disk install — skip it.
- **An origin that isn't a registered marketplace is never pruned.** The top of
  `cache/` is a marketplace name except where Claude Code puts something else
  there: `synced` is claude.ai's, and nothing local installed it or can put it
  back. Those carry no install-manifest row, so the manifest alone reads them as
  orphans. They're reported, not hidden, because the same class catches what a
  removed marketplace left behind. The reconcile applies the same registry test
  through `plugin-unmanaged.sh`: a `<name>@synced` plugin is governed in
  claude.ai, so it is never updated, installed, or uninstalled, only reported.
- **A plugin the organization moved is never uninstalled or reinstalled.** A
  managed `pluginRedirects` entry moves `<plugin>@<old>` to `<plugin>@<new>`,
  and Claude Code rewrites the user's settings key only at certain moments, so
  a settings file naming the old id beside a list naming the new one is normal,
  not drift. `plugin-redirected.sh` sets both ends aside, and a managed source
  it can't read stops the reconcile rather than reading as no redirects.
- **Project-scope plugins are never uninstalled.** They're checked into someone's
  repo and shared with their team.
- **The parent `cache/<marketplace>/` and `data/` directories are never
  deleted**, only entries within them. `plugin-cache-prune.sh` enforces that by
  path shape rather than by a rule the caller has to remember: a cache path needs
  four segments (a version dir) or three (a plugin dir, cleared with `rmdir`),
  and a data path two, so no argument reaches a parent.
- **The skill never writes its own delete loop.** Enumerating, classifying, and
  deleting are mechanism, and they ship as `plugin-cache-scan.sh` and
  `plugin-cache-prune.sh`. A loop composed for one run is untested at the moment
  it runs, and it lands outside the paths a user can grant once.
- **A non-empty data dir asks first**, quoting its size and a sample of names,
  because that's where accumulated user state lives.

`claude plugin` has no concurrency control of its own, which is why a
`/maintain-harness` run takes the cooperative maintenance lock before either
half. The lock is keyed by session id, so
it's re-entrant within a session (each skill step runs in a fresh shell) and
mutually exclusive across them; a lock older than the stale threshold is treated
as an abandoned crashed run and stolen.

## Commands

```bash
just test        # every scripts/tests/*.test.sh
just generate    # regenerate plugin.json and docs/ from plugin.yml and the sources
just docs        # serve the docsify site locally
just plugin-json # regenerate .claude-plugin/plugin.json alone
just describe    # resync plugin.yml's suite.describe block alone

bash scripts/tests/<name>.test.sh    # one suite
```

## Layout

```text
plugin.yml                          canonical descriptor — manifest, marketplace entry, docs copy
skills/maintain-harness/SKILL.md      the one entry point: routes its argument to a half, and states the resolved plugin paths
skills/maintain-harness/references/   claude-code.md (what's new, acknowledge), plugins.md (the reconcile), guide.md (the user's guide); the prompt is the implementation
hooks/enforce-autoupdate.sh         SessionStart hook that enables marketplace auto-update
scripts/autoupdate-edit.jq          the hook's settings.json edit, placed in the file's text so its layout survives
hooks/check-claude-code-version.sh        SessionStart hook that announces a Claude Code version change; also the claude-code half's --status and --ack
scripts/offer-guard.sh              Stop hook maintain-harness declares in frontmatter: blocks a reply that offers more instead of doing it
scripts/plugin-cache-in-use.sh      lease liveness — exit 0 in use, exit 1 delete-eligible
scripts/plugin-cache-scan.sh        classifies cache and data entries against the install manifest
scripts/plugin-unmanaged.sh         lists installed and desired keys whose origin isn't a registered marketplace
scripts/plugin-redirected.sh        lists installed and desired keys at either end of a managed pluginRedirects entry
scripts/plugin-orphan-deps.sh       lists auto-installed dependencies nothing needs, from `claude plugin prune --dry-run`
scripts/plugin-last-updated.sh      each installed plugin's last-updated age, from the install manifest, for the updates report
scripts/plugin-cache-prune.sh       deletes the paths it is handed, and refuses everything else
scripts/issue-draft-link.sh         turns a drafted issue into a prefilled new-issue link, for runs without /anchor:issue
scripts/maintenance-lock.sh         the cooperative lock one /maintain-harness run holds across both halves
scripts/run-changes.sh              snapshots the repos a run writes to, and reports the paths it changed
scripts/fix-worktree.sh             opens and removes the worktree an upgrade's fixes to a declared repo land in
scripts/plugin-data-dir.sh          resolves a --plugin-dir session back to the installed plugin's data dir
scripts/platform.sh                 sourced by every script: a fetched jq on PATH, ensure_jq for hooks, jq -b and POSIX paths under git-bash
scripts/fetch-jq.sh                 downloads a pinned, checksummed jq into the plugin data dir when the system has none
scripts/jq.sh                       jq for the skill's own reads, so a Bash tool call finds a fetched jq too
scripts/guide-content.sh            a guide's content: comments and leading blanks stripped, read by harness-guide.sh
scripts/harness-guide.sh            the user's guide: its state, one section's content, the seed, and the one-time migration
scripts/tests/                      bash suites, one per script
SPEC.md / STATUS.md                 requirements and their coverage
docs/                               docsify site (_sidebar.md, README.md are source)
```

`.claude-plugin/plugin.json`, `hooks/hooks.json`, `plugin.yml`'s `suite.describe`
block, and most of `docs/` are **generated** by `shipyard` from the sources above.
Never hand-edit a generated file; edit its source. The projection job
(`.github/workflows/project.yml`) is the writer: it runs shipyard on every push
and commits what it wrote back to the branch. `just generate` runs the same
projection locally, so you can read the pending diff before you push.

Releases are dispatched, not tagged by hand: run the **Release** workflow with a
bump level, and shipyard derives the version from `plugin.yml`, retitles
`CHANGELOG.md`'s `## Unreleased` section, commits, tags that commit, and
publishes. Write the notes into `## Unreleased` first — reading what landed is
what picks the level.

## Conventions

- **Bash, `set -euo pipefail`, no third-party dependencies beyond `jq`.** Where
  the system has none, `fetch-jq.sh` downloads jq's release binary into the
  plugin data dir, checked against a SHA-256 pinned in the script. When that
  fails too, the script reports it and exits without changes rather than
  degrading.
- **Every script that runs `jq` or compares paths sources `scripts/platform.sh`**,
  so git-bash reads what macOS and Linux do: a native `jq.exe` writes CRLF, and
  a manifest records `C:\…` where `find` reports `/c/…`. CI runs the suites on
  all three.
- **The script decides facts; the skill decides judgment.** Lease liveness and
  lock ownership are deterministic and belong in `scripts/`; what to do about a
  non-empty data dir is a question for the user and belongs in the skill.
  The skill acts on a script's verdict without re-auditing it.
- **A hook writes only when something is missing.** The auto-update hook is
  idempotent: at steady state it changes nothing and prints nothing, so a session
  start stays quiet.
- **Report outcomes, not investigation.** No per-tool-call preambles, no narrated
  reasoning, and nothing about work outside the current run.
- **Every installed plugin gets its own row** in the updates report, enabled or
  not, with how long ago it was last updated; unchanged ones are not collapsed
  into a count, and the report never splits plugins by enabled state. Stale-version caches are the exception —
  reported as one count-and-size line, with table rows reserved for real orphans.

## Glossary

The terms this codebase runs on are defined in [SPEC.md](./SPEC.md#concepts):
harness, desired set, installed set, install manifest, scope, version cache,
data dir, `.in_use` lease, maintenance lock, version marker, harness
maintenance guide, section, harness skill, version skill. The requirements are written against those definitions, so
that is where they stay current.
