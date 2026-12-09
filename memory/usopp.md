# Usopp's journal

Lessons from past voyages. Read this before every run. Newest at the bottom.
Format: `- YYYY-MM-DD (<project>/<slug>): <what to do differently or keep doing>`

- 2026-12-08 (tiny-todo/todo-complete-remove): Keep asking "could this assertion fail?" in pair review. It caught the vacuous `assert.throws` test in round 1, before the gate. Run the new tests against the base code, not only the source checklist.
- 2026-12-09 (strawhats/followups-and-tokens): 68.6k tokens; a gate-1 fix round was needed. Check exemptions in guards against the caller's own task before handing off.
- 2026-12-09 (strawhats/followups-r2): Pair review of your fix caught real issues (TTL fallback, clock-skew); fix them in one round, as you did (4m est, ~1m actual).
