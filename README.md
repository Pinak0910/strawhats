# StrawHats 🏴‍☠️

An 8-member AI software crew for Claude Code. Summon it into any project and it takes a requirement
from idea to a reviewed pull request on its own. It plans, builds, tests, reviews and documents the
change, and it stops only when it has opened a PR it stands behind, or has a clear escalation for you.

```
/strawhats:go "add CSV export to the reports page"
```

## The crew

| Member | Role | In one line |
|---|---|---|
| **Luffy** | Captain / Lead, your buddy | Owns the mission, makes the calls, merges, opens the PR, talks to you |
| **Nami** | Architect | Charts `PLAN.md`: design, slices, acceptance checklist |
| **Franky** | Builder Dev | Fast, simple, test-first |
| **Usopp** | Craftsman Dev | Edge cases, robustness; Franky's companion and reviewer |
| **Chopper** | QA / Debugger | Failing tests first, then evidence for every acceptance item |
| **Robin** | Reviewer | Fresh-context review gate with a verdict and confidence |
| **Zoro** | Devil's Advocate | Attacks the plan, then the result |
| **Brook** | Docs, Release, Soul Keeper | Docs, PR text, and the retro that makes the crew evolve |

Their souls live in [`agents/`](agents) and [`souls/luffy.md`](souls/luffy.md). The rules they share are in [`CREW.md`](CREW.md).

## Install (any machine)

Requires: [Claude Code](https://claude.com/claude-code) and git. gh (logged in) is needed for PRs.

```bash
git clone <your-strawhats-repo-url> ~/strawhats
~/strawhats/install.sh
strawhats doctor
```

`install.sh` does four things:
- records the clone as the crew home
- links `strawhats` into `~/.local/bin`
- links `user-skills/strawhats` into `~/.claude/skills/`, so `/strawhats` works with no plugin prefix
- adds the clone as a plugin marketplace and installs the plugin at user scope, so it is available in every project

It is safe to re-run.

## Use

| How | Command |
|---|---|
| Talk it through with Luffy first, then sail | `/strawhats` (or `/strawhats <rough idea>`) |
| Inside Claude Code, in any project | `/strawhats:go "<requirement>"` |
| Without pushing or opening a PR | `/strawhats:go --local "<requirement>"` |
| From any terminal (headless) | `strawhats "<requirement>"` |
| Check a run | `strawhats status` |

Headless runs use `--permission-mode acceptEdits` with an allowlist of git, gh and common build and test
tools. Add more tools with `STRAWHATS_EXTRA_TOOLS="Bash(docker:*)"`. The model defaults to opus; set
`STRAWHATS_MODEL` to change it.

## How a run works

1. **Luffy** reads the project, classifies the task (feature, bugfix, refactor, tests, docs or review) and creates `strawhats/<slug>` in an isolated worktree. Your checkout is never touched.
2. **Nami** writes the plan. **Zoro** attacks it.
3. **Chopper** writes failing tests first.
4. **Franky** and **Usopp** huddle, each builds a slice in their own worktree, and they review each other's code before merging.
5. **Chopper** runs the checkup. **Robin** reviews from a fresh context. **Zoro** makes the final cut.
6. Anything that fails goes back to the developers, for at most 3 rounds.
7. On success, **Brook** writes the docs and the PR text, and **Luffy** opens a draft PR.
8. After 3 failed rounds, Luffy writes `.strawhats/ESCALATION.md` instead.
9. **Brook** runs the retro. Lessons go into each member's journal in `memory/`, proposed as a PR to *this* repo.

Run files live in `<project>/.strawhats/`. It is excluded from git through `.git/info/exclude`, never committed.

## Safety rails

- Never commits to main, master or the base branch. Developers commit only on their own branch.
- The only outward action is the final push and draft PR, and only after every gate passes.
- Robin and Zoro are read-only. Tests are never weakened to get a green run.
- A Stop hook keeps the crew working until a PR, a local finish, or an escalation exists. It gives up after 3 blocks with no progress.

## Evolving the crew

After each run, Brook appends lessons to `memory/<member>.md` on a `lessons/…` branch of this repo, and opens a PR if gh is logged in. When a lesson repeats for the third time, Brook proposes a soul or playbook change in `memory/PROPOSALS.md`. Review and merge those PRs, then pull and re-run `install.sh`. The crew changes only with your approval.

The plugin is read straight from your clone, so edits to souls, playbooks or the skill take effect in the next session. Use `/reload-plugins` in a session that's already open. Bump `version` in `.claude-plugin/plugin.json` when you release changes to other machines.

## Layout

```
.claude-plugin/   plugin + marketplace manifests
CREW.md           shared charter
skills/go/        /strawhats:go — Luffy's run loop
user-skills/      /strawhats — Luffy's kickoff chat (personal skill, linked by install.sh)
souls/luffy.md    Luffy's soul (the main session)
agents/           the other 7 souls (subagents)
memory/           journals + proposals (the crew's memory)
playbooks/        per-task-type adjustments
hooks/            Stop guard
bin/strawhats     CLI used by the crew and by you
install.sh        one-command setup
```

## Roadmap

Phase 2 is an Agent SDK runner (`runner/`) and a GitHub Actions workflow, so the crew can run from an issue
label with your laptop off.
