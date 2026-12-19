# Claude Code

shipshape tracks the Claude Code version the user has **acknowledged**, and,
where they've opted in with a truthy `SHIPSHAPE_VERSION_NOTICE`, banners every
session start while the running version is ahead of it. This skill is
everything a person does about that: read or set the instructions that run on a
version change, walk what changed, and acknowledge the upgrade.

Acknowledging is what runs their instructions. The `SessionStart` hook announces
and stops there, so this half of the skill is the only path that dispatches the guide —
recording the version any other way clears the banner and silently drops the
errand it was announcing.

## Start with the facts
<!-- covers: VERSION-20 -->

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash ${CLAUDE_PLUGIN_ROOT}/hooks/check-claude-code-version.sh --status
```

Run it at the top of every mode, with both variables replaced by the paths
SKILL.md resolved for the install that's running; a path recalled or copied from
elsewhere carries shipshape's own version and goes stale at the next update.
Keep the `CLAUDE_PLUGIN_DATA` assignment too — the variable reaches hook
processes, not the shell a Bash tool call runs in. The same holds for the
guide and `--ack` commands below.

```json
{
  "acknowledged": "2.1.234",
  "current": "2.1.235",
  "pending": true,
  "changelog": "https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md#21235",
  "guide": { "path": "…/harness-maintenance-guide.md", "filled": true },
  "declaration": { "path": "…/version-scan-targets.json", "configured": true,
                   "examined": 12, "ignored": 15 }
}
```

`acknowledged` is null before shipshape's first session has recorded anything.
`pending` true means a newer version is waiting, and the banner is up where the
user has opted in. `guide.filled` is false while the document holds nothing but
comments, which is what it ships as.

`declaration.configured` is what picks the first run, and it is the only field
that does: an empty guide is the ordinary end state of a *finished*
configuration, so `guide.filled` says nothing about whether one has happened.
`examined` is the count the acknowledge question quotes the run's scope from.
`ignored` is there to tell a finished configuration from an empty one, not to be
passed on to the user — the plugins they don't maintain are not part of the
scope it is asking about. A null `configured` means the declaration
is on disk but unreadable — never a first run; surface the stderr line and stop,
since reconfiguring would ask again for every decision already recorded.

## Pick the mode
<!-- covers: VERSION-15, VERSION-21, VERSION-36, VERSION-39 -->

**Nothing configured yet outranks every mode below.** Where `--status` reports
`declaration.configured` false, this is the user's first run, and the changelog
summary is the wrong thing to open with: shipshape does not yet know which repos
are theirs to patch or what they want done about a finding, so a screen of
release notes has nothing to be relevant *to*. Say it's the first run, take the input the guide
needs, and only then turn to what changed. The procedure is
[first-run.md](first-run.md).

| What was asked | Mode |
|---|---|
| *(`declaration.configured` is false)* | [First run](first-run.md) |
| "what runs when the version changes", "set my upgrade instructions", "show the guide" | [The guide](#the-guide) |
| "what's new", "what changed", "walk me through it" | [What changed](#what-changed) |
| "handled", "acknowledge", "dismiss", "clear the banner", or the user has taken the update in | [Acknowledge](#acknowledge) |

**Once configured, every path but the guide opens with what changed.**
Acknowledging and the no-argument path both lead with the what-changed summary,
so a version is never cleared, or offered up for clearing, without the user
seeing what's in it. The guide path is the exception: writing instructions for a
future upgrade is not handling this one.

With no argument, report the status line, summarize what changed, then close
with the question. When a banner is up, lead with the two versions:

```text
Claude Code 2.1.234 → 2.1.235
```

The user ran this skill to deal with the upgrade, so the line leaves out the
pending state and any setup that's already in place. Add to it only what needs
their action.

## Close with the question
<!-- covers: VERSION-22, VERSION-23 -->

While `pending` is true, every path but the guide ends in one
**AskUserQuestion**. What precedes it is a screen of prose, and a sentence
offering to acknowledge at the bottom of that reads as the end of the report
rather than a decision waiting on the user.

**Say what acknowledging will run, always.** Acknowledging is never the
recording alone — the built-in guide runs whether or not the user wrote one, so
a description promising only that a banner stops understates a fan-out over
every repo they declared. Put **at most three lines** above the question:
the built-in guide's scope in the user's own terms — how many repos it checks,
named as the set it will act on rather than netted against the ones it won't —
and where `guide.filled` is true, what their own steps add, read from the upgrade section.
This is a reminder, not the document: fold related steps together, and drop the
rationale the guide carries for you.

| Field | Value |
|---|---|
| `header` | `Version` |
| `question` | `Acknowledge Claude Code <current>?` |
| First option | **Acknowledge + run guide** — names what the run covers, then "records `<current>`." Where `guide.filled` is false the label is **Acknowledge + run the built-in guide**, and the description is the built-in guide's scope rather than the recording. |
| Second option | **Ask me again later** — "Leaves it pending for your next run." |

**Acknowledge** is the go-ahead: the summary is already given, so pick up
[acknowledging](#acknowledge) at its guide step. On **Ask me again later**,
stop — nothing is recorded, and there's nothing to add after their answer.

## The guide
<!-- covers: VERSION-16 -->

The user's own instructions for a version change are the **After a Claude Code
upgrade** section of their [harness maintenance guide](guide.md), at
`guide.path`. Showing, changing, and setting it up are in
[guide.md](guide.md). A step for after a plugin update belongs under the
plugins heading instead: `/maintain-harness` runs the plugins half after this
one, so the upgrade section never needs to name it.

Setting the guide is not acknowledging. Leave a pending version pending.

## What changed
<!-- covers: VERSION-17, VERSION-35 -->

Walk the entries **after** `acknowledged` through `current` — every release they
skipped, not just the one they landed on. When nothing is pending, walk the
entry for `current` instead and say that's where they already are.

**Not every version has an entry.** Claude Code ships versions the changelog
never mentions, so the headings can jump (`## 1.2.9` straight to `## 1.2.5`).
Name the versions in the range that have no heading, say the changelog has no
entries for them, and walk the ones it has. Say nothing about what those
versions contained: an absent entry doesn't mean internal fixes, or anything
else. Where `current` is one of them, its anchor lands at the top of the file,
so cite the file rather than the entry, and when nothing is pending, say the
changelog has no entry for `current` instead of walking an older one.

**Read the whole file, not the anchored entry.** `--status`'s `changelog` URL
carries an anchor for `current` (`#21259`), which is the citation to hand the
user where `current` has an entry; several skipped releases need every entry
between two versions. Read it straight from the raw file:

```bash
curl -fsSL https://raw.githubusercontent.com/anthropics/claude-code/refs/heads/main/CHANGELOG.md
```

The first-party examples worth reading alongside it are in
[default-guide.md](default-guide.md).

**Lead with what's noteworthy, then walk everything.** First the items *this*
user would act on: a new skill, command, or tool; a changed default; and
anything touching the artifacts they write — hook events and schemas, settings
keys, skill and plugin frontmatter, permission syntax — since that staleness is
what the guide exists to repair. One line each, naming the version it landed in.

Then walk every remaining entry, grouped by area (fixes, UI, IDE, cloud, and so
on), one short line each in your own words. Every entry appears. The report
never offers a walk, never counts what it didn't show, and never describes
entries as passed over: wording like that tells the user something was skipped,
and the walk is how they see nothing was.

When nothing touches their artifacts, say so first, then walk the entries.

Walking is not acknowledging. While `pending` is true, close with the
[question](#close-with-the-question).

## Acknowledge
<!-- covers: VERSION-18, VERSION-19, VERSION-21, VERSION-24, VERSION-27, VERSION-28, VERSION-29, VERSION-30, VERSION-31, VERSION-32, VERSION-44 -->

Stop here when `pending` is false: there's no upgrade to handle, and the guide
is an upgrade errand rather than something to run on request. Say what's
acknowledged and walk what changed.

**1. Lead with what changed, then account for every entry.** Give the
[what changed](#what-changed) walk before anything else. Acknowledging is what
clears the banner, so this is the last point at which the user sees what they're
clearing. Skip it only when they've already had the walk this session.

The guide runs against what changed, and an entry nobody read cannot be checked
against anything, so the complete set — every release after `acknowledged`
through `current` — is the candidate list the guide's steps run over. The
closing report gives each entry one line and a category: acts on the user's
artifacts, harness-internal, or not applicable.

**2. Run the built-in guide.** An upgrade invalidates the user's artifacts whether
or not they ever wrote a guide, so this runs every time: read what changed,
repair shipshape itself where the session is in its checkout, check their own
`~/.claude`, fan out over the targets they've declared, and act on each finding
by that target's recorded action. The procedure is
[default-guide.md](default-guide.md) — read it before
starting, since the action decides whether a finding is summarized, drafted
for filing, or fixed on a branch. Before its first write, pass every target's `src`
from its step 4 listing to `run-changes.sh start`, per SKILL.md's **Track what
the run changes**.

**3. Read the user's own guide.** Its upgrade section *adds* to the built-in
guide rather than replacing it. Comments are already stripped; empty output means they have
written nothing extra, which is not the same as nothing to do — step 2 is the
errand.

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash ${CLAUDE_PLUGIN_ROOT}/scripts/harness-guide.sh --section upgrade
```

Where their guide restates something the built-in guide already covers, do it
once. A guide written before the built-in one existed will name its own plugin
list or its own changelog read; the declaration and step 2 are the current
answer, and saying so once beats running the errand twice.

**4. Carry the guide out**, in the order written, before recording anything. It's the
user's own instruction to you. A step that writes to a repo outside the declared
targets snapshots it first with `run-changes.sh start`. Recording ends the errand, so every step has to
land a result that stands without you: a step that produces findings is carried
out by establishing them in the code it names, not by writing down what the
changelog implies, and one that fans out over independent targets is worth
parallel agents. What the user does with a finding afterward is theirs to
decide; an unchecked one gives them nothing to decide on. If a step fails or
needs a decision, stop and ask — leaving the version unacknowledged means the
banner brings them back to it, where recording first would bury a half-run
upgrade.

**A multi-step guide gets structure, not narration.** Report the outcome per
step, not per tool call. A run that surfaces thirty greps, `sed` probes, and
directory listings one at a time has buried the handful of results the user can
act on. Track the steps as tasks, or hand a mechanical pass to a script, and let
each step's result be what they read.

**A file the run creates goes to a scratch path.** Reading and editing what the
guide points at is the errand; a plan, notes, or a findings ledger is the run's
own scaffolding, and a repo the guide names is checked out, shared with the
user's other sessions, and about to carry it untracked next to real work. Where
the guide asks for a document and names no path, that is an instruction with a
hole in it rather than a licence to pick the nearest repo root: write it under
the session scratch directory and report that path. A path the guide *does* name
is the user's own instruction — honor it.

**A fan-out's targets answer in one shape.** A step that spreads over
independent targets returns one verdict per candidate per target, and every
verdict is anchored: a negative names the file and line that disproves it, or
says there was no match in the repo; a positive names the file and line that
carries the defect, and what a fix would cost. "Might be worth looking at" is
not a verdict — it hands back the hedge the step existed to remove. Count them
in the report, so the coverage is legible: a step over 7 targets and 12
candidates accounts for 84 verdicts, or says which it could not reach.

**Report findings in one pass, then hand them off as a set.** A release that
touches the harness surfaces work in several repos at once, so deliver them
together, each in the contract's shape. That's what puts the set in view. Then
act on each finding by its target's recorded action, with no per-finding
question: an `edit` target's fixes land on one branch per repo and open as a
draft change request, per the built-in guide's
[Where an `edit` fix lands](default-guide.md#where-an-edit-fix-lands), and every
`issue` target's drafts go out together, to one review where the user decides
each draft on its own. A finding they'd rather fix now, they drop from that
review and ask for, and it lands the way an `edit` target's fix does.

- **Where `anchor:issue` is among this session's skills**, hand every drafted
  issue to `/anchor:issue` in one call, as its "Several issues at once" batch,
  each one addressed to the repo it lands in. Its review is the gate: the user
  keeps, edits, or drops each draft there, and a dropped one is never filed. A
  single draft goes the same way, as a batch of one.
- **Where it isn't**, shipshape files nothing itself, since anchor is optional
  and a forge CLI would be a second dependency. Write each draft to
  `<scratch>/issues/<repo>/<n>-<slug>.md` under the session scratch directory: a
  `# <title>` line, then the body. Open the `issues` folder for the user
  (`open` on macOS, `xdg-open` on Linux, `explorer.exe` under git-bash; where
  none runs, give the path), and ask once, with **AskUserQuestion**, whether
  they've finished: editing a file changes that issue, and deleting it drops
  it. Then, for each repo folder that still holds drafts:

  ```bash
  bash ${CLAUDE_PLUGIN_ROOT}/scripts/issue-draft-link.sh <checkout> <draft.md>...
  ```

  List one link per remaining draft, for the user to open and file. A `full`
  link opens the forge's new-issue form with the title and body filled in. A
  `title-only` link fills in only the title, so its line names the draft to
  paste the body from. `no-title` means the draft has lost its `# ` heading.
  Exit 2 means that repo's forge has no form to link to, so list its drafts'
  paths instead.

**A step that names the user's plugins means the ones they maintain.** The
built-in guide has already resolved that set and each target's action — reuse
its answer rather than deriving a second one from the guide's wording.

**5. Record the version.** Use the version the user was *shown* — the one this
session's banner and hook context name. Fall back to `current` from `--status`
only when this session carries no banner, which is the case when they're acting
on one they saw earlier. Claude Code can update its own binary mid-session, and
recording a version nobody was shown swallows that change.

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash ${CLAUDE_PLUGIN_ROOT}/hooks/check-claude-code-version.sh --ack <version>
```

**6. Report** what ran and what was recorded. The script prints its own line;
pass it through:

```text
Checked 37 entries: 3 touch your artifacts, 34 harness-internal.
12 targets, 148 verdicts — 2 findings drafted for filing, 1 fixed in a draft change request.
shipshape: acknowledged Claude Code 2.1.235.
```

Report the set the run was configured to act on, and nothing about the rest.
A tally of the plugins left to their own maintainers is a number about somebody
else's software, and the declaration already settled that they are not this
run's business.

A non-zero exit means nothing was recorded and the version is still pending —
surface the script's stderr rather than reporting a dismissal that didn't
happen.

A `claude-code` run then closes, per SKILL.md's **Close the run**, with its changes:
the paths it wrote in each repo, the issues it filed, and the recorded version.
Under `all`, the plugins half follows and the run closes after it, once.
