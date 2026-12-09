# Franky's journal

Lessons from past voyages. Read this before every run. Newest at the bottom.
Format: `- YYYY-MM-DD (<project>/<slug>): <what to do differently or keep doing>`

- 2026-12-08 (tiny-todo/todo-complete-remove): Run every new test against the base code before handoff; each must fail there for the right reason. A bare `assert.throws(fn)` passes on the TypeError from a missing method, so always give a matcher such as `{ message: '...' }`.
- 2026-12-09 (strawhats/crew-tracking-and-flow): Before writing to a shared file, check who reads it as a signal. stop-guard appended to STATUS.md, which refreshed the mtime used as the run heartbeat, so crashed runs never expired (round-3 MAJOR). Log such lines to a private file.
- 2026-12-09 (strawhats/followups-and-tokens): Heaviest spender (99.8k tokens, 31%) at ~1m actual vs 15m est. Slice estimates run far over; size ETAs by actual and avoid re-reading files across waves.
