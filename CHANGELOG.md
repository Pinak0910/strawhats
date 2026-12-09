# Changelog

## Unreleased
- Added: zero-token CLI commands `task`, `say`, `board`, `scope`, `active`; per-run TASKS.md archive.
- Added: protected-branch guard in the CLI (`STRAWHATS_PROTECTED`) and the `guard-git` PreToolUse hook; `STRAWHATS_AUTO_MERGE` is reserved and does nothing.
- Changed: all members run at `effort: medium`; devs combine their own slices; Chopper is bugfix-only; rework capped at 3 gate rounds; hand-offs max 10 lines.
- Changed: a run counts as active only while STATUS.md is fresher than `STRAWHATS_STALE_HOURS` (default 6).
- Added: `strawhats tokens` records per-member token use; `board` shows a tokens block with percentages.
- Fixed: three CLI bugs with regression tests; stop-guard ignores Luffy's own rows; pair-review cap aligned to 3.
