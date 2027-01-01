# Changelog

## 0.11.0
- Added: `strawhats map calls <function>` lists who calls a function and what it calls, each link `sure` or `maybe` (Bash, Python, JavaScript/TypeScript; not Go). Re-run `install.sh` after updating, or the old agents and skills stay cached.
- Changed: members run it before changing a function's behaviour or signature.
- Added: `map calls` lists unresolved calls (through a run-time value) apart from callers, names sparse-checkout matches under `not read:` and counts the files there not searched for unresolved calls. `map note` no longer waits forever on a silent stdin (30 seconds).

## 0.10.0
- Added: `strawhats map`, the crew's code memory. `map <file>` prints a file's functions with line numbers and a crewmate's note; `map` lists the notes, `map find <word>` searches function names and notes, and `map note <member>` saves notes. Re-run `install.sh` after updating, or the old agents and skills stay cached.
- Changed: members look at the map before reading a large file, and update notes before handing over.

## 0.9.0
- Added: `strawhats brief <member> [--full]` prints the charter rules, plan, messages, decisions and newest lessons a member needs in one read, instead of five files. Re-run `install.sh` after updating, or the old agents and skills stay cached.
- Added: Rayleigh, the mentor. He questions an idea in the `/strawhats` chat, writes `LEARN.md` after a voyage and answers `/strawhats rayleigh <question>`.
- Changed: crew messages follow a short talk format (`CREW.md`).

## 0.8.0
- Added: `strawhats affected [--base B]` reads a project's `strawhats.modules` map and lists the modules a change reaches and the tests that are due. Re-run `install.sh` after updating, or the old agents and skills stay cached.
- Added: a module map for StrawHats itself, checked by `tests/docs.sh`.

## 0.7.0
- Added: `strawhats can-push` checks whether the active gh account can push to origin. The kickoff and the run loop use it before any crew member is spawned (PR runs only). Re-run `install.sh` after updating, or the old agents and skills stay cached.
- Added: `/strawhats board`, `status`, `doctor` and `active` run that command in chat instead of starting a kickoff.
- Fixed: the stop hook no longer mistakes a chat that only loaded the skill for the run's own session.
- Changed: every member bases time estimates on recent actual times.

## 0.6.0
- Changed: model rules are written into the run loop: never below sonnet; devs build on sonnet; pair reviews and Robin on opus. Re-run `install.sh` after updating, or the old agents and skills stay cached.
- Added: Luffy gives independent items in separate files to an idle dev (feature flow only).
- Added: Robin may run an early check on a finished slice; it is not a gate round.
- Changed: Nami plans independent slices where the work allows; rework fixes run in parallel and merges take turns.

## 0.5.0
- Changed: new lessons and proposals are saved only on your machine and are never committed, pushed or opened as a PR. Re-run `install.sh` after updating, or the old skills stay cached.
- Added: `strawhats lessons` and `strawhats learn` (folder: `STRAWHATS_LESSONS_DIR`). Removed: the two old retro commands.
- Added: MIT `LICENSE` and `CONTRIBUTING.md`.

## 0.4.0
- Fixed: stop-guard ignores stale member tasks (`STRAWHATS_TASK_TTL_MIN`, default 30; future-dated rows no longer exempt); `doctor` validates the `installed_plugins.json` entry shape.
- Added: zero-token CLI commands `task`, `say`, `board`, `scope`, `active`; per-run TASKS.md archive.
- Added: protected-branch guard in the CLI (`STRAWHATS_PROTECTED`) and the `guard-git` PreToolUse hook; `STRAWHATS_AUTO_MERGE` is reserved and does nothing.
- Changed: all members run at `effort: medium`; devs combine their own slices; Chopper is bugfix-only; rework capped at 3 gate rounds; hand-offs max 10 lines.
- Changed: a run counts as active only while STATUS.md is fresher than `STRAWHATS_STALE_HOURS` (default 6).
- Added: `strawhats tokens` records per-member token use; `board` shows a tokens block with percentages.
- Fixed: three CLI bugs with regression tests; stop-guard ignores Luffy's own rows; pair-review cap aligned to 3.
