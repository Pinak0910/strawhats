# Changelog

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
