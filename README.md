# StrawHats 🏴‍☠️

A 9-member AI software crew for Claude Code. Summon it into any project and it takes a requirement
from idea to a reviewed pull request on its own. It plans, builds, tests, reviews and documents the
change, and it stops only when it has opened a PR it stands behind, or has a clear escalation for you.

```
/strawhats:go "add CSV export to the reports page"
```

> Tip: start each voyage in a fresh session (`/clear`, then `/strawhats`) to save tokens.

## The crew

| Member | Role | In one line |
|---|---|---|
| **Luffy** | Captain / Lead, your buddy | Owns the mission, makes the calls, opens the PR, talks to you |
| **Nami** | Architect | Charts `PLAN.md`: design, slices, acceptance checklist |
| **Franky** | Builder Dev | Fast, simple, test-first; combines his own slice |
| **Usopp** | Craftsman Dev | Edge cases, robustness; Franky's companion and reviewer; combines his own slice |
| **Chopper** | QA / Debugger | Bugfixes only: reproduces with a failing test |
| **Robin** | Reviewer | Fresh-context gate: runs tests and lint herself, evidence table, verdict |
| **Zoro** | Devil's Advocate | Attacks the plan, then the result |
| **Brook** | Docs, Release, Soul Keeper | Docs, PR text, and the retro that makes the crew evolve |
| **Rayleigh** | Mentor | Questions your idea before a voyage and teaches you what was built after it |

Their souls live in [`agents/`](agents) and [`souls/luffy.md`](souls/luffy.md). The rules they share are in [`CREW.md`](CREW.md).

## Install (any machine)

Requires: [Claude Code](https://claude.com/claude-code) and git. gh (logged in) is needed for PRs.

```bash
git clone <your-strawhats-repo-url> ~/strawhats
~/strawhats/install.sh
strawhats doctor
```

After pulling crew updates, re-run `install.sh`; otherwise the plugin cache (hooks, agents, skills) stays old. `strawhats doctor` compares only the hooks, so it can say ok while agents and skills are stale. After updating to 0.11.0, start a new session and confirm `~/.claude/plugins/installed_plugins.json` shows 0.11.0.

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
| From any terminal (headless) | `strawhats go "<requirement>"` |
| Check a run | `strawhats status` |
| Watch progress (no model tokens) | `strawhats board` (or `strawhats board --watch`) |
| Ask the mentor about what was built | `/strawhats rayleigh <question>` |
| See which tests a change needs | `strawhats affected` ([module map](#module-map-which-tests-are-due)) |
| See what a file does without reading it all | `strawhats map <file>` ([code memory](#code-memory)) |

In chat, `/strawhats board`, `/strawhats status`, `/strawhats doctor` and `/strawhats active` run that command and show its output, with no kickoff. Longer text is a kickoff. `board --watch` is for a terminal only.

Before any crew member is spawned on a PR run, the crew runs `strawhats can-push` (read-only, never switches gh accounts):

| Result | Exit | What happens |
|---|---|---|
| `yes:` | 0 | The run continues |
| `no:` | 3 | No `origin` remote or no gh: finishes locally, no question. No access: you are asked to fix it or finish locally; a headless run finishes locally |
| `unknown:` | 4 | You are told in one line and the run continues |

A `yes:` is no guarantee (branch rules can still refuse a push); the run then finishes locally. Only the first push URL is checked. The check asks about the active gh account, but over SSH the push uses your SSH key, so a `no:` can be wrong there.

Always quote the headless requirement: `strawhats "<requirement>"`.

Headless runs use `--permission-mode acceptEdits` with an allowlist of git, gh and common build and test
tools. Add more tools with `STRAWHATS_EXTRA_TOOLS="Bash(docker:*)"`. The model defaults to opus; set
`STRAWHATS_MODEL` to change it. Every member, headless Luffy included, runs at `effort: medium`; `STRAWHATS_EFFORT` overrides it for headless runs.
The `STRAWHATS_MODEL` setting is for headless Luffy only; never set STRAWHATS_MODEL below sonnet.

Crew models are never below sonnet. Talk to Luffy on opus (set it with `/model`; the crew cannot switch it). Nami runs on sonnet, or opus for big or risky runs, and Luffy logs why. Franky, Usopp and Chopper huddle, build and fix on sonnet. Robin is always opus. Zoro, Brook and Rayleigh stay on sonnet.

### Progress, logs and drift (plain bash, zero model tokens for the CLI itself; each member call is still one turn)

| Command | What it does |
|---|---|
| `strawhats task start <member> "<job>" --eta <N>m [--steps <N>]` | Start a job; `task tick <member> "AC-x: note"` marks an AC done; `task done <member>` records actual vs estimated time in `.strawhats/TASKS.md` |
| `strawhats say <from> <to> "<msg>"` | Signed, timestamped entry in `DISCUSSION.md`; refuses more than 10 lines |
| `strawhats brief <member> [--full]` | What a member needs to start, in one read; see [Keeping crew talk small](#keeping-crew-talk-small) |
| `strawhats tokens <member> <n> [<member> <n> ...]` | Luffy records model tokens per member, once per wave (the count is each spawn's reported `subagent_tokens` total). Append-only: the first call is final; correct with a negative number, e.g. `strawhats tokens franky -1200`. `luffy` is refused |
| `strawhats board [--watch]` | Per-member progress bars, ⚠️ overdue, 💤 stalled, run phase, tokens per member and % of the run total (sums to 100, largest-remainder rounding), `luffy: n/a` (the main session's tokens are not visible to the CLI), last 5 log lines |
| `strawhats scope <franky\|usopp\|chopper>` | Lists files changed outside that member's `Owns:` slice in `PLAN.md` |
| `strawhats log <member> "<msg>"` | STATUS.md work log |

Members tick during long steps; an open task exempts the stop guard only while its last tick is younger than `STRAWHATS_TASK_TTL_MIN` (minutes, default 30).

Env: `STRAWHATS_STALL_MIN` (minutes without a tick before 💤, default 5), `STRAWHATS_BOARD_INTERVAL` (watch refresh seconds, default 5). Old runs, `TASKS.md` included, move to `.strawhats/runs/` when a new run starts.

### Keeping crew talk small

Each spawn starts with an empty memory, so reading costs more than talking. Instead of opening the charter, journal, project lessons, plan and discussion one by one, a member runs `strawhats brief <member>`, which prints:

- the charter's talk format, decision rules, non-negotiables and memory rules, copied from `CREW.md`
- the newest 5 journal lessons and 5 project lessons (`STRAWHATS_BRIEF_LESSONS` changes the number), plus the newest time estimates
- `PLAN.md`; devs get only the heading and `Owns:` line of other members' slices, and `--full` keeps those slices (pair reviews use it)
- messages to or from the member, every DECISION, and all hand-written text in `DISCUSSION.md`

Whatever it cuts, it says so and where to read it:

- The charter header lists the sections left out, and each cut slice names `--full`.
- Older lessons, and other lines it does not show from a lesson file, are counted with where to read them.
- Only other members' `strawhats say` entries are hidden, and they are counted.
- Only `### Slice` headings are slices. If a code fence in `PLAN.md` is never closed, or your own slice, Acceptance or Interface heading is only inside one, the plan is printed whole, with the reason.

Robin gets no messages, because she judges the code, not the story. Nami, Brook and Rayleigh get the path of the plan, and Brook and Rayleigh the path of the discussion. Without an active run it prints only the charter rules and journal lessons. If the last run is finished or stale, it also names its state and the plan, discussion and lessons paths, never their text; Robin gets no `DISCUSSION.md` path. Luffy reads the full files.

Members write to each other in the short talk format in `CREW.md`: one point per line, no greetings or recaps, but plain words, so you can still read the log.

## How a run works

**Feature flow:**
1. **Luffy** reads the project, classifies the task (feature, bugfix, refactor, tests, docs or review) and creates `strawhats/<slug>` in an isolated worktree. Your checkout is never touched.
2. **Nami** writes the plan, with an `Owns:` line per slice. **Zoro** attacks it.
3. **Franky** and **Usopp** huddle, each builds a slice in their own worktree, they review each other's code, fix, and each combines their own slice with `strawhats merge <self>`. Luffy runs `strawhats scope` after each hand-off.
   - Pair reviewers run on opus, because the code they review was built on sonnet.
   - When one dev would be idle and the other has independent substantial items in separate files, Luffy gives one to the idle dev before spawning the wave. No two agents edit the same file. This never applies to bugfixes.
   - If one dev finishes a sizeable slice while the other is still building, Robin may run an early check on it. It is not a gate round: the full gate still runs on the combined code, and round caps are unchanged.
4. **Robin** is the gate: she runs the tests and lint herself and returns an evidence table. Only after Robin APPROVE does **Zoro** make the final cut.
5. **Brook** updates the docs and writes `PR.md` with the real evidence and verdicts. His docs commits land after the gate, which `PR.md` states under Risks.
6. **Luffy** opens a draft PR: only after Robin APPROVE, no BLOCKING from Zoro, and `PR.md` exists. Developers never open PRs.
7. **Brook** runs the retro, including estimated vs actual time and tokens per member. Lessons are saved on your machine only, never committed or pushed, and every member reads them on the next run.

8. **Rayleigh** writes the lesson, at the same time as the retro.

**Bugfix flow:** the same, but Chopper and one dev (Luffy picks, and logs why) huddle. Chopper reproduces with a failing test, the dev fixes, and they review each other. Chopper is not in the feature flow.

**Rework loop:** Robin or Zoro rejections go back to the devs (and Chopper on bugs) until the gate passes, with at most 3 gate rounds in total. If round 3 still fails, Luffy writes `.strawhats/ESCALATION.md` instead of a PR. Hand-offs to Luffy are at most 10 lines plus file paths.

Run files live in `<project>/.strawhats/`. It is excluded from git through `.git/info/exclude`, never committed.

## Rayleigh, your mentor

Rayleigh teaches you, not the crew. He builds nothing, blocks nothing and stays silent during the voyage.

- **Before:** in the `/strawhats` chat he asks up to 3 questions about your idea, names the strongest alternative and one risk, then hands back to Luffy. Say "skip" to pass. Nothing sails until you agree the terms.
- **After:** he writes `.strawhats/LEARN.md`: why it was built this way, the trade-offs, 2–3 concepts with references to the real code, and a small exercise. Luffy shows you the short version. Old lessons move to `.strawhats/runs/` with their run.
- **Any time:** `/strawhats rayleigh <question>` opens a chat with him about the last voyage or the code.

The lesson costs one extra spawn on sonnet per voyage. Put "no lesson" in the requirement to skip it; review runs have none. `/strawhats:go` has no questions before, because it starts at once.

## Module map: which tests are due

`strawhats affected [--base B]` lists the modules your change reaches and the tests that are due. It changes no files in your project, runs no tests and uses no model tokens. Committed, uncommitted and untracked files all count.

Without `--base`: the crew run's base on its own branches (ignored when git tracks files under `.strawhats/`); on main or master, the same branch on origin; otherwise origin's default branch, or the only one of main and master. If none fits, every module is due.

Commit a `strawhats.modules` file at the repository root:

```
# comment (only at the start of a line)
[api]
paths: src/api/
paths: docs/my api.md
tests: npm test -- api

[web]
paths: web/*.ts
tests: npm test -- web
uses: api

[assets]
paths: assets/
tests: none
```

- Module names use letters, digits, `.`, `_` and `-`. `paths`, `tests` and `uses` are the only keys; leave `uses` out if there is nothing to list.
- Paths are relative to the repository root, without a leading `./` or `/`.
- `paths` and `tests` take one value per line, so spaces need no quoting; repeat the key to add more. `uses` takes names separated by spaces.
- A trailing `/` means everything below. `*` stops at `/`: `*.md` claims `README.md`, not `src/notes.md`. `**` is not supported (end a folder with `/`). Other characters are literal. A file in two modules counts for both.
- Every module needs `paths` and `tests`. `tests: none` says on purpose that it has none.
- Uses points at the dependency: `[web] uses: api` means web depends on api. So a change in api makes web due, and a change in web does not make api due. Indirect and circular uses work.

Output, one `key: value` per line:

```
result: affected
base: origin/main
changed: 1 files
module: api (changed)
module: web (uses api)
test: npm test -- api
test: npm test -- web
```

`result:` is `none`, `affected` or `all`. `why:` explains an `all`, `warn:` and `note:` flag things to check (for example `note: no commits ahead of ...` before your first commit), and `no-tests:` names due modules without tests. Ignore keys you don't know.

| Exit | Meaning |
|---|---|
| 0 | The list can be trusted (`none`, `affected` or `all`) |
| 3 | No map, or a broken one: every test is due and no list is printed |
| 1 | Error on stderr, nothing on stdout (bad arguments, an unreadable folder, a failing git command, a warning from a ref lookup) |

Anything it can't place makes every module due (`all`), with the reason: a file in no module, a changed, uncommitted or symlinked map, no usable base. A path that matches nothing (a typo, a moved file, a folder without its `/`) makes its module due as `(dead path)` until you fix the row.

Never pipe `affected` straight into a shell: exits 1 and 3 print no `test:` lines, so nothing would run and it would look like a pass. Use:

```bash
cd "$(git rev-parse --show-toplevel)" || exit 1   # the commands expect the repository root
if out="$(strawhats affected)" && ! grep -qx 'result: all' <<< "$out"; then
  printf '%s\n' "$out"
  while IFS= read -r cmd <&3; do bash -c "$cmd" || exit 1; done 3<<< "$(printf '%s\n' "$out" | sed -n 's/^test: //p')"
else
  printf '%s\n' "$out"
  npm test    # any non-zero exit, or result: all: run your full suite
fi
```

`result: all` lists only the tests the map knows, so an unmapped module's own tests may be missing and the full suite is the safe choice. Test commands come from the map, so review the map before running it on a branch you don't trust.

To check only uncommitted work, pass `--base HEAD`.

What it cannot see: changes to git-ignored files, edits hidden with `git update-index --assume-unchanged` or `--skip-worktree`, changes git is configured not to notice, and a forgotten `uses`. A missing or wrong `uses` skips a test with no sign, so review the map like code.

## Code memory

`strawhats map` lets a member learn what a file does without reading all of it. A script lists the functions (also ones assigned to a property, by dotted name such as `exports.run`) on each call, so the list is never stale; only crewmates' notes are stored. It uses Bash, git and standard text tools, and making the list costs no model tokens.

| Command | What it prints |
|---|---|
| `strawhats map <file>` | Size, note, and functions with line numbers (Bash, Python, JavaScript/TypeScript, Go; other files: size and note only). For a file called `find` or `note`, write `./find` |
| `strawhats map` | Index of notes: `OLD` first, then current, then `gone` |
| `strawhats map find <word>` | Matching function names and notes. The word is literal, 2-100 bytes, any case (ASCII letters only) |
| `strawhats map note <member>` | Saves notes read from stdin |
| `strawhats map calls <function>` | Who calls a function and what it calls, each link `sure` or `maybe` ([callers and callees](#callers-and-callees)) |

```bash
strawhats map note franky <<'NOTES'
file: /home/me/project/bin/strawhats
note: what it does, one thing to watch out for
file: /home/me/project/lib/map.sh
replace: why the current note is wrong
note: the corrected note
NOTES
```

- With a terminal on stdin, `map note` ends at once with a message. If stdin is open and nothing arrives, it gives up after 30 seconds (`STRAWHATS_NOTE_WAIT` changes the wait). Only the first byte is timed, so a slow writer is fine after it starts.
- A path is absolute or relative to the current folder, and each checkout has its own version of a file. Give the file's absolute path in your worktree: `map <file>` and `noted:` show the absolute path of the file they read.
- A note has at most 40 words and 400 bytes. One bad block and nothing is written; all problems are listed.
- A file has one current note per version. A second one is refused unless the block has `replace:`, and the old row and the reason are kept. An `OLD` note needs no `replace:`.
- A note belongs to the file's exact contents. `OLD` means the file changed since it was written. A file renamed and edited has no note.
- `gone` means a noted file is not usable in this worktree: deleted, git-ignored, a symlink, a folder or unreadable. After a rename, the new name shows in `map` once git tracks it (`git mv` or `git add`).
- Limits: the function list and the index stop at 6,000 bytes, `find` at 3,000 bytes of names and 3,000 of notes. A `cut:` line says what is left out.
- Refused: git-ignored files, symlinks, folders, files outside the repository, and any use in a submodule or bare repository.

Notes live in `.strawhats/map/notes` in the main checkout: shared by all worktrees, never committed, kept across runs. The first line is `strawhats-map 1`; an older strawhats refuses to write to a newer format. Delete `.strawhats/map/` to start over. A map that git tracks (also when `.strawhats` is a submodule), or a symlinked `.strawhats`, map folder or notes file, is not trusted: notes are not shown, and nothing is written.

One writer at a time: if you see `the map is locked; nothing was written` and no `strawhats map` is running, remove the lock with the `rm` command the message prints.

The function list comes from simple patterns, so the code decides:

- Missed: methods with a signature over several lines, functions as object values or class fields, non-ASCII names, names made at run time, functions wrapped in a call other than `React.memo`, `forwardRef` or `useCallback`, unnamed default exports, and other unusual layouts.
- Wrongly listed: code inside heredocs, docstrings, block comments and template strings.

### Callers and callees

`strawhats map calls <function>` lists each caller (file, line, enclosing function) and which of the project's own functions it calls. It reads Bash, Python and JavaScript/TypeScript (JSX/TSX too), searches the worktree on each run and stores nothing. The crew runs it before changing a function's behaviour or signature.

- `sure`: a plain call of a name defined once in that language, with nothing that casts doubt. Still not proof.
- `maybe`: everything else, such as callbacks, aliases, strings, trailing comments, or several functions with the same name. Open each one. It lists too much on purpose.
- `not listed:` counts matching lines left out: whole-line comments and shell variables.
- `not read:` names files that were not searched: matching files in other languages (Go and docs included), and unreadable files, submodules, nested repositories and links leaving the repository. It also names matching files outside a sparse checkout and, in a partial clone, skipped files whose content was never fetched (matching or not; nothing is fetched).
- `cut:` says how many lines did not fit, and prints a `git grep` command that shows all matches.

After the callers, "unresolved calls" lists places that call through a run-time value, such as `"$cmd" args`, `source "$file"`, `getattr(obj, name)()`, `obj[key]()` or `self.table[k]()`, with file, line and enclosing function. It is not a list of callers: any of them may or may not run your function. A long list is cut, with a count per file.

It does not list plain attribute calls (`self.f()`, `props.onChange?.(v)`), decorators, `Reflect` calls, or callables that are only passed on. When Bash, Python or JS/TS files are outside a sparse checkout, it says how many were not searched for these. On 54 installed TypeScript files, checked against a parser, it missed 0 of 69 places and 3 of 72 listed rows were extra. Few typed arrows were among those files, and the hand-check sample itself had no such calls. Files over 1,000,000 bytes are not searched for unresolved calls; they are counted instead.

Limits, so "none found" never means unused:

- Missed as callers: calls by a name built at run time or held in a variable or attribute, a default import under another name, an alias of an alias or one used in another file, files git ignores, and calls made inside functions the function list does not find.
- Wrongly `sure` is possible: a Bash function named like an installed command outside POSIX and coreutils (`git`, `jq`), called where it is not loaded; a second definition that is not listed; names bound inside a string (`eval`, `exec`).
- Go is not read: a Go file, or a name defined only in Go and mentioned nowhere else it can read, gets a message instead of a list.
- The header of [`lib/links.awk`](lib/links.awk) lists the rest.

## Safety rails

- Never commits to main, master or the base branch. Developers commit only on their own branch.
- Protected branches (`STRAWHATS_PROTECTED`, default main master dev develop qa test demo, plus the run's base): the CLI refuses any merge or push into them, and the `guard-git` PreToolUse hook denies raw `git push` to them and any `gh pr merge`. Crew-internal branch combining stays allowed.
- `guard-git` is best effort: it blocks plain `git push` to protected branches and `gh pr merge` during an active run, and never affects other repos, but it can't parse every shell trick, so the rule still binds every member. A run counts as active only while it is running or waiting and `STATUS.md` was touched within `STRAWHATS_STALE_HOURS` (default 6), so a crashed run stops counting by itself; `strawhats active` prints the verdict the hooks and `go` use. A `waiting` run also expires after `STRAWHATS_STALE_HOURS` (`strawhats state running` refreshes it on resume). To clear a run by hand use `strawhats state aborted`: the crew is told not to, and headless runs refuse it.
- `STRAWHATS_AUTO_MERGE` is reserved and does nothing yet. Nothing ever auto-merges.
- The only outward action is the final push and draft PR, and only after every gate passes.
- Robin and Zoro are read-only on code; their only write is the append to `REVIEW.md`. Tests are never weakened to get a green run.
- A Stop hook keeps the crew working until a PR, a local finish, or an escalation exists. It gives up after 3 blocks with no progress. It guards only the session that started the run, so a new session that resumes a run is not guarded.

## Evolving the crew

New lessons stay private, on your machine. The folder is `~/.local/share/strawhats/lessons` (set `STRAWHATS_LESSONS_DIR` to move it; it must be an absolute path outside any git repo). It holds `<member>.md` and `PROPOSALS.md`. Nothing in it is committed, pushed or opened as a PR, and `install.sh` never touches it.

| Command | What it does |
|---|---|
| `strawhats lessons` | Prints the folder path |
| `strawhats lessons <member>` | Prints the starter journal in `memory/`, then your local lessons for that member |
| `strawhats lessons proposals` | The same for proposed soul and playbook changes |
| `strawhats learn <member>` | Saves one lesson from stdin (the date is added for you) |
| `strawhats learn proposals` | Saves one proposal from stdin |

```bash
strawhats learn zoro <<'STRAWHATS_LESSON'
what to do differently
STRAWHATS_LESSON
```

Journal lessons apply automatically from the next run, in any project. Delete a line from the file to drop a lesson. When a lesson repeats for the third time, Brook saves a proposal. No command applies proposals: read them with `strawhats lessons proposals`, then edit the soul or playbook yourself, or ask for a run on it. Lessons never override [`CREW.md`](CREW.md).

The plugin is read straight from your clone, so edits to souls, playbooks or the skill take effect in the next session. Use `/reload-plugins` in a session that's already open. Bump `version` in `.claude-plugin/plugin.json` when you release changes to other machines.

## Layout

```
.claude-plugin/   plugin + marketplace manifests
CREW.md           shared charter
skills/go/        /strawhats:go — Luffy's run loop
user-skills/      /strawhats — Luffy's kickoff chat (personal skill, linked by install.sh)
souls/luffy.md    Luffy's soul (the main session)
agents/           the other 8 souls (subagents)
memory/           starter journals (public; new lessons stay on your machine)
playbooks/        per-task-type adjustments
hooks/            Stop guard, guard-git (protected-branch push guard)
bin/strawhats     CLI used by the crew and by you
lib/              `strawhats map`: the command, the function scanner and the call reader
strawhats.modules  module map read by `strawhats affected`
install.sh        one-command setup
```

## Contributing and license

Fork the repo to make your own version. Changes land here only through a pull request that the owner approves; see [CONTRIBUTING.md](CONTRIBUTING.md). MIT [LICENSE](LICENSE).

## Roadmap

Phase 2 is an Agent SDK runner (`runner/`) and a GitHub Actions workflow, so the crew can run from an issue
label with your laptop off.
