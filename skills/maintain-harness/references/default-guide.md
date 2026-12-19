# The built-in guide: the errand every upgrade earns

<!-- covers: VERSION-25, VERSION-29, VERSION-32, VERSION-33, VERSION-34, VERSION-35, VERSION-41, VERSION-45, VERSION-46, VERSION-47 -->

An upgrade invalidates artifacts whether or not the user has written a guide.
Their rules were written against a system prompt that has moved, their hooks
against an event payload that may have changed shape, their skill and plugin
frontmatter against fields the loader may now read differently. So the version
skill runs this pass on **every** acknowledged upgrade, and a written guide adds
steps to it rather than replacing it.

Nobody has to maintain a plugin for this to be worth running: the target that
is always present is the user's own `~/.claude`.

## 1. Read what changed

Walk every changelog entry between `acknowledged` and `current`, per the
[What changed](claude-code.md#what-changed) section, which carries the read. A user
who keeps a local checkout can put the pull in their own guide, where a
machine-specific path belongs; the skill does not hold one.

**Read the first-party reference implementations the entries implicate.**
Anthropic ships its own worked examples, and one that now does something the
user's artifacts describe differently is the same staleness signal as a
changelog entry — often a stronger one, since a changelog line can omit a shape
change the example shows plainly. The repo carries docs and examples rather than
source, so most releases implicate nothing here; read only the paths an entry
actually points at, one `gh api` call each — `gh` reads arbitrary repo paths
without a URL per file, and needs no configuration to do it.

| Path | What a change there implicates |
|---|---|
| `plugins/` | plugin manifests, skill and command frontmatter, hook wiring |
| `examples/hooks/` | hook events, payload shape, exit-code contract |
| `examples/settings/` | settings keys, permission syntax |
| `examples/mdm/` | managed-settings profiles |
| `scripts/` | anything the CLI is driven by |

## 2. Repair shipshape first, when the session is in shipshape's own checkout

shipshape reads the changelog, the install manifest, the plugin cache and the
user's `~/.claude`, so a release that moves any of those leaves it scanning with
a stale map — and every verdict the rest of this guide produces was reached with
that map. Fixing it after the fan-out ratchets the wrong way: the findings are
already in hand, reached by the version that had the defect.

So when the working directory is shipshape's own repo, take the changelog to
shipshape before anything else, land the fixes there, and run `just test`. Its
action is `edit` by construction here — the checkout is open in front of
the user.

Where the change is material — a script the skill calls, a bucket it reads, a
step it runs — the running install is still the old one, since a plugin is
loaded at session start. Say so and ask the user to restart with
`claude --plugin-dir .` so the rest of the pass runs on the repaired version.
Land every shell write to the checkout first: the fixes, `just test`, and any
`just generate`. With the Bash sandbox on, a shell command can't write into a
`--plugin-dir` folder, so the restarted session can read the repair but not
regenerate or commit it.
That is what makes the next upgrade start from a better place instead of
rediscovering the same gap.

Outside shipshape's checkout this step is not skipped so much as unavailable:
there is nothing to edit. Note what a finding in shipshape would be and carry it
into the report.

## 3. Check the user's own harness

`~/.claude` is the universal target. What is present varies, so read what is
there rather than assuming a layout:

| Artifact | Read for |
|---|---|
| `rules/` | claims about harness behavior that a release changed |
| `skills/` | frontmatter fields, invocation shape, bundled script paths |
| `hooks/` and `settings.json` | event names, payload fields, permission entries, config keys |
| `agents/`, `commands/` | frontmatter the loader reads |
| `plugins/*/`.claude-plugin/ | manifest fields |

**`~/.claude` may be a deployed copy.** Where a declared `edit` target's repo
deploys into it — a rules repo with a sync step, an artifacts monorepo — a fix
written into `~/.claude` is discarded the next time that sync runs, silently and
with nothing to recover from. So `~/.claude` is where staleness is **detected**;
the fix goes to whichever declared target owns the file. When a target is
declared `edit` and the user's own guide or its README says it deploys into
`~/.claude`, treat the repo as the source and `~/.claude` as its output.

**`~/.claude/skills/synced/` is someone else's.** It holds the skills enabled on
the user's claude.ai account, and Claude Code overwrites it from the account.
Read it for staleness like anything else; never write to it. A fix landed there
reaches neither the account nor a source tree, is discarded at the next sync,
and is reported as a fix that held — the failure the deployed-copy rule above
exists to prevent, one layer down. Where a synced skill is stale, say the change
has to be made on claude.ai.

## 4. Fan out over the declared targets

```bash
CLAUDE_PLUGIN_DATA=${CLAUDE_PLUGIN_DATA} bash ${CLAUDE_PLUGIN_ROOT}/scripts/version-scan-targets.sh --drift
```

`targets` is the set, each row carrying its own `action`. Group the rows by
`src` first — one repo can back several plugins, and analyzing it twice splits
its verdicts across two reports.

Where `settled` is false, resolve the question first: read
[deep-scan-set.md](deep-scan-set.md) for what each bucket means. A run does not
examine a target it could not read. `synced` is the one bucket `settled` does
not gate — it names what the install manifest cannot, and the same reference
says what to do with it.

Each target answers with the verdict contract from
[Acknowledge](claude-code.md#acknowledge): one anchored verdict per candidate, no
hedges, counted in the report.

## 5. Act on each finding by its target's action

`action` is what happens to a finding, and it is the user's recorded preference
rather than a judgment to make per run:

| `action` | What to do with a finding |
|---|---|
| `summarize` | one line in the report: the file, the line, and what a fix would cost. Nothing is written. Set only when the user asks to hear about findings without acting on them. |
| `issue` | draft it for filing — title, a why-first body written for someone who has never seen that part of the repo, the exact files and lines, a size estimate — then hand the whole set off together, to `/anchor:issue` where the session has it and as prefilled links where it doesn't ([Acknowledge](claude-code.md#acknowledge)). |
| `edit` | land the fix on its own branch in a worktree of that repo, commit it, and open it as a draft change request, per [Where an `edit` fix lands](#where-an-edit-fix-lands). The commit's diff review is where the user reads it. |
| `ignore` | not examined at all, and not mentioned. |

An `edit` target still reports what was changed. A fix nobody was told about is
indistinguishable from a fix that never happened.

### Where an `edit` fix lands

Not in the repo's checkout. The user's other sessions work in the same one, so
a fix written there mixes with their uncommitted diff, `run-changes.sh` credits
the run with their commits, and the next `/anchor:commit` in any of them can
sweep the fix into a commit under that session's message. So each repo with a
fix to land gets one worktree for the upgrade, on its own branch off origin's
default branch, and every fix the run lands in that repo goes there:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/fix-worktree.sh open <repo> <version>
```

`<version>` is the one being acknowledged. A second `open` for the same repo
answers `STATE=reused` with the same `WORKTREE`, so a repo with three findings
yields one branch and one change request. Write the fixes under `WORKTREE`, run
that repo's tests there, and then, once the repo's findings are all in:

1. **Commit with `/anchor:commit --repo <WORKTREE>`.** Its diff review is where
   the user reads the fix, which is what leaving it in the working tree used to
   be for, and it pushes the branch.
2. **Open it with `/anchor:prepare-review --repo <WORKTREE>`**, as a draft.
3. **Remove the worktree** once the branch is pushed. The branch stays, since
   the change request is built on it:

   ```bash
   bash ${CLAUDE_PLUGIN_ROOT}/scripts/fix-worktree.sh close <WORKTREE>
   ```

   Exit 3 means it still holds something origin doesn't: say what its stderr
   names and leave the worktree for the user.

Where `/anchor:commit` isn't among the session's skills, commit the fix on its
branch inside the worktree with plain git, push nothing, and keep the worktree.
shipshape needs nothing beyond `jq`, so it opens no change request itself. The
closing steps name the worktree and its branch as work that isn't done.

Where `open` exits non-zero, the fix lands in the checkout as it always did:
directly, with no branch and no commit. Exit 4 is a worktree that couldn't be
made, which in a session with the Bash sandbox on is the sandbox refusing a
write to the repo's `.git/`; exit 3 is a refusal, such as a repo with no
`origin` or a branch this upgrade already pushed. Either way, the repo's rows in
the closing table carry the reason from stderr, so the user knows this fix
shares the checkout with whatever else is in it.

Step 2's repair of shipshape itself is the exception: it lands in the checkout
open in front of the user, because `claude --plugin-dir .` loads the repaired
version from there.

A target's recorded action is its default, not a verdict on the run. Where
a finding lands somewhere other than where its action points — a
`summarize` target whose finding is a one-line fix, an `issue` target the user
is sitting in — say so on its line in the report, and the user can drop it from
the batch and ask for the other shape.

## 6. Report once, then hand off the drafts

One pass, in this order, and nothing per tool call:

1. The changelog: every entry, one line each, with its category.
2. What the user's own `~/.claude` needs, and where the fix belongs.
3. Per target: the verdict count, then the findings in their action's shape.

**Report only what the run was configured to act on.** The declared set is the
answer to what shipshape is for; a count of the plugins outside it is a fact
about somebody else's software, and putting it at the end of the report asks the
user to hold a number they have nothing to do with. Ignored targets earn no
line, no count, and no closing tally.

Then hand every `issue` target's drafts off together, as
[Acknowledge](claude-code.md#acknowledge) describes, with no question per
finding. The report is what puts every finding in view, and the review the drafts
open in is where each one becomes a decision: the user keeps, edits, or drops
each draft separately, so no one answer has to cover findings whose answers
differ.

Where the whole pass turns up nothing, that is the answer: say the release was
internal to Claude Code and touched nothing the user maintains. A quiet upgrade
is a real outcome and worth stating plainly.
